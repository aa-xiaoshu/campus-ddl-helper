import 'dart:convert';

import '../core/models/task_item.dart';
import 'chinese_notice_parser.dart';

/// 云端免费模型与本地端侧小模型共用的结构化提取 Prompt 与 JSON 解析器。
/// - 统一将杂乱群通知、课表/考试表 OCR 文本或原图提炼为简洁、可直接入库的待办/考试卡片；
/// - 具备强容错：自动剥离 `<think>...</think>` 思考过程、Markdown 代码块与多余解释文字。
class AiNoticeExtractor {
  AiNoticeExtractor._();

  static const _weekdays = ['一', '二', '三', '四', '五', '六', '日'];

  static String buildSystemPrompt(DateTime now) {
    final dateStr =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final weekday = '周${_weekdays[now.weekday - 1]}';
    return '你是高校学习待办整理助手。当前日期是 $dateStr（$weekday）。\n'
        '请从用户提供的通知文字或截图中提取所有作业、考试或学习待办，严格只返回一个 JSON 数组，不要输出任何额外解释。\n'
        '每条对象字段如下：\n'
        '- "title": 6~18字极简标题（去掉“各位同学”“麻烦大家”“请于”等客套词）\n'
        '- "kind": "assignment"（作业/实验/报告）或 "exam"（考试/测验/答辩）或 "manual"（其他待办）\n'
        '- "course": 课程名（无则为 null）\n'
        '- "deadline": 截止或考试开始时间，格式 "YYYY-MM-DD HH:MM"（若只给了日期默认 "23:59"，考试只给了日期默认 "09:00"，无时间则为 null）\n'
        '- "location": 考场/教室（无则为 null）\n'
        '- "seat": 座位号（无则为 null）\n'
        '- "note": 不超过25字的关键要求（如命名格式、提交渠道、开卷/带证件，无则为 null）\n'
        '如果没有任何有效待办，返回 []。';
  }

  static String buildTextUserPrompt(String rawText) {
    return '请将以下内容整理为简洁的待办/考试 JSON 数组：\n\n${rawText.trim()}';
  }

  static String buildImageUserPrompt() {
    return '请识别这张课表、考试安排或群通知截图中的所有作业、考试与待办事项，按要求输出纯 JSON 数组。'
        '注意准确对应表格的每一行（科目、日期时间、考场教室、座位号），去掉表头和序号。';
  }

