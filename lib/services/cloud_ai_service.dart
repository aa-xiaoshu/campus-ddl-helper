import 'dart:convert';
import 'dart:io';

import '../core/models/task_item.dart';
import 'ai_notice_extractor.dart';
import 'chinese_notice_parser.dart';

class AiProviderPreset {
  const AiProviderPreset({
    required this.id,
    required this.name,
    required this.badge,
    required this.baseUrl,
    required this.visionModel,
    required this.textModel,
    required this.consoleUrl,
    required this.tutorialSteps,
  });

  final String id;
  final String name;
  final String badge;
  final String baseUrl;

  /// 若为空字符串表示该预设仅支持文本模型（识图时将自动先走本地离线 OCR 再交给文本模型整理）
  final String visionModel;
  final String textModel;
  final String consoleUrl;
  final List<String> tutorialSteps;

  bool get supportsVision => visionModel.isNotEmpty;
}

class CloudAiConfig {
  const CloudAiConfig({
    this.presetId = 'zhipu_free',
    this.customBaseUrl = '',
    this.customModel = '',
  });

  final String presetId;
  final String customBaseUrl;
  final String customModel;

  AiProviderPreset get preset => CloudAiService.presetById(presetId);

  String get effectiveBaseUrl {
    if (presetId == 'custom') return customBaseUrl.trim();
    return preset.baseUrl;
  }

  String get effectiveTextModel {
    if (presetId == 'custom') return customModel.trim();
    return preset.textModel;
  }

  String get effectiveVisionModel {
    if (presetId == 'custom') return customModel.trim();
    return preset.visionModel;
  }

  bool get supportsDirectImage => effectiveVisionModel.isNotEmpty;
}

class CloudAiException implements Exception {
  const CloudAiException(this.message);
  final String message;

  @override
  String toString() => message;
}

typedef ChatCompletionInvoker = Future<String> Function({
  required String baseUrl,
  required String apiKey,
  required Map<String, Object?> body,
  required Duration timeout,
});

/// 可选云端官方 API 直连服务（OpenAI Chat Completions 兼容协议）。
/// - 主推官方长期免费模型（如智谱 GLM-4V-Flash / GLM-4-Flash），无需充值；
/// - Key 仅保存在本机 Android Keystore，请求直连官方 API 域名，零中转服务器。
class CloudAiService {
  CloudAiService({
    ChatCompletionInvoker? chatInvoker,
    Duration fallbackDelay = const Duration(milliseconds: 600),
    Duration batchImageDelay = const Duration(milliseconds: 400),
  })  : _chatInvoker = chatInvoker,
        _fallbackDelay = fallbackDelay,
        _batchImageDelay = batchImageDelay;

  final ChatCompletionInvoker? _chatInvoker;
  final Duration _fallbackDelay;
  final Duration _batchImageDelay;

  static const List<AiProviderPreset> presets = [
    AiProviderPreset(
      id: 'zhipu_free',
      name: '智谱开放平台（GLM-4.6V-Flash）',
      badge: '新一代免费 SOTA · 强识图',
      baseUrl: 'https://open.bigmodel.cn/api/paas/v4',
      visionModel: 'glm-4.6v-flash',
      textModel: 'glm-4-flash',
      consoleUrl: 'https://bigmodel.cn/usercenter/proj-mgmt/apikeys',
      tutorialSteps: [
        '点下方「打开官网领免费 Key」，用手机号或微信登录智谱开放平台',
        '在 API Keys 页面点「添加新的 API Key」，名字随便填，生成后复制整串密钥',
        '切回本页粘贴到下方输入框并保存即可（默认选用新一代官方免费视觉模型 GLM-4.6V-Flash，无需充值）',
      ],
    ),
    AiProviderPreset(
      id: 'zhipu_thinking',
      name: '智谱视觉推理版（GLM-4.1V-Thinking-Flash）',
      badge: '官方免费 · 复杂表格推理',
      baseUrl: 'https://open.bigmodel.cn/api/paas/v4',
      visionModel: 'glm-4.1v-thinking-flash',
      textModel: 'glm-4-flash',
      consoleUrl: 'https://bigmodel.cn/usercenter/proj-mgmt/apikeys',
      tutorialSteps: [
        '与智谱标准版共用同一个免费 API Key，无需额外注册或充值',
        '遇到特别复杂的多列课表或密密麻麻的考试安排截图时，可切到此思考版提升准确率',
      ],
    ),
    AiProviderPreset(
      id: 'siliconflow',
      name: '硅基流动（SiliconFlow）',
      badge: '免费额度 · 支持看图',
      baseUrl: 'https://api.siliconflow.cn/v1',
      visionModel: 'Qwen/Qwen2.5-VL-7B-Instruct',
      textModel: 'Qwen/Qwen2.5-7B-Instruct',
      consoleUrl: 'https://cloud.siliconflow.cn/account/ak',
      tutorialSteps: [
        '点下方按钮打开硅基流动控制台，注册登录（新用户一般自带体验额度）',
        '在「API 密钥」页面新建一个密钥并复制完整 sk-... 字符串',
        '切回本页粘贴保存即可使用',
      ],
    ),
    AiProviderPreset(
      id: 'deepseek',
      name: 'DeepSeek 开放平台',
      badge: '文本整理（OCR+AI）',
      baseUrl: 'https://api.deepseek.com/v1',
      visionModel: '',
      textModel: 'deepseek-chat',
      consoleUrl: 'https://platform.deepseek.com/api_keys',
      tutorialSteps: [
        '点下方按钮打开 DeepSeek 开放平台并登录',
        '进入「API keys」点击创建并复制 sk-... 密钥',
        '切回本页粘贴保存（识图时会自动先用手机离线 OCR，再由 DeepSeek 整理重点）',
      ],
    ),
    AiProviderPreset(
      id: 'custom',
      name: '自定义 OpenAI 兼容接口',
      badge: '自行填写地址与模型',
      baseUrl: '',
      visionModel: '',
      textModel: '',
      consoleUrl: '',
      tutorialSteps: [
        '填写兼容 OpenAI `/chat/completions` 的 Base URL（如阿里云百炼、Kimi 或局域网 Ollama）',
        '填写模型名称与对应 API Key 后保存即可',
      ],
    ),
  ];

