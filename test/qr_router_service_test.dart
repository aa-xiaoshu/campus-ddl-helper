import 'package:campus_ddl/services/qr_router_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('QrRouterService', () {
    test('detects Chaoxing SIGNIN code safely without auto check-in', () {
      final d = QrRouterService.classify(
        'SIGNIN:aid=123456&source=15&Code=abcdef&enc=999',
      );
      expect(d.platform, QrPlatform.chaoxing);
      expect(d.launchUri?.scheme, 'chaoxing');
      expect(d.fallbackWebUrl, 'https://i.chaoxing.com/');
    });

    test('detects Yuketang and Zhihuishu official URLs', () {
      final ykt = QrRouterService.classify(
        'https://changjiang.yuketang.cn/v/index/course/normalcourse/123',
      );
      expect(ykt.platform, QrPlatform.yuketang);

      final zhs = QrRouterService.classify(
        'https://onlineh5.zhihuishu.com/onlineWeb.html#/studentIndex',
      );
      expect(zhs.platform, QrPlatform.zhihuishu);
    });

    test('handles generic URL and plain text', () {
      final web = QrRouterService.classify('https://jwc.scu.edu.cn/notice/1');
      expect(web.platform, QrPlatform.webUrl);

      final text = QrRouterService.classify('SCU-2026-EXAM-ROOM-302');
      expect(text.platform, QrPlatform.plainText);
    });
  });
}
