import 'package:campus_ddl/adapters/chaoxing/chaoxing_parser.dart';
import 'package:campus_ddl/core/models/course_item.dart';
import 'package:campus_ddl/core/models/grade_item.dart';
import 'package:campus_ddl/core/models/task_item.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final sampleCourse = const CourseItem(
    id: 'chaoxing:266900369:154167627',
    platform: 'chaoxing',
    courseId: '266900369',
    clazzId: '154167627',
    cpi: '567399422',
    name: '数学分析-1 寇老师班',
    teacher: '吕振超',
  );

  group('ChaoxingParser', () {
    test('parses course list JSON and deduplicates entries', () {
      const jsonBody = '''
      {
        "result": 1,
        "channelList": [
          {
            "cpi": 567399422,
            "content": {
              "id": 154167627,
              "course": {
                "data": [{"id": 266900369, "name": "数学分析-1 寇老师班", "teacherfactor": "吕振超"}]
              }
            }
          },
          {
            "cpi": 567399422,
            "content": {
              "id": 154879231,
              "course": {
                "data": [{"id": 267161230, "name": "军事理论", "teacherfactor": "张镭漓"}]
              }
            }
          }
        ]
      }
      ''';

      final courses = ChaoxingParser.parseCourseList(jsonBody);
      expect(courses, hasLength(2));
      expect(courses.first.id, 'chaoxing:266900369:154167627');
      expect(courses.first.teacher, '吕振超');
      expect(courses[1].name, '军事理论');
    });

    test('parses fallback desktop mooc2-ans course list HTML', () {
      const html = '''
      <ul class="course-list">
        <li class="course" courseid="266900369" clazzid="154167627" personid="567399422">
          <span class="course-name" title="数学分析-1 寇老师班">数学分析-1 寇老师班</span>
          <p title="吕振超">吕振超</p>
        </li>
      </ul>
      ''';
      final courses = ChaoxingParser.parseCourseListHtml(html);
      expect(courses, hasLength(1));
      expect(courses.first.id, 'chaoxing:266900369:154167627');
      expect(courses.first.cpi, '567399422');
      expect(courses.first.name, '数学分析-1 寇老师班');
      expect(courses.first.teacher, '吕振超');
    });

    test('parses legacy mooc1 course list links and JS token fallback', () {
      const legacyHtml = '''
      <div>
        <a href="/visit/stucoursemiddle?courseid=267161230&clazzid=154879231&cpi=567399422" title="军事理论">军事理论</a>
      </div>
      ''';
      final courses = ChaoxingParser.parseCourseListLegacyHtml(legacyHtml);
      expect(courses, hasLength(1));
      expect(courses.first.id, 'chaoxing:267161230:154879231');
      expect(courses.first.name, '军事理论');

      const jsHtml = '''
      <script>
        var enc = "enc_js_111";
        var openc = "openc_js_222";
        var workEnc = "work_js_333";
        var examEnc = "exam_js_444";
        var cpi = "567399422";
      </script>
      ''';
      final tokens = ChaoxingParser.parseCourseTokens(jsHtml);
      expect(tokens.enc, 'enc_js_111');
      expect(tokens.openc, 'openc_js_222');
      expect(tokens.workEnc, 'work_js_333');
      expect(tokens.examEnc, 'exam_js_444');
      expect(ChaoxingParser.extractCpiFromHtml(jsHtml), '567399422');
    });

    test('extracts all four read-only tokens from course shell HTML', () {
      const html = '''
      <input type="hidden" id="enc" value="enc_aaa" />
      <input type="hidden" value="openc_bbb" id="openc" />
      <input type="hidden" id="workEnc" value="work_ccc" />
      <input type="hidden" id="examEnc" value="exam_ddd" />
      ''';

      final tokens = ChaoxingParser.parseCourseTokens(html);
      expect(tokens.enc, 'enc_aaa');
      expect(tokens.openc, 'openc_bbb');
      expect(tokens.workEnc, 'work_ccc');
      expect(tokens.examEnc, 'exam_ddd');
    });

    test('parses mooc2 work list with countdown DDL and grade stubs', () {
      final now = DateTime(2026, 12, 28, 20, 0);
      const html = '''
      <div class="bottomList">
        <ul>
          <li data="https://mooc1.chaoxing.com/mooc-ans/mooc2/work/task?courseId=266900369&classId=154167627&workId=59926743&answerId=555001&enc=abc" onclick="goTask(this);">
            <div class="right-content">
              <p class="overHidden2 fl">小测5（非标）20261225</p>
              <p class="status fl">待批阅</p>
            </div>
            <div class="time">剩余67小时57分钟</div>
          </li>
          <li data="https://mooc1.chaoxing.com/mooc-ans/mooc2/work/task?courseId=266900369&classId=154167627&workId=59686408&answerId=55312700&enc=def" onclick="goTask(this);">
            <div class="right-content">
              <p class="overHidden2 fl">作业20261217</p>
              <p class="status fl">已完成</p>
            </div>
          </li>
          <li data="/mooc-ans/mooc2/work/task?workId=999001" onclick="goTask(this);">
            <div class="right-content">
              <p class="overHidden2 fl">期末复习题</p>
              <p class="status fl">未交</p>
            </div>
            <div class="time">剩余2天3小时</div>
          </li>
        </ul>
      </div>
      ''';

      final res = ChaoxingParser.parseWorkOrExamList(
        html: html,
        course: sampleCourse,
        kind: TaskKind.assignment,
        now: now,
      );

      expect(res.tasks, hasLength(3));
      expect(res.tasks[0].status, TaskStatus.submitted);
      expect(
        res.tasks[0].deadline,
        now.add(const Duration(hours: 67, minutes: 57)),
      );
      expect(res.tasks[1].status, TaskStatus.completed);
      expect(res.tasks[2].status, TaskStatus.pending);
      expect(
        res.tasks[2].deadline,
        now.add(const Duration(days: 2, hours: 3)),
      );

      // 已提交和已完成进入成绩页占位列表，未交不进入成绩页
      expect(res.gradeStubs, hasLength(2));
      expect(res.gradeStubs[0].taskId, 'chaoxing:work:266900369:59926743');
      expect(res.gradeStubs[1].taskId, 'chaoxing:work:266900369:59686408');
    });

    test('parses numeric score, full score, time range, and teacher comment', () {
      final stub = GradeItem(
        taskId: 'chaoxing:work:266900369:59618034',
        courseId: sampleCourse.id,
        courseName: sampleCourse.name,
        title: '小测4 20261216',
        statusLabel: '已完成',
        cachedAt: DateTime(2026, 12, 28),
      );

      const html = '''
      <html><body>
        <div>作业详情 小测4 20261216 题量: 1 满分: 100 作答时间: 12-16 11:16 至 12-16 11:58 80 分</div>
        <div>教师批语：第1题：莱布尼茨公式展开正确，但没算出 g 的各阶导数</div>
        <div>一. 简答题（100分）</div>
      </body></html>
      ''';

      final parsed = ChaoxingParser.parseGradeDetail(
        html: html,
        stub: stub,
        now: DateTime(2026, 12, 29),
      );
      expect(parsed.score, 80);
      expect(parsed.fullScore, 100);
      expect(parsed.displayGrade, '80 / 100');
      expect(parsed.timeRangeText, '12-16 11:16 至 12-16 11:58');
      expect(parsed.teacherComment, contains('莱布尼茨公式展开正确'));
    });

    test('marks ended Chaoxing homeworks as 已结束 and parses DOM score selectors', () {
      final now = DateTime(2026, 12, 29, 21, 0);
      const listHtml = '''
      <div class="bottomList">
        <ul>
          <li data="/mooc-ans/mooc2/work/task?workId=101" onclick="goTask(this);">
            <div class="tag work-icon icon-zy-g"></div>
            <div class="right-content">
              <p class="overHidden2 fl">期中归档</p>
              <p class="status fl">未交</p>
            </div>
          </li>
          <li data="/mooc-ans/mooc2/work/task?workId=102" onclick="goTask(this);">
            <div class="tag work-icon icon-zy-g"></div>
            <div class="right-content">
              <p class="overHidden2 fl">作业20261217</p>
              <p class="status fl">已完成</p>
            </div>
          </li>
        </ul>
      </div>
      ''';
      final res = ChaoxingParser.parseWorkOrExamList(
        html: listHtml,
        course: sampleCourse,
        kind: TaskKind.assignment,
        now: now,
      );
      expect(res.tasks[0].status, TaskStatus.expired);
      expect(res.tasks[0].countdownText(now), '已结束（未交）');
      expect(res.tasks[0].urgencyAt(now), UrgencyBucket.ended);
      expect(res.tasks[1].countdownText(now), '已结束');
      expect(res.tasks[1].urgencyAt(now), UrgencyBucket.ended);

      final stub = res.gradeStubs.first;
      const viewHtml = '''
      <html><body>
        <div class="mark_score">92.5</div>
        <div>满分: 100 作答时间: 2026-12-17 22:25 至 2026-12-23 20:00</div>
      </body></html>
      ''';
      final graded = ChaoxingParser.parseGradeDetail(
        html: viewHtml,
        stub: stub,
        now: now,
      );
      expect(graded.score, 92.5);
      expect(graded.fullScore, 100);
      expect(graded.statusLabel, '已出分');
    });

    test('reads overall total score (80) instead of question-1 .mark_score (50)', () {
      final stub = GradeItem(
        taskId: 'chaoxing:work:266900369:59999999',
        courseId: sampleCourse.id,
        courseName: sampleCourse.name,
        title: '多题综合测验',
        statusLabel: '已完成',
        cachedAt: DateTime(2026, 12, 28),
      );

      // 复现真实场景：作业总分 80 分，但第 1 题的 .mark_score 为 50 分、第 2 题为 30 分
      const multiQuestionHtml = '''
      <html><body>
        <div class="mark_table">
          <div class="infoHead">
            <span>题量: 2</span>
            <span>满分: 100</span>
            <span>作答时间: 12-16 11:16 至 12-16 11:58</span>
            <span class="resultNum"><i>80</i> 分</span>
          </div>
          <div class="mark_item">
            <h2 class="type_tit">一. 简答题（共2题，100分）</h2>
            <div class="questionLi">
              <div class="mark_score"><span class="totalScore"><i>50</i>分</span></div>
              <div>1. (简答题) 我的答案： 50 分</div>
            </div>
            <div class="questionLi">
              <div class="mark_score"><span class="totalScore"><i>30</i>分</span></div>
              <div>2. (简答题) 我的答案： 30 分</div>
            </div>
          </div>
        </div>
      </body></html>
      ''';

      final parsed = ChaoxingParser.parseGradeDetail(
        html: multiQuestionHtml,
        stub: stub,
        now: DateTime(2026, 12, 29),
      );
      expect(parsed.score, 80);
      expect(parsed.fullScore, 100);
      expect(parsed.displayGrade, '80 / 100');

      // 即使顶部没有作答时间，只要总分在头部 DOM，也绝不能被题目内部的 .mark_score(50) 覆盖
      const domOnlyMultiQuestionHtml = '''
      <html><body>
        <div class="mark_item">
          <div class="questionLi">
            <div class="mark_score">50分</div>
          </div>
        </div>
        <div class="infoHead">
          <span>满分: 100</span>
          <span class="resultNum">80</span>
        </div>
      </body></html>
      ''';
      final parsedDom = ChaoxingParser.parseGradeDetail(
        html: domOnlyMultiQuestionHtml,
        stub: stub,
        now: DateTime(2026, 12, 29),
      );
      expect(parsedDom.score, 80);
    });

    test('parses task point progress and deduplicates course files by dataId', () {
      const chapHtml = '<div>已完成任务点: <span class="num">6</span>/9</div>';
      final prog = ChaoxingParser.parseTaskPointProgress(chapHtml);
      expect(prog, isNotNull);
      expect(prog!.completed, 6);
      expect(prog.total, 9);

      const fileHtml = '''
      <a onclick="toOpen('%E5%8F%82%E8%80%83%E8%AF%BE%E4%BB%B6','afolder',1358061262)">icon</a>
      <a onclick="toOpen('%E5%8F%82%E8%80%83%E8%AF%BE%E4%BB%B6','afolder',1358061262)">title</a>
      <a onclick="toOpen('CH09%E6%95%B0%E6%8D%AE%E5%BA%93.pdf','pdf',1357364482)">pdf</a>
      ''';
      final files =
          ChaoxingParser.parseCourseFiles(html: fileHtml, course: sampleCourse);
      expect(files, hasLength(2));
      expect(files[0].name, '参考课件');
      expect(files[0].isFolder, isTrue);
      expect(files[1].name, 'CH09数据库.pdf');
      expect(files[1].fileType, 'PDF');
    });
  });
}
