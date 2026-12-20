import 'package:flutter_test/flutter_test.dart';
import 'package:taowork_flutter/features/media/core/maccms_parser.dart';

void main() {
  group('MacCmsParser 线路解析', () {
    test('标准多线路多集', () {
      const String from = r'线路A$$$线路B';
      const String url = r'第1集$http://a/1.m3u8#第2集$http://a/2.m3u8'
          r'$$$第1集$http://b/1.m3u8';
      final lines = MacCmsParser.parseLines(from, url);
      expect(lines.length, 2);
      expect(lines[0].name, '线路A');
      expect(lines[0].episodes.length, 2);
      expect(lines[0].episodes.first.name, '第1集');
      expect(lines[0].episodes.first.url, 'http://a/1.m3u8');
      expect(lines[1].name, '线路B');
      expect(lines[1].episodes.length, 1);
    });

    test('空 url 返回空线路', () {
      final lines = MacCmsParser.parseLines('线路A', '');
      expect(lines.isEmpty, true);
    });

    test('非法地址被过滤', () {
      final lines = MacCmsParser.parseLines(
        '线路A',
        '第1集\$not-a-url#第2集\$http://ok/2.m3u8',
      );
      expect(lines.length, 1);
      expect(lines[0].episodes.length, 1);
      expect(lines[0].episodes.first.url, 'http://ok/2.m3u8');
    });
  });
}
