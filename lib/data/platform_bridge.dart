import 'package:flutter/services.dart';

const MethodChannel _channel = MethodChannel('com.mangaku.reader/app');

/// 调用系统能力的轻量桥接：打开外部链接、拉起 APK 安装。
class PlatformBridge {
  /// 用系统浏览器打开链接；没有可用浏览器或平台不支持时返回 false。
  static Future<bool> openUrl(String url) async {
    try {
      final ok = await _channel.invokeMethod<bool>('openUrl', url);
      return ok ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// 拉起系统安装器安装已下载到本地的 APK。
  static Future<void> installApk(String path) async {
    await _channel.invokeMethod<bool>('installApk', path);
  }
}
