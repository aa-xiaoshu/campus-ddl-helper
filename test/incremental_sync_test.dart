import 'dart:convert';

import 'package:campus_ddl/adapters/chaoxing/chaoxing_adapter.dart';
import 'package:campus_ddl/core/models/task_item.dart';
import 'package:campus_ddl/data/app_controller.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('增量比对逻辑 (AppController.hasTaskMeaningfulChange)', () {
    final baseTime = DateTime(2026, 12, 29, 20, 0);
    final baseTask = TaskItem(
      id: 'chaoxing:work:100:200',
      title: '第三章作业',
      kind: TaskKind.assignment,
      source: TaskSource.chaoxing,
      status: TaskStatus.pending,
      courseId: 'chaoxing:100',
      courseName: '计算机网络',
      deadline: baseTime.add(const Duration(hours: 24)),
      deadlineLabel: '剩余24小时0分',
      updatedAt: baseTime,
    );

    test('刚提交作业（pending -> submitted）必须立即识别为变动', () {
      final submitted = baseTask.copyWith(
        status: TaskStatus.submitted,
        updatedAt: baseTime.add(const Duration(seconds: 5)),
      );
      expect(AppController.hasTaskMeaningfulChange(baseTask, submitted), isTrue);
    });

    test('已批改完成（submitted -> completed）必须立即识别为变动', () {
      final submitted = baseTask.copyWith(status: TaskStatus.submitted);
      final completed = baseTask.copyWith(status: TaskStatus.completed);
      expect(AppController.hasTaskMeaningfulChange(submitted, completed), isTrue);
    });

    test('仅 30 秒相对倒计时抖动且文案相同，不触发无意义写库', () {
      final jittered = baseTask.copyWith(
        deadline: baseTask.deadline!.add(const Duration(seconds: 30)),
        updatedAt: baseTime.add(const Duration(seconds: 30)),
      );
      expect(AppController.hasTaskMeaningfulChange(baseTask, jittered), isFalse);
    });

    test('截止时间发生真实延长（>= 2 分钟）识别为变动', () {
      final extended = baseTask.copyWith(
        deadline: baseTask.deadline!.add(const Duration(hours: 12)),
      );
      expect(AppController.hasTaskMeaningfulChange(baseTask, extended), isTrue);
    });
  });

  group('学习通持久化入口令牌缓存 (ChaoxingAdapter)', () {
    test('能跨重启导入有效令牌并自动剔除超过 6 小时的过期条目', () {
      final adapter = ChaoxingAdapter();
      final now = DateTime(2026, 12, 29, 22, 0);
      final payload = jsonEncode({
        'chaoxing:fresh': {
          'enc': 'e1',
          'openc': 'o1',
          'workEnc': 'w1',
          'examEnc': 'x1',
          'effectiveCpi': '123',
          'refererUrl': 'https://mooc1.chaoxing.com/',
          'cachedAtMs': now.subtract(const Duration(hours: 2)).millisecondsSinceEpoch,
        },
        'chaoxing:expired': {
          'enc': 'e2',
          'openc': 'o2',
          'workEnc': 'w2',
          'examEnc': 'x2',
          'effectiveCpi': '456',
          'refererUrl': 'https://mooc1.chaoxing.com/',
          'cachedAtMs': now.subtract(const Duration(hours: 7)).millisecondsSinceEpoch,
        },
      });

      adapter.importTokenCacheJson(payload, now: now);
      expect(adapter.cachedTokenCount, 1);

      final exported =
          jsonDecode(adapter.exportTokenCacheJson(now: now)) as Map<String, dynamic>;
      expect(exported.containsKey('chaoxing:fresh'), isTrue);
      expect(exported.containsKey('chaoxing:expired'), isFalse);
    });

    test('损坏的 JSON 缓存会安全忽略而不抛出异常', () {
      final adapter = ChaoxingAdapter();
      adapter.importTokenCacheJson('{not-valid-json');
      expect(adapter.cachedTokenCount, 0);
    });
  });
}