  static AiProviderPreset presetById(String id) {
    return presets.firstWhere(
      (p) => p.id == id,
      orElse: () => presets.first,
    );
  }

  /// 直接整理纯文本（群通知 / OCR 原文）
  Future<List<ParsedTaskDraft>> extractFromText({
    required CloudAiConfig config,
    required String apiKey,
    required String text,
    DateTime? now,
    void Function(String status)? onProgress,
  }) async {
    final model = config.effectiveTextModel;
    final baseUrl = config.effectiveBaseUrl;
    _validateConfig(baseUrl: baseUrl, model: model, apiKey: apiKey);

    final refNow = now ?? DateTime.now();
    final textCandidates = _buildTextFallbackChain(baseUrl, model);
    CloudAiException? lastError;

    for (var i = 0; i < textCandidates.length; i++) {
      final candidate = textCandidates[i];
      if (i > 0) {
        onProgress?.call('主文本模型繁忙，正在自动切换备用模型 $candidate…');
        if (_fallbackDelay > Duration.zero) {
          await Future<void>.delayed(_fallbackDelay);
        }
      }
      try {
        final content = await _invokeChatCompletion(
          baseUrl: baseUrl,
          apiKey: apiKey,
          body: {
            'model': candidate,
            'temperature': 0.1,
            'max_tokens': 1024,
            'messages': [
              {
                'role': 'system',
                'content': AiNoticeExtractor.buildSystemPrompt(refNow),
              },
              {
                'role': 'user',
                'content': AiNoticeExtractor.buildTextUserPrompt(text),
              },
            ],
          },
          timeout: const Duration(seconds: 45),
        );
        if (content.trim().isNotEmpty) {
          return AiNoticeExtractor.parseAiResponseToDrafts(content, now: refNow);
        }
        lastError = const CloudAiException('模型返回内容为空，请重试。');
      } on CloudAiException catch (e) {
        if (_isFatalNonRetryable(e)) rethrow;
        lastError = e;
      }
    }

    throw lastError ?? const CloudAiException('云端文本整理失败，请稍后重试。');
  }

  /// 直接把截图发送给视觉大模型解析（若当前预设不支持视觉模型，或视觉模型晚高峰全部 429 拥堵，则自动回退到同服务商备用视觉/文本模型）
  Future<List<ParsedTaskDraft>> extractFromImage({
    required CloudAiConfig config,
    required String apiKey,
    required String imagePath,
    String? fallbackOcrText,
    DateTime? now,
    void Function(String status)? onProgress,
  }) async {
    final visionModel = config.effectiveVisionModel;
    final cleanOcrFallback = fallbackOcrText?.trim() ?? '';
    if (visionModel.isEmpty) {
      if (cleanOcrFallback.isEmpty) {
        throw const CloudAiException('当前所选模型仅支持纯文本，请先等待离线识图提取原文后再点击 AI 整理。');
      }
      return extractFromText(
        config: config,
        apiKey: apiKey,
        text: cleanOcrFallback,
        now: now,
        onProgress: onProgress,
      );
    }

    final baseUrl = config.effectiveBaseUrl;
    _validateConfig(baseUrl: baseUrl, model: visionModel, apiKey: apiKey);

    final file = File(imagePath);
    if (!await file.exists()) {
      throw const CloudAiException('找不到所选图片文件，请重新选择截图。');
    }
    final bytes = await file.readAsBytes();
    if (bytes.length > 4500 * 1024) {
      throw const CloudAiException(
        '所选图片体积超过 4.5MB，超出免费视觉接口限制，请裁剪或换一张常规截图重试。',
      );
    }
    final mime = _guessMimeType(imagePath);
    final dataUrl = 'data:$mime;base64,${base64Encode(bytes)}';

    final refNow = now ?? DateTime.now();
    final combinedPrompt =
        '${AiNoticeExtractor.buildSystemPrompt(refNow)}\n\n'
        '${AiNoticeExtractor.buildImageUserPrompt(ocrHint: fallbackOcrText)}';

    Future<String> callVision(String modelName) {
      final isThinkingModel = modelName.toLowerCase().contains('thinking');
      final isGlm46v = modelName.toLowerCase().contains('glm-4.6v');
      // 智谱多模态官方规范：
      // 1) 把指令与图片统一放进 user.content，兼容 glm-4v-flash / glm-4.6v-flash / Qwen-VL 等全部模型；
      // 2) glm-4.6v-flash 默认开启深度思考会耗尽 max_tokens 导致 content 为空，显式关闭 thinking 既快又稳；
      // 3) glm-4v-flash 最大 max_tokens 为 1024；thinking 模型给足 3072 防思考截断。
      final payload = <String, Object?>{
        'model': modelName,
        'temperature': 0.1,
        'max_tokens': isThinkingModel ? 3072 : 1024,
        if (isGlm46v) 'thinking': {'type': 'disabled'},
        'messages': [
          {
            'role': 'user',
            'content': [
              {
                'type': 'image_url',
                'image_url': {'url': dataUrl},
              },
              {
                'type': 'text',
                'text': combinedPrompt,
              },
            ],
          },
        ],
      };
      return _invokeChatCompletion(
        baseUrl: baseUrl,
        apiKey: apiKey,
        body: payload,
        timeout: Duration(seconds: isThinkingModel ? 65 : 45),
      );
    }

    final visionCandidates = _buildVisionFallbackChain(baseUrl, visionModel);
    CloudAiException? lastError;

    for (var i = 0; i < visionCandidates.length; i++) {
      final candidate = visionCandidates[i];
      if (i > 0) {
        onProgress?.call('${visionCandidates[i - 1]} 当前繁忙，正在自动切换备用视觉模型 $candidate…');
        if (_fallbackDelay > Duration.zero) {
          await Future<void>.delayed(_fallbackDelay);
        }
      }
      try {
        final content = await callVision(candidate);
        if (content.trim().isNotEmpty) {
          return AiNoticeExtractor.parseAiResponseToDrafts(content, now: refNow);
        }
        lastError = CloudAiException('模型 $candidate 返回内容为空。');
      } on CloudAiException catch (e) {
        if (_isFatalNonRetryable(e)) rethrow;
        lastError = e;
      }
    }

    // 所有视觉模型均遇高峰限流/繁忙时，若已有离线 OCR 原文且服务商支持免费文本模型，自动回退到文本模型整理
    if (cleanOcrFallback.isNotEmpty && config.effectiveTextModel.isNotEmpty) {
      onProgress?.call('免费视觉通道当前拥堵，已自动改用文本模型 ${config.effectiveTextModel} 整理识图原文…');
      if (_fallbackDelay > Duration.zero) {
        await Future<void>.delayed(_fallbackDelay);
      }
      try {
        return await extractFromText(
          config: config,
          apiKey: apiKey,
          text: cleanOcrFallback,
          now: refNow,
          onProgress: onProgress,
        );
      } catch (_) {
        // 文本兜底也失败时优先抛出原始视觉错误，方便用户理解原因
      }
    }

    throw lastError ?? const CloudAiException('视觉模型调用失败，请稍后重试。');
  }

