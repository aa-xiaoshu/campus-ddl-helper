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
    test('parses standard /v2/api/web/courses/list JSON cleanly', () {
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
      expect(courses.first.teacher, '王老师');
      expect(courses.first.cpi, host);
    });

    test('parses fallback LMS product_list format and deduplicates classrooms', () {
      const body = '''
      {
        "code": 0,
        "msg": "ok",
        "data": {
          "product_list": [
            {
              "classroom_id": 880011,
              "course_id": 6601,
              "course_name": "机器学习导论",
              "classroom_name": "2026秋软件1班",
              "teacher_name": "张教授"
            },
            {
              "classroom_id": 880012,
              "course_id": 6602,
              "course_name": "编译原理",
              "classroom_name": "编译原理",
              "teachers": [{"name": "李老师"}, {"name": "陈老师"}]
            },
            {
              "classroom_id": 880011,
              "course_id": 6601,
              "course_name": "机器学习导论重复项"
            }
          ]
        }
      }
      ''';

      final courses = YuketangParser.parseCourseList(body, host: host);
      expect(courses, hasLength(2));
      expect(courses[0].id, 'yuketang:880011');
      expect(courses[0].courseId, '6601');
      expect(courses[0].name, '机器学习导论（2026秋软件1班）');
      expect(courses[0].teacher, '张教授');

      expect(courses[1].id, 'yuketang:880012');
      expect(courses[1].name, '编译原理');
      expect(courses[1].teacher, '李老师、陈老师');
    });

    test('throws FormatException on non-zero errcode or code', () {
      expect(
        () => YuketangParser.parseCourseList(
          '{"errcode": 50001, "errmsg": "not login"}',
          host: host,
        ),
        throwsFormatException,
      );
      expect(
        () => YuketangParser.parseCourseList(
          '{"code": 40003, "msg": "forbidden"}',
          host: host,
        ),
        throwsFormatException,
      );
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

    test('handles types 4/19/20/21, announcements, second/ms timestamps, and score edge cases', () {
      final now = DateTime.utc(2026, 12, 29, 12, 0);
      final dueSec = DateTime.utc(2027, 1, 3, 15, 59).millisecondsSinceEpoch ~/ 1000;
      final submitEndSec =
          DateTime.utc(2027, 1, 6, 14, 0).millisecondsSinceEpoch ~/ 1000;
      final dueExamMs = DateTime.utc(2027, 1, 10, 2, 0).millisecondsSinceEpoch;

      final body = '''
      {
        "errcode": 0,
        "data": {
          "activities": [
            {
              "type": 4,
              "courseware_id": 3001,
              "title": "第4章 随堂测验",
              "end_time": $dueSec,
              "status": 0,
              "score": -1,
              "total_score": 100
            },
            {
              "type": 19,
              "courseware_id": 3002,
              "title": "第5章 主观编程作业",
              "deadline": 0,
              "submit_end_time": $submitEndSec,
              "status": 0,
              "score": 0,
              "total_score": 50
            },
            {
              "type": 20,
              "courseware_id": 3003,
              "title": "期中机考",
              "deadline": $dueExamMs,
              "status": 1
            },
            {
              "type": 21,
              "courseware_id": 3004,
              "title": "第6章 分组互评作业",
              "status": 2,
              "score": 0,
              "total_score": 20
            },
            {
              "type": 21,
              "courseware_id": 3005,
              "title": "课程公告：实验报告格式要求",
              "content": "请统一提交 PDF 版本并命名为学号+姓名",
              "status": 0
            },
            {
              "type": "announcement",
              "id": 3006,
              "title": "停课调课通知",
              "description": "元旦假期顺延一周"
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

      expect(res.tasks, hasLength(6));

      // type 4 + second-level end_time + score -1 sentinel ignored
      expect(res.tasks[0].kind, TaskKind.assignment);
      expect(res.tasks[0].status, TaskStatus.pending);
      expect(res.tasks[0].deadline?.millisecondsSinceEpoch, dueSec * 1000);

      // type 19 + deadline: 0 falls through to submit_end_time (seconds) + default score 0 ignored while pending
      expect(res.tasks[1].kind, TaskKind.assignment);
      expect(res.tasks[1].status, TaskStatus.pending);
      expect(res.tasks[1].deadline?.millisecondsSinceEpoch, submitEndSec * 1000);

      // type 20 exam + submitted (no score yet) -> enters gradeStubs as 待批阅
      expect(res.tasks[2].kind, TaskKind.exam);
      expect(res.tasks[2].status, TaskStatus.submitted);
      expect(res.tasks[2].deadline?.millisecondsSinceEpoch, dueExamMs);

      // type 21 finished homework with real 0 score -> completed + 0 / 20 in gradeStubs
      expect(res.tasks[3].kind, TaskKind.assignment);
      expect(res.tasks[3].status, TaskStatus.completed);

      // type 21 announcement + string type announcement -> manual todo with note, not in gradeStubs
      expect(res.tasks[4].kind, TaskKind.manual);
      expect(res.tasks[4].note, '请统一提交 PDF 版本并命名为学号+姓名');
      expect(res.tasks[5].kind, TaskKind.manual);
      expect(res.tasks[5].note, '元旦假期顺延一周');

      // Only tasks[2] (submitted) and tasks[3] (scored 0/20) should be in gradeStubs
      expect(res.gradeStubs, hasLength(2));
      expect(res.gradeStubs[0].title, '期中机考');
      expect(res.gradeStubs[0].score, isNull);
      expect(res.gradeStubs[0].statusLabel, '待批阅');

      expect(res.gradeStubs[1].title, '第6章 分组互评作业');
      expect(res.gradeStubs[1].score, 0);
      expect(res.gradeStubs[1].fullScore, 20);
      expect(res.gradeStubs[1].displayGrade, '0 / 20');
    });
  });
}
