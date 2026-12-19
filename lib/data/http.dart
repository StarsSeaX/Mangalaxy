import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

/// 一次 GET 的结果。url 是跟随重定向后的最终地址（用于相对链接解析）。
class HttpResult {
  final int status;
  final String body;
  final String url;

  const HttpResult({required this.status, required this.body, required this.url});
}

/// 可取消的超时 GET：整体超过 [timeout] 就关闭底层 client（真正断开连接），
/// 而不是留下一个还在后台跑的请求。
Future<HttpResult> httpGet(
  String url, {
  Map<String, String> headers = const {},
  Duration timeout = const Duration(seconds: 7),
  bool followRedirects = true,
}) async {
  final client = http.Client();
  try {
    final result = await _doGet(client, url, headers, followRedirects).timeout(timeout);
    return result;
  } on TimeoutException {
    client.close();
    rethrow;
  } catch (_) {
    client.close();
    rethrow;
  } finally {
    client.close();
  }
}

Future<HttpResult> _doGet(
  http.Client client,
  String url,
  Map<String, String> headers,
  bool followRedirects,
) async {
  final req = http.Request('GET', Uri.parse(url));
  req.followRedirects = followRedirects;
  req.headers.addAll(headers);
  final streamed = await client.send(req);
  final resp = await http.Response.fromStream(streamed);
  return HttpResult(
    status: resp.statusCode,
    body: utf8.decode(resp.bodyBytes, allowMalformed: true),
    url: resp.request?.url.toString() ?? url,
  );
}

/// 二进制 GET（下载页图 / 图片缓存用）。非 2xx 或空内容视为失败。
Future<Uint8List> httpGetBytes(
  String url, {
  Map<String, String> headers = const {},
  Duration timeout = const Duration(seconds: 25),
}) async {
  final client = http.Client();
  try {
    final bytes = await _doGetBytes(client, url, headers).timeout(timeout);
    return bytes;
  } on TimeoutException {
    client.close();
    throw TimeoutException('下载超时', timeout);
  } catch (_) {
    client.close();
    rethrow;
  } finally {
    client.close();
  }
}

Future<Uint8List> _doGetBytes(
  http.Client client,
  String url,
  Map<String, String> headers,
) async {
  final req = http.Request('GET', Uri.parse(url));
  req.headers.addAll(headers);
  final streamed = await client.send(req);
  final resp = await http.Response.fromStream(streamed);
  if (resp.statusCode < 200 || resp.statusCode >= 300) {
    throw HttpException('HTTP ${resp.statusCode}', uri: Uri.parse(url));
  }
  if (resp.bodyBytes.isEmpty) {
    throw const FormatException('返回内容为空');
  }
  return resp.bodyBytes;
}

/// 把网络异常翻译成一句能直接显示给用户的话。
String describeError(Object e) {
  if (e is TimeoutException) return '请求超时';
  if (e is SocketException) {
    final os = e.osError?.message;
    return os == null || os.isEmpty ? '网络连接失败（${e.message}）' : '网络连接失败（$os）';
  }
  if (e is HandshakeException) return 'TLS 握手失败（节点可能被重置或证书异常）';
  if (e is HttpException) return '网络请求失败（${e.message}）';
  if (e is FormatException) return '数据格式异常（${e.message}）';
  final s = e.toString();
  if (s.startsWith('Exception: ')) return s.substring(11);
  return s;
}