  /// 批量识别多张截图：
  /// - 单张直接委托 [extractFromImage]，保证与既有测试/Spy 100% 兼容；
  /// - 仅支持文本模型的预设（如 DeepSeek）直接把合并后的离线 OCR 原文一次交给 [extractFromText]；
  /// - 多张图片按张串行调用 [extractFromImage]（兼容智谱 glm-4v-flash 单图及 4.5MB 请求体限制），
  ///   每张之间留出短暂间隔并实时汇报进度，最后自动合并去重结果。
  Future<List<ParsedTaskDraft>> extractFromImages({
    required CloudAiConfig config,
    required String apiKey,
    required List<String> imagePaths,
    List<String>? fallbackOcrTexts,
    String? fallbackOcrText,
    DateTime? now,
    void Function(String status)? onProgress,
  }) async {
    final cleanedPaths = imagePaths
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();
    if (cleanedPaths.isEmpty) {
      final fallback = fallbackOcrText?.trim() ?? '';
      if (fallback.isNotEmpty) {
        return extractFromText(
          config: config,
          apiKey: apiKey,
          text: fallback,
          now: now,
          onProgress: onProgress,
        );
      }
      throw const CloudAiException('未选择任何图片。');
    }

    if (cleanedPaths.length == 1) {
      final singleFallback = (fallbackOcrTexts != null &&
              fallbackOcrTexts.isNotEmpty &&
              fallbackOcrTexts.first.trim().isNotEmpty)
          ? fallbackOcrTexts.first
          : fallbackOcrText;
      return extractFromImage(
        config: config,
        apiKey: apiKey,
        imagePath: cleanedPaths.first,
        fallbackOcrText: singleFallback,
        now: now,
        onProgress: onProgress,
      );
    }

    if (!config.supportsDirectImage) {
      final mergedFallback = (fallbackOcrText?.trim().isNotEmpty == true)
          ? fallbackOcrText!.trim()
          : (fallbackOcrTexts ?? const <String>[])
              .map((s) => s.trim())
              .where((s) => s.isNotEmpty)
              .join('\n');
      if (mergedFallback.isEmpty) {
        throw const CloudAiException('当前所选模型仅支持纯文本，请先等待离线识图提取原文后再点击 AI 整理。');
      }
      final drafts = await extractFromText(
        config: config,
        apiKey: apiKey,
        text: mergedFallback,
        now: now,
        onProgress: onProgress,
      );
      return deduplicateDrafts(drafts);
    }

    final collected = <ParsedTaskDraft>[];
    CloudAiException? lastError;
    var succeededCount = 0;

    for (var i = 0; i < cleanedPaths.length; i++) {
      final index = i + 1;
      onProgress?.call('正在云端识别第 $index/${cleanedPaths.length} 张…');
      if (i > 0 && _batchImageDelay > Duration.zero) {
        await Future<void>.delayed(_batchImageDelay);
      }
      final perImageFallback =
          (fallbackOcrTexts != null && i < fallbackOcrTexts.length)
              ? fallbackOcrTexts[i]
              : null;
      try {
        final batch = await extractFromImage(
          config: config,
          apiKey: apiKey,
          imagePath: cleanedPaths[i],
          fallbackOcrText: perImageFallback,
          now: now,
          onProgress: (msg) =>
              onProgress?.call('第 $index/${cleanedPaths.length} 张：$msg'),
        );
        succeededCount++;
        collected.addAll(batch);
      } on CloudAiException catch (e) {
        if (_isFatalNonRetryable(e)) rethrow;
        lastError = e;
      }
    }

    if (succeededCount == 0 && lastError != null) {
      throw lastError;
    }
    return deduplicateDrafts(collected);
  }

