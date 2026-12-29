import 'package:campus_ddl/adapters/yuketang/yuketang_parser.dart';
import 'package:campus_ddl/core/models/course_item.dart';
import 'package:campus_ddl/core/models/task_item.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const host = 'changjiang.yuketang.cn';
  const sampleCourse = CourseItem(
    id: 'yuketang:900100',
    platform: 'yuketang',
    courseId: '5001',
    clazzId: '900100',
    cpi: host,
    name: '离散数学（计科1班）',
    teacher: '王老师',
  );

  group('YuketangParser', () {
    test('parses classroom list JSON cleanly', () {
      const body = '''
      {
        "errcode": 0,
        "data": {
          "list": [
            {
              "classroom_id": 900100,
              "name": "计科1班",
              "course": {"id": 5001, "name": "离散数学"},
              "teacher": {"name": "王老师"}
            }
          ]
        }
      }
      ''';

      final courses = YuketangParser.parseCourseList(body, host: host);
      expect(courses, hasLength(1));
      expect(courses.first.id, 'yuketang:900100');
      expect(courses.first.platform, 'yuketang');
      expect(courses.first.name, '离散数学（计科1班）');
      expect(courses.first.cpi, host);
    });

    test('parses homework DDL, exams, graded scores, and courseware progress', () {
      final now = DateTime.utc(2026, 12, 29, 12, 0);
      final duePending = DateTime.utc(2027, 1, 2, 15, 59).millisecondsSinceEpoch;
      final dueExam = DateTime.utc(2027, 1, 9, 1, 0).millisecondsSinceEpoch;

      final body = '''
      {
        "errcode": 0,
        "data": {
          "activities": [
            {
              "type": 14,
              "courseware_id": 1001,
              "title": "第3章 图论课后作业",
              "deadline": $duePending,
              "status": 0
            },
            {
              "type": 14,
              "courseware_id": 1002,
              "title": "第2章 集合论测验",
              "status": 2,
              "score": 92.5,
              "total_score": 100
            },
            {
              "type": 17,
              "courseware_id": 1003,
              "title": "离散数学期末在线考试",
              "deadline": $dueExam,
              "status": 0
            },
            {
              "type": 15,
              "courseware_id": 2001,
              "title": "第1讲 命题逻辑课件",
              "is_finished": true
            },
            {
              "type": 15,
              "courseware_id": 2002,
              "title": "第2讲 谓词逻辑课件",
              "is_finished": false
            }
          ]
        }
      }
      ''';

      final res = YuketangParser.parseLearnLogs(
        jsonBody: body,
        course: sampleCourse,
        host: host,
        now: now,
      );

      expect(res.tasks, hasLength(3));
      expect(res.tasks[0].source, TaskSource.yuketang);
      expect(res.tasks[0].status, TaskStatus.pending);
      expect(res.tasks[0].deadline?.millisecondsSinceEpoch, duePending);

      expect(res.tasks[1].status, TaskStatus.completed);
      expect(res.tasks[2].kind, TaskKind.exam);

      expect(res.gradeStubs, hasLength(1));
      expect(res.gradeStubs.first.score, 92.5);
      expect(res.gradeStubs.first.fullScore, 100);
      expect(res.gradeStubs.first.displayGrade, '92.5 / 100');

      expect(res.completedCount, 1);
      expect(res.totalCount, 2);
      expect(res.files, hasLength(2));
    });
  });
}
