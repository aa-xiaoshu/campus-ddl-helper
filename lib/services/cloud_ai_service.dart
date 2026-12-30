import 'dart:convert';
import 'dart:io';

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
      return extractFromText(
        config: config,
        apiKey: apiKey,
        text: mergedFallback,
        now: now,
        onProgress: onProgress,
      );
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

  /// 合并多张图片识别出的重复条目（同名同类型且时间接近 2 分钟内自动去重，并补齐缺失的考场/座位/备注）。
  static List<ParsedTaskDraft> deduplicateDrafts(List<ParsedTaskDraft> drafts) {
    String norm(String s) =>
        s.trim().toLowerCase().replaceAll(RegExp(r'[\s\-_《》【】()（）]'), '');

    final merged = <ParsedTaskDraft>[];
    for (final incoming in drafts) {
      final incomingTitle = norm(incoming.title);
      if (incomingTitle.isEmpty) continue;

      var matchedIdx = -1;
      for (var i = 0; i < merged.length; i++) {
        final existing = merged[i];
        if (existing.kind != incoming.kind) continue;
        if (norm(existing.title) != incomingTitle) continue;
        final existingCourse = existing.courseName?.trim() ?? '';
        final incomingCourse = incoming.courseName?.trim() ?? '';
        if (existingCourse.isNotEmpty &&
            incomingCourse.isNotEmpty &&
            norm(existingCourse) != norm(incomingCourse)) {
          continue;
        }
        final sameDeadline =
            (existing.deadline == null && incoming.deadline == null) ||
                (existing.deadline != null &&
                    incoming.deadline != null &&
                    existing.deadline!
                            .difference(incoming.deadline!)
                            .inMinutes
                            .abs() <
                        2);
        if (sameDeadline) {
          matchedIdx = i;
          break;
        }
      }

      if (matchedIdx < 0) {
        merged.add(incoming);
      } else {
        final existing = merged[matchedIdx];
        merged[matchedIdx] = ParsedTaskDraft(
          title: existing.title,
          kind: existing.kind,
          courseName: (existing.courseName?.trim().isNotEmpty == true)
              ? existing.courseName
              : incoming.courseName,
          deadline: existing.deadline ?? incoming.deadline,
          location: (existing.location?.trim().isNotEmpty == true)
              ? existing.location
              : incoming.location,
          seatNumber: (existing.seatNumber?.trim().isNotEmpty == true)
              ? existing.seatNumber
              : incoming.seatNumber,
          note: (existing.note?.trim().isNotEmpty == true)
              ? existing.note
              : incoming.note,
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
