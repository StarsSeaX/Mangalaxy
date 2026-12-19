import 'package:flutter/services.dart';

const MethodChannel _fileChannel = MethodChannel('com.mangaku.reader/file');

/// 系统文件选择器读到的文本文件。
class PickedTextFile {
  final String name;
  final String content;

  const PickedTextFile({required this.name, required this.content});
}

/// 调起系统文件选择器读取配置文件；用户取消时返回 null。
Future<PickedTextFile?> pickConfigFile() async {
  final res = await _fileChannel.invokeMethod<dynamic>('pickTextFile');
  if (res is Map) {
    return PickedTextFile(
      name: '${res['name'] ?? ''}',
      content: '${res['content'] ?? ''}',
    );
  }
  return null;
}
