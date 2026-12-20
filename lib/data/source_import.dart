import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../app_info.dart';
import 'http.dart';
import 'source_bundle.dart';
import 'source_config.dart';
import 'source_registry.dart';

/// 远程配置文件大小上限。
const int maxSourceConfigBytes = 512 * 1024;

const String _htmlLinkError = '该链接返回的是网页，不是源配置 JSON，请改用配置文件的直链（如 raw 链接）';

/// 判断响应是不是普通网页（HTML）而不是配置文件。
///
/// 常见误操作是把网页地址（带统计参数、广告页等）填进「从链接导入」，
/// 下载回来的是整页 HTML，直接报「配置文件过大」会让人摸不着头脑。
bool _looksLikeHtmlResponse(String contentType, String head) {
  if (contentType.toLowerCase().contains('text/html')) return true;
  var s = head.replaceFirst('\uFEFF', '').trimLeft().toLowerCase();
  return s.startsWith('<!doctype html') || s.startsWith('<html');
}

/// 下载源配置文本（URL 导入与订阅更新共用）。[client] 仅供测试注入。
Future<String> fetchSourceConfig(String url, {http.Client? client}) async {
  final raw = url.trim();
  if (raw.isEmpty) throw const SourceBundleException('请输入链接');
  final uri = Uri.tryParse(raw);
  if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https') || uri.host.isEmpty) {
    throw const SourceBundleException('链接格式不正确，需要 http:// 或 https:// 开头');
  }
  final c = client ?? http.Client();
  try {
    Future<http.Response> doRequest() async {
      final req = http.Request('GET', uri)
        ..followRedirects = true
        ..headers.addAll({
          'User-Agent': appUserAgent,
          'Accept': 'application/json, text/plain, */*',
        });
      final streamed = await c.send(req);
      return http.Response.fromStream(streamed);
    }

    final resp = await doRequest().timeout(const Duration(seconds: 15));
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw SourceBundleException('下载失败：HTTP ${resp.statusCode}');
    }
    final contentType = resp.headers['content-type'] ?? '';
    String headOf(List<int> bytes, [int max = 512]) {
      final n = bytes.length < max ? bytes.length : max;
      return utf8.decode(bytes.sublist(0, n), allowMalformed: true);
    }

    if (resp.bodyBytes.length > maxSourceConfigBytes) {
      if (_looksLikeHtmlResponse(contentType, headOf(resp.bodyBytes))) {
        throw const SourceBundleException(_htmlLinkError);
      }
      throw const SourceBundleException('配置文件过大（超过 512 KB）');
    }
    var body = utf8.decode(resp.bodyBytes, allowMalformed: true);
    if (body.startsWith('\uFEFF')) body = body.substring(1);
    if (body.trim().isEmpty) throw const SourceBundleException('下载到的配置内容为空');
    if (_looksLikeHtmlResponse(contentType, body)) {
      throw const SourceBundleException(_htmlLinkError);
    }
    return body;
  } on SourceBundleException {
    rethrow;
  } on TimeoutException {
    throw const SourceBundleException('下载超时，请检查网络');
  } on SocketException {
    throw const SourceBundleException('网络连接失败');
  } on http.ClientException catch (e) {
    throw SourceBundleException('网络请求失败：${e.message}');
  } catch (e) {
    throw SourceBundleException(describeError(e));
  } finally {
    if (client == null) c.close();
  }
}

/// 把导入过程中的异常翻成一句可直接显示的话。
String describeSourceImportError(Object e) {
  if (e is SourceBundleException) return e.message;
  return describeError(e);
}

enum ImportAction { add, update, invalid }

/// 导入预览里的一项：决定是否可勾选，以及是新增还是更新。
class ImportPlanItem {
  final SourceConfig? config;
  final String title;
  final ImportAction action;
  final String detail;

  const ImportPlanItem({
    required this.config,
    required this.title,
    required this.action,
    required this.detail,
  });

  bool get importable => config != null && action != ImportAction.invalid;
}

/// 对照当前注册表算出每个条目的导入动作（新增 / 更新 / 跳过）。
List<ImportPlanItem> planSourceImport(SourceBundle bundle, SourceRegistry registry) {
  final out = <ImportPlanItem>[];
  for (final item in bundle.items) {
    final cfg = item.config;
    if (cfg == null) {
      out.add(ImportPlanItem(
        config: null,
        title: item.title,
        action: ImportAction.invalid,
        detail: item.error ?? '配置无效',
      ));
      continue;
    }
    final existing = registry.find(cfg.id);
    if (existing != null) {
      if (existing.config.builtIn && existing.config.engine != cfg.engine) {
        out.add(ImportPlanItem(
          config: cfg,
          title: cfg.name,
          action: ImportAction.invalid,
          detail: '与内置源「${existing.config.name}」类型不同，已跳过',
        ));
        continue;
      }
      out.add(ImportPlanItem(
        config: cfg,
        title: cfg.name,
        action: ImportAction.update,
        detail: '更新',
      ));
      continue;
    }
    final def = BuiltInSources.defaultFor(cfg.id);
    if (def != null) {
      if (def.engine != cfg.engine) {
        out.add(ImportPlanItem(
          config: cfg,
          title: cfg.name,
          action: ImportAction.invalid,
          detail: '与内置源类型不同，已跳过',
        ));
      } else {
        out.add(ImportPlanItem(
          config: cfg,
          title: cfg.name,
          action: ImportAction.update,
          detail: '更新',
        ));
      }
      continue;
    }
    out.add(ImportPlanItem(
      config: cfg,
      title: cfg.name,
      action: ImportAction.add,
      detail: '新增',
    ));
  }
  return out;
}
