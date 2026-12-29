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
      expect(web.summary, contains('四川大学'));
      expect(web.actionLabel, '打开川大官方页面');

      final text = QrRouterService.classify('SCU-2026-EXAM-ROOM-302');
      expect(text.platform, QrPlatform.plainText);
    });

    test('recognizes all Chaoxing / Fanya / Xuexitong variants without auto check-in', () {
      final mobileLearn = QrRouterService.classify(
        'https://mobilelearn.chaoxing.com/widget/sign/e?id=12345&c=abc',
      );
      expect(mobileLearn.platform, QrPlatform.chaoxing);
      expect(mobileLearn.summary, contains('手动确认签到'));
      expect(mobileLearn.fallbackWebUrl, contains('mobilelearn.chaoxing.com'));

      final mooc1 = QrRouterService.classify(
        'https://mooc1.chaoxing.com/mycourse/studentcourse?courseId=1001',
      );
      expect(mooc1.platform, QrPlatform.chaoxing);
      expect(mooc1.actionLabel, contains('官方'));

      final fanya = QrRouterService.classify(
        'https://fanya.scu.edu.cn/portal/course/888',
      );
      expect(fanya.platform, QrPlatform.chaoxing);

      final xuexitong = QrRouterService.classify('xuexitong://open?aid=999');
      expect(xuexitong.platform, QrPlatform.chaoxing);
      expect(xuexitong.fallbackWebUrl, 'https://i.chaoxing.com/');
    });

    test('recognizes Yuketang / RainClassroom and Zhihuishu / Zhidao variants', () {
      final xuetangx = QrRouterService.classify(
        'https://www.xuetangx.com/course/thu08091000',
      );
      expect(xuetangx.platform, QrPlatform.yuketang);

      final rainClassroom = QrRouterService.classify(
        'rainclassroom://checkin?lesson_id=42',
      );
      expect(rainClassroom.platform, QrPlatform.yuketang);
      expect(rainClassroom.fallbackWebUrl, 'https://changjiang.yuketang.cn/');

      final zhidao = QrRouterService.classify(
        'zhidao://course/join?code=XYZ123',
      );
      expect(zhidao.platform, QrPlatform.zhihuishu);
      expect(zhidao.fallbackWebUrl, 'https://onlineh5.zhihuishu.com/onlineWeb.html');

      // 百度知道不是智慧树知到，应归为普通网页
      final baiduZhidao = QrRouterService.classify(
        'https://zhidao.baidu.com/question/12345.html',
      );
      expect(baiduZhidao.platform, QrPlatform.webUrl);
    });

    test('recognizes university SSO, questionnaire, and collaborative doc links safely', () {
      final wjx = QrRouterService.classify('https://www.wjx.cn/vm/abcdefg.aspx');
      expect(wjx.platform, QrPlatform.webUrl);
      expect(wjx.summary, contains('问卷星'));
      expect(wjx.actionLabel, '打开问卷星填写');

      final qqDocs = QrRouterService.classify('https://docs.qq.com/form/page/D12345');
      expect(qqDocs.platform, QrPlatform.webUrl);
      expect(qqDocs.summary, contains('腾讯文档'));
      expect(qqDocs.actionLabel, '打开腾讯文档');

      final kdocs = QrRouterService.classify('https://www.kdocs.cn/l/ch123456');
      expect(kdocs.platform, QrPlatform.webUrl);
      expect(kdocs.summary, contains('金山文档'));
      expect(kdocs.actionLabel, '打开金山文档');

      final scuSso = QrRouterService.classify(
        'https://id.scu.edu.cn/enduser/sp/sso/scdxplugin_jwt23',
      );
      expect(scuSso.platform, QrPlatform.webUrl);
      expect(scuSso.summary, contains('四川大学统一身份认证'));
      expect(scuSso.actionLabel, '打开川大统一认证');
    });

    test('blocks dangerous non-http schemes and empty strings safely', () {
      final js = QrRouterService.classify('javascript:alert(1)');
      expect(js.platform, QrPlatform.plainText);
      expect(js.launchUri, isNull);
      expect(js.fallbackWebUrl, isNull);

      final empty = QrRouterService.classify('   ');
      expect(empty.platform, QrPlatform.plainText);
      expect(empty.launchUri, isNull);
    });
  });
}