  static const List<String> _examNoiseTerms = [
    '期末考试',
    '期中考试',
    '课程考试',
    '闭卷考试',
    '开卷考试',
    '上机考试',
    '随堂考试',
    '随堂测验',
    '期末测验',
    '期中测验',
    '期末考查',
    '期中考查',
    '线上考试',
    '线下考试',
    '期末',
    '期中',
    '闭卷',
    '开卷',
    '机考',
    '笔试',
    '考试',
    '测验',
    '考查',
  ];

  static final RegExp _bracketCourseCodeRe = RegExp(
    r'[\(\[\{]\s*[a-z]{0,4}\d[\d\-_a-z]{0,16}\s*[\)\]\}]',
  );
  static final RegExp _bracketTagRe = RegExp(
    r'[\(\[\{]\s*(?:双语|全英文|英文|英|中英文|重修|缓考|补考|必修|选修|通识|限选|任选|实验班|拔尖班|荣誉|线上|线下|网考|机考|笔试|开卷|闭卷)\s*[\)\]\}]',
  );
  static final RegExp _leadingCourseCodeRe = RegExp(
    r'^(?:[a-z]{0,4}\d{5,}(?:[-_]\d+)?|\d{3,}-\d+)\s*',
  );
  static final RegExp _trailingClassNumRe = RegExp(r'(?:[-_]\d{1,3})+$');
  static final RegExp _punctSpaceRe = RegExp(
    r'''[\s\-_—–·•.,，。、:：;；!！?？'"“”‘’《》〈〉【】\[\]()（）{}「」『』/\\|~`@#\$%\^&\*\+=<>…]+''',
  );

  static String _toHalfWidth(String input) {
    final sb = StringBuffer();
    for (final rune in input.runes) {
      if (rune == 0x3000) {
        sb.write(' ');
      } else if (rune >= 0xFF01 && rune <= 0xFF5E) {
        sb.writeCharCode(rune - 0xFEE0);
      } else {
        sb.writeCharCode(rune);
      }
    }
    return sb.toString();
  }

  static String _cleanAndHalfWidth(String raw) {
    return _toHalfWidth(
      AiNoticeExtractor.normalizeSimplifiedAndClean(raw),
    ).toLowerCase().trim();
  }

  /// 标题基础归一化：简繁统一、全半角统一、小写、去除首尾课程号/课序号/教学标签及标点空白。
  static String normalizeTitle(String raw) {
    final base = _cleanAndHalfWidth(raw);
    if (base.isEmpty) return '';
    final stripped = base
        .replaceAll(_bracketCourseCodeRe, ' ')
        .replaceAll(_bracketTagRe, ' ')
        .replaceFirst(_leadingCourseCodeRe, '')
        .trim()
        .replaceFirst(_trailingClassNumRe, '')
        .replaceAll(_punctSpaceRe, '');
    if (stripped.isNotEmpty) return stripped;
    return base.replaceAll(_punctSpaceRe, '');
  }

  /// 提取核心学科/标题串：在基础归一化之上，针对考试剥离常见考试修饰词（若剥离后为空则回退到基础归一化标题）。
  static String normalizeCoreTitle(String raw, {required TaskKind kind}) {
    final normalized = normalizeTitle(raw);
    if (normalized.isEmpty) return '';
    if (kind != TaskKind.exam) return normalized;
    var core = normalized;
    for (final term in _examNoiseTerms) {
      core = core.replaceAll(term, '');
    }
    return core.isEmpty ? normalized : core;
  }

  static bool _isGenericExamTitle(String raw) {
    final normalized = normalizeTitle(raw);
    if (normalized.isEmpty) return true;
    var core = normalized;
    for (final term in _examNoiseTerms) {
      core = core.replaceAll(term, '');
    }
    return core.isEmpty;
  }

  static String _normalizeLocation(String? raw) {
    if (raw == null || raw.trim().isEmpty) return '';
    var s = _cleanAndHalfWidth(raw).replaceAll(_punctSpaceRe, '');
    s = s.replaceFirst(RegExp(r'^[0o](?=[\u4e00-\u9fff])'), '');
    return s;
  }

  /// 将「综合楼b座b303」这类重复楼座前缀归约为「综合楼b303」，同时保留「a座302」与「b座302」的区分。
  static String _canonicalLocation(String normalizedLoc) {
    if (normalizedLoc.isEmpty) return '';
    return normalizedLoc.replaceAllMapped(
      RegExp(r'([a-z])座(?=\1\d)'),
      (_) => '',
    );
  }

  static bool _doLocationsMatch(String locA, String locB) {
    if (locA.isEmpty || locB.isEmpty) return false;
    final canA = _canonicalLocation(locA);
    final canB = _canonicalLocation(locB);
    final minLen = canA.length < canB.length ? canA.length : canB.length;
    if (minLen < 3) return false;
    return canA == canB || canA.contains(canB) || canB.contains(canA);
  }

  static bool _areLocationsClearlyDifferent(String locA, String locB) {
    if (locA.isEmpty || locB.isEmpty) return false;
    return !_doLocationsMatch(locA, locB);
  }

