import '../../core/models/course_item.dart';
import '../../core/models/task_item.dart';
import '../../services/chinese_notice_parser.dart';

class ZhihuishuPageSnapshot {
  const ZhihuishuPageSnapshot({
    required this.courses,
    required this.drafts,
  });

  final List<CourseItem> courses;
  final List<ParsedTaskDraft> drafts;
}

/// 智慧树 / 知到「用户主动点击本页提取」安全解析器。
/// 零 AES 密钥、零私有接口调用：只解析用户在官方 WebView 里肉眼可见的已渲染页面文本。
class ZhihuishuParser {
  ZhihuishuParser._();

  /// 从官方课程列表/作业列表页的可视文本中提取课程进度与作业/考试 DDL
  static ZhihuishuPageSnapshot parseVisibleText({
    required String visibleText,
    required String pageUrl,
    DateTime? now,
  }) {
    final refNow = now ?? DateTime.now();
    final lines = visibleText
        .split(RegExp(r'\r?\n'))
        .map((l) => l.replaceAll(RegExp(r'\s+'), ' ').trim())
        .where((l) => l.isNotEmpty)
        .toList();

    final courses = <CourseItem>[];
    final seenCourseNames = <String>{};

    // 1. 识别可视课程卡片（常见模式：课程标题行后紧跟「学习进度 85%」或「已完成 12/20」）
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final pctMatch = RegExp(r'(?:学习进度|总进度|进度)\s*[:：]?\s*(\d{1,3})\s*%').firstMatch(line);
      final fracMatch = RegExp(r'(?:已完成|进度)\s*[:：]?\s*(\d+)\s*/\s*(\d+)').firstMatch(line);
      if (pctMatch == null && fracMatch == null) continue;

      // 往前找最近的合理课程名行
      String? candidateName;
      for (var back = 1; back <= 3 && i - back >= 0; back++) {
        final prev = lines[i - back];
        if (_looksLikeCourseTitle(prev)) {
          candidateName = prev;
          break;
        }
      }
      if (candidateName == null || !seenCourseNames.add(candidateName)) continue;

      int completed = 0;
      int total = 100;
      if (fracMatch != null) {
        completed = int.tryParse(fracMatch.group(1)!) ?? 0;
        total = int.tryParse(fracMatch.group(2)!) ?? 0;
      } else if (pctMatch != null) {
        completed = (int.tryParse(pctMatch.group(1)!) ?? 0).clamp(0, 100);
        total = 100;
      }

      final key = candidateName.hashCode.abs().toString();
      courses.add(
        CourseItem(
          id: 'zhihuishu:$key',
          platform: 'zhihuishu',
          courseId: key,
          clazzId: key,
          cpi: pageUrl,
          name: candidateName,
          teacher: '知到 / 智慧树',
          completedTasks: completed,
          totalTasks: total,
          lastSyncedAt: refNow,
        ),
      );
    }

    // 2. 识别页面中可见的作业 / 章节测试 / 期末考试截止时间行
    final drafts = <ParsedTaskDraft>[];
    final seenDraftKeys = <String>{};

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (!line.contains('截止') &&
          !line.contains('结束') &&
          !line.contains('考试时间') &&
          !line.contains('作答时间')) {
        continue;
      }

      final deadline = ChineseNoticeParser.extractDateTime(line, refNow);
      if (deadline == null) continue;

      var title = line
          .replaceAll(RegExp(r'(?:截止|结束|考试|作答)时间.*'), '')
          .trim();
      if (title.length < 2 && i > 0) {
        title = lines[i - 1];
      }
      if (title.isEmpty) title = '知到待办';

      final isExam = title.contains('考试') ||
          title.contains('期末') ||
          line.contains('考试');
      final key = '$title@${deadline.millisecondsSinceEpoch}';
      if (!seenDraftKeys.add(key)) continue;

      drafts.add(
        ParsedTaskDraft(
          title: title.length > 36 ? '${title.substring(0, 36)}…' : title,
          kind: isExam ? TaskKind.exam : TaskKind.assignment,
          courseName: courses.length == 1 ? courses.first.name : '知到 / 智慧树',
          deadline: deadline,
          note: line,
        ),
      );
    }

    return ZhihuishuPageSnapshot(courses: courses, drafts: drafts);
  }

  static bool _looksLikeCourseTitle(String line) {
    if (line.length < 2 || line.length > 40) return false;
    const noise = [
      '全部课程',
      '我的课程',
      '学分课',
      '兴趣课',
      '继续学习',
      '去学习',
      '作业考试',
      '学习进度',
      '已完成',
      '未开始',
    ];
    if (noise.any((n) => line == n || line.startsWith('进度'))) return false;
    if (RegExp(r'^\d+%?$').hasMatch(line)) return false;
    return true;
  }
}