  /// 从大模型原始输出中鲁棒提取 JSON 并转换为 [ParsedTaskDraft] 列表
  static List<ParsedTaskDraft> parseAiResponseToDrafts(
    String rawOutput, {
    DateTime? now,
  }) {
    final refNow = now ?? DateTime.now();
    var cleaned = rawOutput.trim();
    if (cleaned.isEmpty) return const [];

    // 1. 剥离推理模型的 <think>...</think> 块
    cleaned = cleaned.replaceAll(
      RegExp(r'<think>[\s\S]*?</think>', caseSensitive: false),
      '',
    ).trim();

    // 2. 剥离 ```json ... ``` 代码块围栏
    final fenceMatch = RegExp(
      r'```(?:json)?\s*([\s\S]*?)```',
      caseSensitive: false,
    ).firstMatch(cleaned);
    if (fenceMatch != null) {
      cleaned = fenceMatch.group(1)!.trim();
    }

    // 3. 定位最外层 JSON 数组或对象
    final jsonCandidate = _extractJsonSlice(cleaned);
    if (jsonCandidate == null) return const [];

    dynamic decoded;
    try {
      decoded = jsonDecode(jsonCandidate);
    } catch (_) {
      // 容错修复末尾多余逗号
      final repaired = jsonCandidate.replaceAllMapped(
        RegExp(r',\s*([\]}])'),
        (m) => m.group(1)!,
      );
      try {
        decoded = jsonDecode(repaired);
      } catch (_) {
        return const [];
      }
    }

    final rawList = <Map<String, dynamic>>[];
    if (decoded is List) {
      for (final item in decoded) {
        if (item is Map) {
          rawList.add(item.cast<String, dynamic>());
        }
      }
    } else if (decoded is Map) {
      final nested = decoded['items'] ?? decoded['tasks'] ?? decoded['data'];
      if (nested is List) {
        for (final item in nested) {
          if (item is Map) {
            rawList.add(item.cast<String, dynamic>());
          }
        }
      } else {
        rawList.add(decoded.cast<String, dynamic>());
      }
    }

    final drafts = <ParsedTaskDraft>[];
    for (final m in rawList) {
      final title = _cleanNullableString(m['title']) ?? '';
      if (title.isEmpty) continue;

      final kindRaw = (_cleanNullableString(m['kind']) ?? '').toLowerCase();
      final TaskKind kind;
      if (kindRaw == 'exam' || kindRaw.contains('考')) {
        kind = TaskKind.exam;
      } else if (kindRaw == 'manual' || kindRaw.contains('待办')) {
        kind = TaskKind.manual;
      } else {
        kind = TaskKind.assignment;
      }

      final course = _cleanNullableString(m['course'] ?? m['courseName']);
      final location = _cleanNullableString(m['location']);
      final seat = _cleanNullableString(m['seat'] ?? m['seatNumber']);
      final note = _cleanNullableString(m['note']);
      final deadlineRaw = _cleanNullableString(m['deadline'] ?? m['time']);
      final deadline = _parseDeadline(deadlineRaw, refNow: refNow);

      drafts.add(
        ParsedTaskDraft(
          title: title.length > 36 ? '${title.substring(0, 35)}…' : title,
          kind: kind,
          courseName: course,
          deadline: deadline,
          location: location,
          seatNumber: seat,
          note: note,
        ),
      );
    }

    return drafts;
  }

  static String? _extractJsonSlice(String text) {
    final firstBracket = text.indexOf('[');
    final lastBracket = text.lastIndexOf(']');
    final firstBrace = text.indexOf('{');
    final lastBrace = text.lastIndexOf('}');

    final hasArray = firstBracket >= 0 && lastBracket > firstBracket;
    final hasObject = firstBrace >= 0 && lastBrace > firstBrace;

    if (hasObject && (!hasArray || firstBrace < firstBracket)) {
      return text.substring(firstBrace, lastBrace + 1);
    }
    if (hasArray) {
      return text.substring(firstBracket, lastBracket + 1);
    }
    return null;
  }

  static String? _cleanNullableString(Object? value) {
    if (value == null) return null;
    final s = value.toString().trim();
    if (s.isEmpty ||
        s.toLowerCase() == 'null' ||
        s == '无' ||
        s == '暂无' ||
        s == 'none') {
      return null;
    }
    return s;
  }

  static DateTime? _parseDeadline(String? raw, {required DateTime refNow}) {
    if (raw == null || raw.isEmpty) return null;
    final normalized = raw.replaceAll('/', '-').replaceAll('.', '-').trim();

    // 标准 YYYY-MM-DD HH:MM 或 YYYY-MM-DDTHH:MM
    final fullMatch = RegExp(
      r'(\d{4})-(\d{1,2})-(\d{1,2})(?:[T\s]+(\d{1,2}):(\d{2}))?',
    ).firstMatch(normalized);
    if (fullMatch != null) {
      final year = int.parse(fullMatch.group(1)!);
      final month = int.parse(fullMatch.group(2)!);
      final day = int.parse(fullMatch.group(3)!);
      final hour =
          fullMatch.group(4) != null ? int.parse(fullMatch.group(4)!) : 23;
      final minute =
          fullMatch.group(5) != null ? int.parse(fullMatch.group(5)!) : 59;
      if (month >= 1 && month <= 12 && day >= 1 && day <= 31) {
        return DateTime(year, month, day, hour.clamp(0, 23), minute.clamp(0, 59));
      }
    }

    // 兜底交给中文日期解析器
    final fallback = ChineseNoticeParser.parseMultiLineText(raw, now: refNow);
    return fallback.isNotEmpty ? fallback.first.deadline : null;
  }
}