  static String _normalizeSeat(String? raw) {
    if (raw == null || raw.trim().isEmpty) return '';
    var s = _cleanAndHalfWidth(raw).replaceAll(_punctSpaceRe, '');
    s = s.replaceAll(RegExp(r'(?:座位号|座位|座号|座|号)$'), '');
    s = s.replaceFirst(RegExp(r'^(?:座位号|座位|座号|座)'), '');
    return s;
  }

  static bool _hasConflictingExamPhase(String rawA, String rawB) {
    final a = _cleanAndHalfWidth(rawA);
    final b = _cleanAndHalfWidth(rawB);
    final aMid = a.contains('期中');
    final bMid = b.contains('期中');
    final aFin = a.contains('期末');
    final bFin = b.contains('期末');
    if ((aMid && bFin) || (aFin && bMid)) return true;
    final aMakeup = a.contains('补考') || a.contains('缓考');
    final bMakeup = b.contains('补考') || b.contains('缓考');
    if ((aMakeup && !bMakeup && (bMid || bFin)) ||
        (bMakeup && !aMakeup && (aMid || aFin))) {
      return true;
    }
    return false;
  }

  static int? _extractAssignmentIndex(String normalized) {
    const zhDigits = {
      '一': 1,
      '二': 2,
      '三': 3,
      '四': 4,
      '五': 5,
      '六': 6,
      '七': 7,
      '八': 8,
      '九': 9,
      '十': 10,
    };
    int? parseToken(String tok) {
      final asInt = int.tryParse(tok);
      if (asInt != null) return asInt;
      if (tok.length == 1) return zhDigits[tok];
      if (tok.startsWith('十') && tok.length == 2 && zhDigits.containsKey(tok[1])) {
        return 10 + zhDigits[tok[1]]!;
      }
      if (tok.endsWith('十') && tok.length == 2 && zhDigits.containsKey(tok[0])) {
        return zhDigits[tok[0]]! * 10;
      }
      if (tok.length == 3 &&
          tok[1] == '十' &&
          zhDigits.containsKey(tok[0]) &&
          zhDigits.containsKey(tok[2])) {
        return zhDigits[tok[0]]! * 10 + zhDigits[tok[2]]!;
      }
      return null;
    }

    final m = RegExp(
      r'(?:第([一二三四五六七八九十\d]{1,3})[次章讲周节]|(?:作业|实验|小测|测验|报告|任务|练习|lab|hw)([一二三四五六七八九十\d]{1,3}))',
    ).firstMatch(normalized);
    if (m == null) return null;
    final token = m.group(1) ?? m.group(2);
    if (token == null || token.isEmpty) return null;
    return parseToken(token);
  }

  static double _bigramDice(String a, String b) {
    if (a.length < 2 || b.length < 2) return 0.0;
    final gramsA = <String, int>{};
    for (var i = 0; i < a.length - 1; i++) {
      final g = a.substring(i, i + 2);
      gramsA[g] = (gramsA[g] ?? 0) + 1;
    }
    final gramsB = <String, int>{};
    for (var i = 0; i < b.length - 1; i++) {
      final g = b.substring(i, i + 2);
      gramsB[g] = (gramsB[g] ?? 0) + 1;
    }
    var intersection = 0;
    for (final entry in gramsA.entries) {
      final countB = gramsB[entry.key];
      if (countB != null) {
        intersection += entry.value < countB ? entry.value : countB;
      }
    }
    final total = (a.length - 1) + (b.length - 1);
    return total == 0 ? 0.0 : (2.0 * intersection) / total;
  }

  static int _sharedMeaningfulCharCount(String a, String b) {
    final setA = a.runes.toSet();
    final setB = b.runes.toSet();
    var count = 0;
    for (final r in setA) {
      if (setB.contains(r)) count++;
    }
    return count;
  }

  static int _sharedCjkCount(String a, String b) {
    final setA = a.runes.where((r) => r >= 0x4E00 && r <= 0x9FFF).toSet();
    final setB = b.runes.where((r) => r >= 0x4E00 && r <= 0x9FFF).toSet();
    var count = 0;
    for (final r in setA) {
      if (setB.contains(r)) count++;
    }
    return count;
  }

  static bool _isTruncatedTitle(String raw, String core) {
    final trimmed = raw.trim();
    return trimmed.endsWith('…') ||
        trimmed.endsWith('...') ||
        core.length <= 2;
  }

  static bool _isCourseCompatible(String courseA, String courseB) {
    if (courseA.isEmpty || courseB.isEmpty) return true;
    if (courseA == courseB) return true;
    final minLen = courseA.length < courseB.length ? courseA.length : courseB.length;
    if (minLen >= 2 && (courseA.contains(courseB) || courseB.contains(courseA))) {
      return true;
    }
    return _bigramDice(courseA, courseB) >= 0.60 &&
        _sharedMeaningfulCharCount(courseA, courseB) >= 2;
  }

