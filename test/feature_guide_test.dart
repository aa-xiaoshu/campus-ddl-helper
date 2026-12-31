import 'package:campus_ddl/core/theme.dart';
import 'package:campus_ddl/data/app_controller.dart';
import 'package:campus_ddl/ui/pages/feature_guide_page.dart';
import 'package:campus_ddl/ui/pages/tools_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'FeatureGuidePage orders platform sync before WeChat/QQ and AI, and renders visual diagrams cleanly on 360x780dp',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final overflowErrors = <FlutterErrorDetails>[];
      final prevOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        overflowErrors.add(details);
        prevOnError?.call(details);
      };
      addTearDown(() => FlutterError.onError = prevOnError);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: const FeatureGuidePage(),
        ),
      );
      await tester.pumpAndSettle();

      // AppBar title & core compatibility check
      expect(find.byType(FeatureGuidePage), findsOneWidget);
      expect(find.text('30 秒上手指南'), findsOneWidget);

      // Verify vertical ordering: Card 1 (平台同步) < Card 2 (微信/QQ导入) < Card 3 (三视图+考试周) < Card 4 (可选免费 AI)
      final card1Finder = find.text('1. 连接学习通 / 雨课堂 / 智慧树');
      final card2Finder = find.text('2. 微信 / QQ 群消息、截图与 PDF / Word 导入');
      final card3Finder = find.text('3. 清单 / 周表 / 月历三视图 + 独立「考试周」');
      final card4Finder = find.text('4. 可选免费 AI 整理');
      final card5Finder = find.text('5. 提醒、独立壁纸、备份与更新');

      expect(card1Finder, findsOneWidget);
      expect(card2Finder, findsOneWidget);
      expect(card3Finder, findsOneWidget);
      expect(card4Finder, findsOneWidget);
      expect(card5Finder, findsOneWidget);

      final card1Y = tester.getTopLeft(card1Finder).dy;
      final card2Y = tester.getTopLeft(card2Finder).dy;
      final card3Y = tester.getTopLeft(card3Finder).dy;
      final card4Y = tester.getTopLeft(card4Finder).dy;
      final card5Y = tester.getTopLeft(card5Finder).dy;

      expect(card1Y, lessThan(card2Y));
      expect(card2Y, lessThan(card3Y));
      expect(card3Y, lessThan(card4Y));
      expect(card4Y, lessThan(card5Y));

      // Verify platform diagram tags & steps
      expect(find.text('学习通'), findsOneWidget);
      expect(find.text('雨课堂'), findsOneWidget);
      expect(find.text('知到'), findsOneWidget);
      expect(find.text('底栏「工具」'), findsOneWidget);
      expect(find.text('官方网页登录'), findsOneWidget);
      expect(find.text('首页自动汇总'), findsOneWidget);

      // Verify WeChat/QQ visual step diagram chips (including widget_test compatibility)
      expect(find.text('长按复制'), findsOneWidget);
      expect(find.text('用其他应用打开'), findsOneWidget);
      expect(find.textContaining('挂到已有'), findsNWidgets(2));
      expect(find.text('导入高校DDL'), findsOneWidget);
      expect(find.textContaining('导入高校DDL'), findsOneWidget);

      // Verify 3-view mini thumbnail labels
      expect(find.text('清单列表'), findsOneWidget);
      expect(find.text('横竖周时间表'), findsOneWidget);
      expect(find.text('整月日历'), findsOneWidget);

      // Scroll to bottom and verify subtle GitHub Star footer & zero overflow
      await tester.drag(
        find.byType(SingleChildScrollView),
        const Offset(0, -1400),
      );
      await tester.pumpAndSettle();

      final starLink = find.byKey(const Key('guide_github_star_link'));
      expect(starLink, findsOneWidget);
      expect(find.textContaining('GitHub'), findsOneWidget);
      expect(find.textContaining('Star'), findsOneWidget);
      expect(tester.getTopLeft(starLink).dy, greaterThan(tester.getTopLeft(card5Finder).dy));

      expect(tester.takeException(), isNull);
      expect(overflowErrors, isEmpty);
    },
  );

  testWidgets(
    'ToolsPage renders subtle GitHub Star footer at the very bottom without overflow on 360x780dp',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final overflowErrors = <FlutterErrorDetails>[];
      final prevOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        overflowErrors.add(details);
        prevOnError?.call(details);
      };
      addTearDown(() => FlutterError.onError = prevOnError);

      final controller = AppController();
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: ToolsPage(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      final starLink = find.byKey(const Key('tools_github_star_link'));
      await tester.scrollUntilVisible(
        starLink,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      expect(starLink, findsOneWidget);
      expect(find.textContaining('GitHub'), findsAtLeastNWidgets(1));
      expect(find.textContaining('Star'), findsOneWidget);
      expect(
        tester.getTopLeft(starLink).dy,
        greaterThan(tester.getTopLeft(find.text('关于与隐私说明')).dy),
      );

      expect(tester.takeException(), isNull);
      expect(overflowErrors, isEmpty);
    },
  );
}
