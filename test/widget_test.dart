import 'package:campus_ddl/core/models/task_item.dart';
import 'package:campus_ddl/core/theme.dart';
import 'package:campus_ddl/ui/widgets/task_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('TaskCard renders exam location, seat, and supports hide action',
      (WidgetTester tester) async {
    var hidden = false;
    final now = DateTime(2026, 12, 29, 12, 0);
    final task = TaskItem(
      id: 'local:exam_1',
      title: '数学分析-1 期末考试',
      kind: TaskKind.exam,
      source: TaskSource.ocrImport,
      status: TaskStatus.pending,
      courseName: '数学分析-1',
      deadline: DateTime(2026, 12, 30, 8, 30),
      location: '江安一教A座302',
      seatNumber: '18号',
      updatedAt: now,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: TaskCard(
            task: task,
            now: now,
            onHide: () => hidden = true,
            onTogglePin: () {},
            onToggleDone: () {},
          ),
        ),
      ),
    );

    expect(find.text('数学分析-1 期末考试'), findsOneWidget);
    expect(find.text('考试'), findsOneWidget);
    expect(find.text('江安一教A座302'), findsOneWidget);
    expect(find.text('座位 18号'), findsOneWidget);

    // 点右侧菜单 -> 不展示此条
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.text('不展示此条'));
    await tester.pumpAndSettle();
    expect(hidden, isTrue);
  });
}