  /// 判断两条任务/草稿是否极可能来自多张重叠截图或重复导入的同一条目。
  /// 严格保护真实考试冲突：同时段不同考场、不同学科的两门考试绝不会被误合并。
  static bool areLikelySameTask({
    required TaskKind kindA,
    required String titleA,
    String? courseNameA,
    DateTime? deadlineA,
    String? locationA,
    String? seatNumberA,
    required TaskKind kindB,
    required String titleB,
    String? courseNameB,
    DateTime? deadlineB,
    String? locationB,
    String? seatNumberB,
  }) {
    if (kindA != kindB) return false;

    final normA = normalizeTitle(titleA);
    final normB = normalizeTitle(titleB);
    if (normA.isEmpty || normB.isEmpty) return false;

    final coreA = normalizeCoreTitle(titleA, kind: kindA);
    final coreB = normalizeCoreTitle(titleB, kind: kindB);
    final courseA = normalizeCoreTitle(courseNameA ?? '', kind: kindA);
    final courseB = normalizeCoreTitle(courseNameB ?? '', kind: kindB);

    // 若双方都标注了明确且完全无关的课程名，直接判定为不同任务
    if (!_isCourseCompatible(courseA, courseB)) {
      return false;
    }

    // 同类作业若带有明确不同的序号（如 实验三 vs 实验四），不得按相似度误合并
    if (kindA == TaskKind.assignment) {
      final idxA = _extractAssignmentIndex(normA);
      final idxB = _extractAssignmentIndex(normB);
      if (idxA != null && idxB != null && idxA != idxB) {
        return false;
      }
    }

    final locA = _normalizeLocation(locationA);
    final locB = _normalizeLocation(locationB);
    final locationsMatch = _doLocationsMatch(locA, locB);
    final locationsClearlyDifferent = _areLocationsClearlyDifferent(locA, locB);

    final seatA = _normalizeSeat(seatNumberA);
    final seatB = _normalizeSeat(seatNumberB);
    final seatsMatch = seatA.isNotEmpty && seatB.isNotEmpty && seatA == seatB;
    final seatsConflict = seatA.isNotEmpty && seatB.isNotEmpty && seatA != seatB;

    final isExactOrCoreEqual =
        (normA == normB) || (coreA.length >= 2 && coreA == coreB);
    final coreContainment = coreA.length >= 2 &&
        coreB.length >= 2 &&
        (coreA.contains(coreB) || coreB.contains(coreA));

    // 一方有时间、另一方因截图边缘裁切丢失时间：仅在核心标题完全一致（或同考场+包含关系）且无明显冲突时合并
    if ((deadlineA == null) != (deadlineB == null)) {
      if (kindA == TaskKind.exam && _hasConflictingExamPhase(titleA, titleB)) {
        return false;
      }
      if (locationsClearlyDifferent || seatsConflict) {
        return false;
      }
      if (kindA == TaskKind.exam &&
          _isGenericExamTitle(titleA) &&
          _isGenericExamTitle(titleB)) {
        return courseA.length >= 2 && courseA == courseB;
      }
      if (isExactOrCoreEqual) return true;
      if (locationsMatch && coreContainment) return true;
      return false;
    }

    // 双方都有时间：必须在 15 分钟内（容忍重叠截图轻微 OCR 误读，不吞并不同场次）
    var exactSameTime = false;
    if (deadlineA != null && deadlineB != null) {
      final diffMinutes = deadlineA.difference(deadlineB).inMinutes.abs();
      if (diffMinutes > 15) return false;
      exactSameTime = diffMinutes <= 5;
    }

    if (kindA == TaskKind.exam && _hasConflictingExamPhase(titleA, titleB)) {
      return false;
    }

    // 关键负向守卫：若双方都有明确且互不包含的考场/地点，除非核心标题完全一致（且非纯泛化词“期末考试”），否则拒绝合并
    if (locationsClearlyDifferent) {
      if (!isExactOrCoreEqual) return false;
      if (kindA == TaskKind.exam &&
          _isGenericExamTitle(titleA) &&
          _isGenericExamTitle(titleB) &&
          (courseA.isEmpty || courseB.isEmpty)) {
        return false;
      }
    }

    // 1) 标题或核心学科完全一致
    if (isExactOrCoreEqual) return true;

    // 2) 核心学科包含关系（如「军事理论」vs「军事理论期末考试」、「高等代数」vs「高等代数(双语)」）
    if (coreContainment) return true;

    // 3) 课程名命中（考试场景下同一时间同一课程必为同场考试，或一方课程名命中另一方核心标题）
    if (kindA == TaskKind.exam) {
      bool pairMatches(String x, String y) {
        if (x.length < 2 || y.length < 2) return false;
        return x == y || x.contains(y) || y.contains(x);
      }

      if (pairMatches(courseA, courseB) ||
          pairMatches(courseA, coreB) ||
          pairMatches(courseB, coreA)) {
        return true;
      }
    }

    // 4) 核心学科 bigram Dice 相似度 >= 0.60 且至少共享 2 个有效字符（捕获单字 OCR 误读）
    if (coreA.length >= 2 && coreB.length >= 2) {
      final dice = _bigramDice(coreA, coreB);
      final sharedChars = _sharedMeaningfulCharCount(coreA, coreB);
      if (dice >= 0.60 && sharedChars >= 2) {
        return true;
      }
    }

    // 5) 考试在同一时刻（<= 5 分钟）且同一考场（长度 >= 3 或互包含），叠加座位一致/共享汉字/标题截断
    if (kindA == TaskKind.exam && exactSameTime && locationsMatch) {
      if (seatsMatch) return true;
      if (!seatsConflict &&
          (_sharedCjkCount(coreA, coreB) >= 1 ||
              _isTruncatedTitle(titleA, coreA) ||
              _isTruncatedTitle(titleB, coreB))) {
        return true;
      }
    }

    return false;
  }

