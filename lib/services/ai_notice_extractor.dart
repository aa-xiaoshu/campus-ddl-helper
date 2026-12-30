import 'dart:convert';

import '../core/models/task_item.dart';
import 'chinese_notice_parser.dart';

/// 云端免费模型与离线 OCR 共用的结构化提取 Prompt、简繁归一化与 JSON 容错解析器。
/// - 强制使用标准中国大陆简体中文，并内置高频高校/学术繁转简与乱码清洗，杜绝繁体字与乱码；
/// - 具备强容错：自动剥离 `<think>...</think>` 思考过程、Markdown 代码块与尾逗号。
class AiNoticeExtractor {
  AiNoticeExtractor._();

  static const _weekdays = ['一', '二', '三', '四', '五', '六', '日'];

  /// 高频高校通知/课表/考试场景繁转简映射表（同步净化离线 OCR 与视觉模型输出）
  static const Map<String, String> _tradToSimp = {
    '學': '学', '習': '习', '課': '课', '業': '业', '專': '专', '試': '试',
    '驗': '验', '報': '报', '計': '计', '機': '机', '數': '数', '據': '据',
    '庫': '库', '網': '网', '絡': '络', '線': '线', '導': '导', '論': '论',
    '統': '统', '體': '体', '係': '系', '構': '构', '實': '实', '踐': '践',
    '設': '设', '軟': '软', '應': '应', '時': '时', '間': '间', '點': '点',
    '週': '周', '節': '节', '號': '号', '樓': '楼', '區': '区', '館': '馆',
    '場': '场', '開': '开', '閉': '闭', '師': '师', '評': '评', '語': '语',
    '錄': '录', '檔': '档', '頁': '页', '備': '备', '註': '注', '說': '说',
    '請': '请', '於': '于', '與': '与', '為': '为', '無': '无', '對': '对',
    '關': '关', '從': '从', '進': '进', '過': '过', '這': '这', '個': '个',
    '們': '们', '發': '发', '會': '会', '後': '后', '長': '长', '門': '门',
    '問': '问', '題': '题', '結': '结', '總': '总', '滿': '满', '補': '补',
    '複': '复', '預': '预', '準': '准', '參': '参', '單': '单', '雙': '双',
    '幾': '几', '離': '离', '運': '运', '籌': '筹', '優': '优', '編': '编',
    '譯': '译', '匯': '汇', '彙': '汇', '輯': '辑', '壓': '压', '縮': '缩',
    '傳': '传', '載': '载', '顯': '显', '確': '确', '認': '认', '終': '终',
    '歷': '历', '經': '经', '濟': '济', '藝': '艺', '術': '术', '漢': '汉',
    '國': '国', '東': '东', '華': '华', '義': '义', '馬': '马', '醫': '医',
    '藥': '药', '農': '农', '書': '书', '圖': '图', '電': '电', '腦': '脑',
    '資': '资', '訊': '讯', '處': '处', '動': '动', '務': '务', '組': '组',
    '織': '织', '價': '价', '測': '测', '選': '选', '擇': '择', '寫': '写',
    '讀': '读', '聽': '听', '講': '讲', '練': '练', '屆': '届', '級': '级',
    '類': '类', '別': '别', '項': '项', '標': '标', '碼': '码', '證': '证',
    '聯': '联', '郵': '邮', '佈': '布', '規': '规', '範': '范', '圍': '围',
    '內': '内', '視': '视', '頻': '频', '劃': '划', '檢': '检', '審': '审',
    '辯': '辩', '綜': '综', '競': '竞', '賽': '赛', '獎': '奖', '勵': '励',
    '績': '绩', '緩': '缓', '繳': '缴', '遞': '递', '紙': '纸', '質': '质',
    '筆': '笔', '記': '记', '帶': '带', '張': '张', '隊': '队', '員': '员',
    '簽': '签', '遲': '迟', '曠': '旷', '條': '条', '詳': '详', '細': '细',
    '齊': '齐', '嚴': '严', '執': '执', '棟': '栋', '層': '层', '廳': '厅',
    '鐘': '钟', '萬': '万', '億': '亿', '兩': '两', '歲': '岁', '鍛': '锻',
    '煉': '炼', '創': '创', '滲': '渗', '積': '积', '軍': '军', '綱': '纲',
  };

