import 'package:flutter/services.dart';

const MethodChannel _readerChannel = MethodChannel('com.mangaku.reader/reader');

/// 阅读器需要的原生能力：屏幕常亮、电量、音量键翻页（Android 通道，其它平台自动降级为无操作）。
class ReaderPlatform {
  static Future<void> setKeepScreenOn(bool on) async {
    try {
      await _readerChannel.invokeMethod<void>('setKeepScreenOn', on);
    } catch (_) {}
  }

  static Future<int?> batteryLevel() async {
    try {
      final v = await _readerChannel.invokeMethod<int>('getBatteryLevel');
      return (v != null && v >= 0 && v <= 100) ? v : null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> setVolumeKeysEnabled(bool on) async {
    try {
      await _readerChannel.invokeMethod<void>('setVolumeKeysEnabled', on);
    } catch (_) {}
  }

  /// 注册音量键回调：up=true 音量加（上一页/上一屏），false 音量减（下一页）。
  static void setVolumeKeyHandler(void Function(bool up)? handler) {
    if (handler == null) {
      try {
        _readerChannel.setMethodCallHandler(null);
      } catch (_) {}
      return;
    }
    try {
      _readerChannel.setMethodCallHandler((call) async {
        if (call.method == 'volumeKey') handler(call.arguments == 'up');
        return null;
      });
    } catch (_) {}
  }
}