  /// 在两个同义标题间择优保留更干净、更完整的标题（避免带原始课号前缀或被截断的标题胜出）。
  static String pickBetterTitle(
    String existingTitle,
    String incomingTitle, {
    required TaskKind kind,
  }) {
    final a = existingTitle.trim();
    final b = incomingTitle.trim();
    if (a.isEmpty) return b;
    if (b.isEmpty) return a;
    if (a == b) return a;

    int score(String raw) {
      final hw = _cleanAndHalfWidth(raw);
      final core = normalizeCoreTitle(raw, kind: kind);
      var s = 0;
      // 完整核心学科字数权重最高（优先完整课名，淘汰边缘截断残片如「事理论」）
      s += core.length * 10;
      // 惩罚截断标记
      if (raw.endsWith('…') || raw.endsWith('...')) s -= 40;
      // 惩罚原始课号前缀/括注（如 (900004020-10) 军事理论）
      if (_bracketCourseCodeRe.hasMatch(hw) ||
          _leadingCourseCodeRe.hasMatch(hw)) {
        s -= 30;
      }
      // 惩罚残留乱码或多余内部空白（如「高等代数 期末考试」不如「高等代数期末考试」）
      if (raw.contains('\uFFFD') || RegExp(r'^[0o][\u4e00-\u9fff]').hasMatch(raw)) {
        s -= 25;
      }
      s -= RegExp(r'\s+').allMatches(raw).length * 4;
      return s;
    }

    final scoreA = score(a);
    final scoreB = score(b);
    return scoreB > scoreA ? b : a;
  }

  /// 在两个考场/地点值间择优：非空优先；互包含时保留更完整的（如「江安综合楼B座B303」优于「综合楼B座B303」）。
  static String? pickBetterLocation(String? existing, String? incoming) {
    final a = existing?.trim() ?? '';
    final b = incoming?.trim() ?? '';
    if (a.isEmpty) return b.isEmpty ? null : b;
    if (b.isEmpty) return a;
    final aNoisy = RegExp(r'^[0oO][\u4e00-\u9fff]').hasMatch(a);
    final bNoisy = RegExp(r'^[0oO][\u4e00-\u9fff]').hasMatch(b);
    if (aNoisy != bNoisy) return aNoisy ? b : a;

    final locA = _normalizeLocation(a);
    final locB = _normalizeLocation(b);
    if (_doLocationsMatch(locA, locB)) {
      if (locB.length > locA.length) return b;
      if (locA.length > locB.length) return a;
    }
    return a;
  }

  /// 通用字段择优（课程名、座位号、备注）：非空优先；一方包含另一方时保留更完整的。
  static String? pickBetterField(String? existing, String? incoming) {
    final a = existing?.trim() ?? '';
    final b = incoming?.trim() ?? '';
    if (a.isEmpty) return b.isEmpty ? null : b;
    if (b.isEmpty) return a;

    final normA = _cleanAndHalfWidth(a).replaceAll(_punctSpaceRe, '');
    final normB = _cleanAndHalfWidth(b).replaceAll(_punctSpaceRe, '');
    if (normB.contains(normA) && normB.length > normA.length) {
      return b;
    }
    return a;
  }

  /// 合并多张图片识别出的重复条目（支持标题变体、边缘裁切缺时间、轻微时间/字形误差去重，并智能补齐考场/座位/备注）。
  static List<ParsedTaskDraft> deduplicateDrafts(List<ParsedTaskDraft> drafts) {
    final merged = <ParsedTaskDraft>[];
    for (final incoming in drafts) {
      if (normalizeTitle(incoming.title).isEmpty) continue;

      var matchedIdx = -1;
      for (var i = 0; i < merged.length; i++) {
        final existing = merged[i];
        if (areLikelySameTask(
          kindA: existing.kind,
          titleA: existing.title,
          courseNameA: existing.courseName,
          deadlineA: existing.deadline,
          locationA: existing.location,
          seatNumberA: existing.seatNumber,
          kindB: incoming.kind,
          titleB: incoming.title,
          courseNameB: incoming.courseName,
          deadlineB: incoming.deadline,
          locationB: incoming.location,
          seatNumberB: incoming.seatNumber,
        )) {
          matchedIdx = i;
          break;
        }
      }

      if (matchedIdx < 0) {
        merged.add(incoming);
      } else {
        final existing = merged[matchedIdx];
        merged[matchedIdx] = ParsedTaskDraft(
          title: pickBetterTitle(
            existing.title,
            incoming.title,
            kind: existing.kind,
          ),
          kind: existing.kind,
          courseName: pickBetterField(existing.courseName, incoming.courseName),
          deadline: existing.deadline ?? incoming.deadline,
          location: pickBetterLocation(existing.location, incoming.location),
          seatNumber: pickBetterField(existing.seatNumber, incoming.seatNumber),
          note: pickBetterField(existing.note, incoming.note),
        );
      }
    }
    return merged;
  }

  static bool _isFatalNonRetryable(CloudAiException e) {
    return e.message.contains('API Key 无效') ||
        e.message.contains('网络连接失败');
  }

  static List<String> _buildVisionFallbackChain(
    String baseUrl,
    String primaryModel,
  ) {
    final chain = <String>[primaryModel];
    if (baseUrl.toLowerCase().contains('bigmodel.cn')) {
      for (final fallback in const [
        'glm-4v-flash',
        'glm-4.1v-thinking-flash',
      ]) {
        if (!chain.contains(fallback)) {
          chain.add(fallback);
        }
      }
    }
    return chain;
  }

  static List<String> _buildTextFallbackChain(
    String baseUrl,
    String primaryModel,
  ) {
    final chain = <String>[primaryModel];
    if (baseUrl.toLowerCase().contains('bigmodel.cn')) {
      for (final fallback in const [
        'glm-4-flash-250414',
        'glm-4.5-flash',
      ]) {
        if (!chain.contains(fallback)) {
          chain.add(fallback);
        }
      }
    }
    return chain;
  }