  /// 将文本归一化为标准简体中文，并清除替换符/控制字符/连续无意义符号乱码
  static String normalizeSimplifiedAndClean(String input) {
    if (input.isEmpty) return '';
    final sb = StringBuffer();
    for (final rune in input.runes) {
      // 跳过控制字符（保留换行与制表）、Unicode 替换符 \uFFFD、私用区字符
      if (rune == 0xFFFD ||
          (rune < 0x20 && rune != 0x0A && rune != 0x0D && rune != 0x09) ||
          (rune >= 0xE000 && rune <= 0xF8FF)) {
        continue;
      }
      final ch = String.fromCharCode(rune);
      sb.write(_tradToSimp[ch] ?? ch);
    }
    return sb
        .toString()
        .replaceAll(RegExp(r'[|¦~^`]{2,}'), ' ')
        .replaceAll(RegExp(r'[ \t]{2,}'), ' ')
        .trim();
  }

  static String buildSystemPrompt(DateTime now) {
    final dateStr =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final weekday = '周${_weekdays[now.weekday - 1]}';
    final yearRule = now.month >= 10
        ? '4. 跨年规则：当前为 ${now.year} 年 ${now.month} 月，若图中或通知仅写月日（如“1月5日”“01-08”）而未写年份，次年初（1~3月）日期的年份必须填 ${now.year + 1} 年（如 "${now.year + 1}-01-05"），严禁输出 ${now.year} 或 2023/2024/2025 等过去年份！\n'
        : '4. 年份规则：当前为 ${now.year} 年，若图中或通知仅写月日而未写年份，默认使用 ${now.year} 年，严禁输出 2023/2024/2025 等过去年份。\n';
    return '你是中国高校学习待办整理助手。当前日期是 $dateStr（$weekday）。\n'
        '硬性要求：\n'
        '1. 所有输出必须全部使用【标准中国大陆简体中文】，严禁输出任何繁体字、异体字、乱码或无意义符号。\n'
        '2. 看不清或图中没有的字段直接填 null，严禁瞎猜或编造内容。\n'
        '3. 只返回一个合法 JSON 数组，不要输出任何额外解释或客套话。\n'
        '$yearRule\n'
        '数组每条对象字段：\n'
        '- "title": 6~18字简体中文精简标题（去掉“各位同学”“麻烦大家”“请于”等客套词）\n'
        '- "kind": "assignment"（作业/实验/报告）或 "exam"（考试/测验/答辩）或 "manual"（其他待办）\n'
        '- "course": 课程名（无则为 null）\n'
        '- "deadline": 截止或考试开始时间，格式 "YYYY-MM-DD HH:MM"（作业只给日期默认 "23:59"，考试只给日期默认 "09:00"，无时间填 null）\n'
        '- "location": 考场/教室（无则为 null）\n'
        '- "seat": 座位号（无则为 null）\n'
        '- "note": 不超过25字的关键要求（提交方式、文件命名、开卷/带证件等，无则为 null）\n'
        '如果没有任何有效待办，返回 []。';
  }

  static String buildTextUserPrompt(String rawText) {
    return '请将以下中文通知整理为简洁、标准简体中文的待办/考试 JSON 数组：\n\n${rawText.trim()}';
  }

  static String buildImageUserPrompt({String? ocrHint}) {
    final base = '请仔细识别这张课表、考试安排或群聊截图中的所有作业、考试与待办事项，按要求全部用简体中文输出纯 JSON 数组。'
        '注意逐行核对表格中的课程名、日期时间、考场教室和座位号，去掉表头与序号，不要编造图中不存在的内容。';
    final hint = ocrHint?.trim() ?? '';
    if (hint.isEmpty) return base;
    final clipped = hint.length > 900 ? hint.substring(0, 900) : hint;
    return '$base\n\n以下是手机离线 OCR 初步提取的参考文字（可能有错字或繁体，请以原图为准并纠正）：\n$clipped';
  }

