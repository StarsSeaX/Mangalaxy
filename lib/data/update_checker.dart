import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../app_info.dart';

class UpdateException implements Exception {
  final String message;

  const UpdateException(this.message);

  @override
  String toString() => message;
}

/// GitHub Release 信息。
class ReleaseInfo {
  final String version;
  final String title;
  final String notes;
  final String pageUrl;

  /// 安装包下载地址；Release 里没有 APK 资产时为空。
  final String downloadUrl;

  const ReleaseInfo({
    required this.version,
    required this.title,
    required this.notes,
    required this.pageUrl,
    required this.downloadUrl,
  });

  bool get hasApk => downloadUrl.isNotEmpty;
}

/// 比较语义化版本号：a 比 b 新返回正数，相同返回 0，更旧返回负数。
int compareVersions(String a, String b) {
  List<int> parse(String v) {
    final core = v
        .trim()
        .replaceFirst(RegExp(r'^[vV]'), '')
        .split(RegExp(r'[-+]'))
        .first;
    final parts = core
        .split('.')
        .map((p) => int.tryParse(p.trim()) ?? 0)
        .toList();
    while (parts.length < 3) {
      parts.add(0);
    }
    return parts.sublist(0, 3);
  }

  final pa = parse(a);
  final pb = parse(b);
  for (var i = 0; i < 3; i++) {
    if (pa[i] != pb[i]) return pa[i] - pb[i];
  }
  return 0;
}

class UpdateChecker {
  /// 解析 GitHub `releases/latest` 的 JSON。返回 null 表示当前已是最新版本。
  static ReleaseInfo? parseLatest(String body, {String current = appVersion}) {
    dynamic decoded;
    try {
      decoded = jsonDecode(body);
    } catch (_) {
      throw const UpdateException('检查更新失败：返回内容无法解析');
    }
    if (decoded is! Map) {
      throw const UpdateException('检查更新失败：返回内容格式异常');
    }
    final root = Map<String, dynamic>.from(decoded);
    final tag = '${root['tag_name'] ?? ''}'.trim();
    final version = tag.replaceFirst(RegExp(r'^[vV]'), '');
    if (version.isEmpty) {
      throw const UpdateException('检查更新失败：未找到版本号');
    }
    if (compareVersions(version, current) <= 0) return null;
    final assets = root['assets'];
    var downloadUrl = '';
    if (assets is List) {
      for (final raw in assets) {
        if (raw is! Map) continue;
        final name = '${raw['name'] ?? ''}'.toLowerCase();
        final url = '${raw['browser_download_url'] ?? ''}';
        if (name.endsWith('.apk') && url.isNotEmpty) {
          downloadUrl = url;
          break;
        }
      }
    }
    final rawName = '${root['name'] ?? ''}'.trim();
    return ReleaseInfo(
      version: version,
      title: rawName.isEmpty ? tag : rawName,
      notes: '${root['body'] ?? ''}'.trim(),
      pageUrl: '${root['html_url'] ?? githubReleasesUrl}',
      downloadUrl: downloadUrl,
    );
  }

  /// 查询 GitHub 最新 Release；没有发布过 Release 或已是最新时返回 null。
  static Future<ReleaseInfo?> check({String current = appVersion}) async {
    http.Response resp;
    try {
      resp = await http
          .get(
            Uri.parse(latestReleaseApiUrl),
            headers: const {
              'Accept': 'application/vnd.github+json',
              'User-Agent': appUserAgent,
            },
          )
          .timeout(const Duration(seconds: 15));
    } on TimeoutException {
      throw const UpdateException('检查更新超时，请检查网络后重试');
    } on SocketException {
      throw const UpdateException('无法连接 GitHub，请检查网络后重试');
    } catch (e) {
      throw const UpdateException('检查更新失败，请稍后重试');
    }
    if (resp.statusCode == 404) return null;
    if (resp.statusCode == 403 || resp.statusCode == 429) {
      throw const UpdateException('GitHub 接口请求过于频繁，请稍后再试');
    }
    if (resp.statusCode != 200) {
      throw UpdateException('检查更新失败（HTTP ${resp.statusCode}）');
    }
    final body = utf8.decode(resp.bodyBytes, allowMalformed: true);
    return parseLatest(body, current: current);
  }

  /// 下载 APK 到应用缓存目录，返回本地文件。
  static Future<File> downloadApk(
    ReleaseInfo info, {
    void Function(double progress)? onProgress,
  }) async {
    if (!info.hasApk) {
      throw const UpdateException('该版本没有提供安装包，请前往发布页下载');
    }
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/mangalaxy-${info.version}.apk');
    if (await file.exists()) {
      await file.delete();
    }
    final client = http.Client();
    IOSink? sink;
    try {
      final req = http.Request('GET', Uri.parse(info.downloadUrl));
      req.headers['User-Agent'] = appUserAgent;
      final resp = await client.send(req).timeout(const Duration(seconds: 20));
      if (resp.statusCode != 200) {
        throw UpdateException('下载失败（HTTP ${resp.statusCode}）');
      }
      final total = resp.contentLength ?? 0;
      var received = 0;
      sink = file.openWrite();
      await for (final chunk in resp.stream.timeout(
        const Duration(seconds: 30),
      )) {
        sink.add(chunk);
        received += chunk.length;
        if (total > 0) {
          onProgress?.call((received / total).clamp(0.0, 1.0));
        }
      }
      await sink.flush();
      await sink.close();
      sink = null;
      if (received == 0) {
        throw const UpdateException('下载失败：安装包为空');
      }
      onProgress?.call(1);
      return file;
    } on UpdateException {
      await sink?.close();
      if (await file.exists()) {
        await file.delete();
      }
      rethrow;
    } on TimeoutException {
      await sink?.close();
      if (await file.exists()) {
        await file.delete();
      }
      throw const UpdateException('下载超时，请检查网络后重试');
    } catch (_) {
      await sink?.close();
      if (await file.exists()) {
        await file.delete();
      }
      throw const UpdateException('下载失败，请检查网络后重试');
    } finally {
      client.close();
    }
  }
}