  Future<String> _invokeChatCompletion({
    required String baseUrl,
    required String apiKey,
    required Map<String, Object?> body,
    Duration timeout = const Duration(seconds: 45),
  }) {
    final invoker = _chatInvoker;
    if (invoker != null) {
      return invoker(
        baseUrl: baseUrl,
        apiKey: apiKey,
        body: body,
        timeout: timeout,
      );
    }
    return _postChatCompletion(
      baseUrl: baseUrl,
      apiKey: apiKey,
      body: body,
      timeout: timeout,
    );
  }

  /// 发送一条极短探针请求验证 API Key 是否可用
  Future<String> testConnection({
    required CloudAiConfig config,
    required String apiKey,
  }) async {
    final model = config.effectiveTextModel.isNotEmpty
        ? config.effectiveTextModel
        : config.effectiveVisionModel;
    final baseUrl = config.effectiveBaseUrl;
    _validateConfig(baseUrl: baseUrl, model: model, apiKey: apiKey);

    final sw = Stopwatch()..start();
    await _postChatCompletion(
      baseUrl: baseUrl,
      apiKey: apiKey,
      body: {
        'model': model,
        'temperature': 0.1,
        'max_tokens': 16,
        'messages': [
          {'role': 'user', 'content': '只回复OK'},
        ],
      },
    );
    final sec = (sw.elapsedMilliseconds / 1000).toStringAsFixed(1);
    return '连接成功（模型 $model，耗时 ${sec}s）';
  }

  void _validateConfig({
    required String baseUrl,
    required String model,
    required String apiKey,
  }) {
    if (apiKey.trim().isEmpty) {
      throw const CloudAiException('尚未配置 API Key，请先在「工具 → AI 整理与识图引擎」中填写。');
    }
    if (baseUrl.trim().isEmpty || !baseUrl.startsWith('http')) {
      throw const CloudAiException('接口地址格式无效，请检查 Base URL。');
    }
    if (model.trim().isEmpty) {
      throw const CloudAiException('尚未填写模型名称。');
    }
  }

  Future<String> _postChatCompletion({
    required String baseUrl,
    required String apiKey,
    required Map<String, Object?> body,
    Duration timeout = const Duration(seconds: 45),
  }) async {
    final normalizedBase = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    final endpoint = normalizedBase.endsWith('/chat/completions')
        ? normalizedBase
        : '$normalizedBase/chat/completions';

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15)
      ..autoUncompress = true;
    try {
      final req = await client.postUrl(Uri.parse(endpoint));
      req.headers.set(HttpHeaders.contentTypeHeader, 'application/json; charset=utf-8');
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer ${apiKey.trim()}');
      req.add(utf8.encode(jsonEncode(body)));

      final resp = await req.close().timeout(timeout);
      final bytes = await resp.fold<List<int>>(
        <int>[],
        (acc, chunk) => acc..addAll(chunk),
      );
      final rawText = utf8.decode(bytes, allowMalformed: true);

      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        final errMsg = _extractApiErrorMessage(rawText) ?? 'HTTP ${resp.statusCode}';
        if (resp.statusCode == 401 || resp.statusCode == 403) {
          throw CloudAiException('API Key 无效或无权限（HTTP ${resp.statusCode}: $errMsg），请核对密钥后重试。');
        }
        if (resp.statusCode == 429) {
          throw CloudAiException('请求频率受限或免费额度暂满（HTTP 429: $errMsg），请稍后再试。');
        }
        throw CloudAiException('模型接口返回异常（HTTP ${resp.statusCode}: $errMsg）');
      }

      final decoded = jsonDecode(rawText);
      if (decoded is! Map<String, dynamic>) {
        throw const CloudAiException('模型返回格式异常。');
      }
      final choices = decoded['choices'];
      if (choices is! List || choices.isEmpty) {
        throw const CloudAiException('模型未返回有效结果。');
      }
      final message = (choices.first as Map)['message'];
      final content = message is Map ? message['content'] : null;
      if (content is String && content.trim().isNotEmpty) return content;
      if (content is List) {
        final joined = content
            .whereType<Map>()
            .map((e) => e['text']?.toString() ?? '')
            .join('\n');
        if (joined.trim().isNotEmpty) return joined;
      }
      // 兼容推理模型把全部输出写在 reasoning_content 的极端情况
      final reasoning = message is Map ? message['reasoning_content'] : null;
      if (reasoning is String && reasoning.trim().isNotEmpty) {
        return reasoning;
      }
      return '';
    } on CloudAiException {
      rethrow;
    } on SocketException {
      throw const CloudAiException('网络连接失败，请检查手机网络后重试。');
    } catch (e) {
      throw CloudAiException('调用 AI 接口失败：$e');
    } finally {
      client.close(force: true);
    }
  }

  String? _extractApiErrorMessage(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        final err = decoded['error'];
        if (err is Map) {
          final code = err['code']?.toString();
          final msg = err['message']?.toString();
          if (msg != null && msg.isNotEmpty) {
            return (code != null && code.isNotEmpty) ? '[$code] $msg' : msg;
          }
        }
        if (decoded['message'] != null) {
          return decoded['message'].toString();
        }
      }
    } catch (_) {}
    return null;
  }

  String _guessMimeType(String path) {
    final lower = path.toLowerCase();
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.webp')) return 'image/webp';
    return 'image/jpeg';
  }
}
