import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangaku/data/update_checker.dart';

void main() {
  group('compareVersions', () {
    test('按主次修订号比较，忽略 v 前缀', () {
      expect(compareVersions('1.0.1', '1.0.0'), greaterThan(0));
      expect(compareVersions('v1.2.0', '1.1.9'), greaterThan(0));
      expect(compareVersions('1.0.0', '1.0.0'), 0);
      expect(compareVersions('1.0.0', '1.0.1'), lessThan(0));
      expect(compareVersions('1.10', '1.9.9'), greaterThan(0));
    });
  });

  group('UpdateChecker.parseLatest', () {
    String release({
      required String tag,
      String name = '',
      String body = '',
      List<Map<String, dynamic>> assets = const [],
    }) => jsonEncode({
      'tag_name': tag,
      'name': name,
      'body': body,
      'html_url': 'https://github.com/StarsSeaX/Mangalaxy/releases/tag/$tag',
      'assets': assets,
    });

    test('有新版本且带 APK 资产', () {
      final info = UpdateChecker.parseLatest(
        release(
          tag: 'v1.1.0',
          name: 'Mangalaxy 1.1.0',
          body: '修复若干问题',
          assets: [
            {
              'name': 'notes.txt',
              'browser_download_url': 'https://example.com/notes.txt',
            },
            {
              'name': 'Mangalaxy-1.1.0.apk',
              'browser_download_url': 'https://example.com/app.apk',
            },
          ],
        ),
        current: '1.0.0',
      );
      expect(info, isNotNull);
      expect(info!.version, '1.1.0');
      expect(info.title, 'Mangalaxy 1.1.0');
      expect(info.notes, '修复若干问题');
      expect(info.hasApk, isTrue);
      expect(info.downloadUrl, 'https://example.com/app.apk');
    });

    test('没有 APK 资产时回退为前往发布页', () {
      final info = UpdateChecker.parseLatest(
        release(tag: 'v1.2.0', name: '', assets: const []),
        current: '1.0.0',
      );
      expect(info, isNotNull);
      expect(info!.hasApk, isFalse);
      expect(info.title, 'v1.2.0');
      expect(info.pageUrl, contains('/releases/tag/v1.2.0'));
    });

    test('同版本或更旧版本返回 null', () {
      expect(
        UpdateChecker.parseLatest(release(tag: 'v1.0.0'), current: '1.0.0'),
        isNull,
      );
      expect(
        UpdateChecker.parseLatest(release(tag: 'v0.9.9'), current: '1.0.0'),
        isNull,
      );
    });

    test('非法响应抛出 UpdateException', () {
      expect(
        () => UpdateChecker.parseLatest('not json'),
        throwsA(isA<UpdateException>()),
      );
      expect(
        () => UpdateChecker.parseLatest('[]'),
        throwsA(isA<UpdateException>()),
      );
      expect(
        () => UpdateChecker.parseLatest('{"name":"x"}'),
        throwsA(isA<UpdateException>()),
      );
    });
  });
}