  /// 从大模型原始输出中鲁棒提取 JSON 并转换为 [ParsedTaskDraft] 列表
  static List<ParsedTaskDraft> parseAiResponseToDrafts(
    String rawOutput, {
    DateTime? now,
    String? sourceText,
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
      final deadline = _parseDeadline(
        deadlineRaw,
        refNow: refNow,
        sourceText: sourceText,
      );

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
    final s = normalizeSimplifiedAndClean(value.toString());
    if (s.isEmpty ||
        s.toLowerCase() == 'null' ||
        s == '无' ||
        s == '暂无' ||
        s == 'none') {
      return null;
    }
    return s;
  }

  static DateTime? _parseDeadline(
    String? raw, {
    required DateTime refNow,
    String? sourceText,
  }) {
    if (raw == null || raw.isEmpty) return null;
    final normalized = raw.replaceAll('/', '-').replaceAll('.', '-').trim();

    final fullMatch = RegExp(
      r'(\d{4})\s*[-年]\s*(\d{1,2})\s*[-月]\s*(\d{1,2})(?:(?:\s*[日号]\s*|[T\s]+)(\d{1,2})\s*[:：]\s*(\d{2})|(?:\s*[日号])?)',
    ).firstMatch(normalized);
    if (fullMatch != null) {
      final year = int.parse(fullMatch.group(1)!);
      final month = int.parse(fullMatch.group(2)!);
      final day = int.parse(fullMatch.group(3)!);
      final rawHour =
          fullMatch.group(4) != null ? int.parse(fullMatch.group(4)!) : 23;
      final rawMinute =
          fullMatch.group(5) != null ? int.parse(fullMatch.group(5)!) : 59;
      final int hour;
      final int minute;
      if (rawHour == 24 && rawMinute == 0) {
        hour = 23;
        minute = 59;
      } else {
        hour = rawHour.clamp(0, 23);
        minute = rawMinute.clamp(0, 59);
      }

      final parsed = _checkedDate(year, month, day, hour, minute);
      if (parsed == null) return null;

      // 硬兜底：若原文并未显式写出该年月，且模型输出了明显陈旧的过去日期（> 150 天前，
      // 典型如训练语料年份幻觉 2024-01-05 或 12 月末漏跨年输出 2026-01-05），
      // 自动以 refNow 为基准重新解析正确年份，彻底杜绝“逾期1091天”类错误。
      final explicitlyMentioned = _sourceExplicitlyMentionsYearMonth(
        sourceText,
        year,
        month,
        day,
      );
      if (!explicitlyMentioned &&
          parsed.isBefore(refNow.subtract(const Duration(days: 150)))) {
        return _reResolveStaleYear(refNow, month, day, hour, minute);
      }
      return parsed;
    }

    final direct = ChineseNoticeParser.extractDateTime(raw, refNow);
    if (direct != null) return direct;
    final fallback = ChineseNoticeParser.parseMultiLineText(raw, now: refNow);
    return fallback.isNotEmpty ? fallback.first.deadline : null;
  }

  static DateTime? _checkedDate(int y, int m, int d, int h, int min) {
    if (m < 1 || m > 12 || d < 1 || d > 31) return null;
    final date = DateTime(y, m, d, h, min);
    return date.month == m && date.day == d ? date : null;
  }

  static bool _sourceExplicitlyMentionsYearMonth(
    String? sourceText,
    int year,
    int month,
    int day,
  ) {
    if (sourceText == null || sourceText.isEmpty) return false;
    final mNoPad = '$month';
    final mPad = month.toString().padLeft(2, '0');
    final mPattern = mNoPad == mPad ? mPad : '(?:$mPad|$mNoPad)';
    if (RegExp('(?<!\\d)$year\\s*[-/.年]\\s*$mPattern(?!\\d)')
        .hasMatch(sourceText)) {
      return true;
    }
    final compact = '$year$mPad${day.toString().padLeft(2, '0')}';
    return sourceText.contains(compact);
  }

  static DateTime? _reResolveStaleYear(
    DateTime refNow,
    int month,
    int day,
    int hour,
    int minute,
  ) {
    final pastThreshold = refNow.subtract(const Duration(days: 60));

    // 若当前在年初（1~2月）且目标月日在 11~12 月，优先落到去年末（最近 60 天内）
    if (refNow.month <= 2 && month >= 11) {
      final prevYearDate =
          _checkedDate(refNow.year - 1, month, day, hour, minute);
      if (prevYearDate != null && !prevYearDate.isBefore(pastThreshold)) {
        return prevYearDate;
      }
    }

    final sameYear = _checkedDate(refNow.year, month, day, hour, minute);
    if (sameYear == null) {
      final nextYear = _checkedDate(refNow.year + 1, month, day, hour, minute);
      if (nextYear != null && !nextYear.isBefore(pastThreshold)) {
        return nextYear;
      }
      return null;
    }
    if (sameYear.isBefore(pastThreshold)) {
      return _checkedDate(refNow.year + 1, month, day, hour, minute);
    }
    return sameYear;
  }
}
