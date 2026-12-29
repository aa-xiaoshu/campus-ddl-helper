import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme.dart';
import '../../data/app_controller.dart';
import '../../services/cloud_ai_service.dart';
import '../widgets/app_toast.dart';

/// AI 整理与识图引擎配置页（官方免费 / 自配 API Key，内置一键直达官网与 3 步教程）。
class AiSettingsPage extends StatefulWidget {
  const AiSettingsPage({super.key, required this.controller});

  final AppController controller;

  @override
  State<AiSettingsPage> createState() => _AiSettingsPageState();
}

class _AiSettingsPageState extends State<AiSettingsPage> {
  late String _presetId;
  late final TextEditingController _baseUrlCtrl;
  late final TextEditingController _modelCtrl;
  final _apiKeyCtrl = TextEditingController();
  bool _obscureKey = true;
  bool _isTesting = false;
  String? _testFeedback;
  bool _testSucceeded = false;

  @override
  void initState() {
    super.initState();
    final cfg = widget.controller.cloudAiConfig;
    _presetId = cfg.presetId;
    _baseUrlCtrl = TextEditingController(text: cfg.customBaseUrl);
    _modelCtrl = TextEditingController(text: cfg.customModel);
  }

  @override
  void dispose() {
    _baseUrlCtrl.dispose();
    _modelCtrl.dispose();
    _apiKeyCtrl.dispose();
    super.dispose();
  }

  CloudAiConfig get _draftConfig => CloudAiConfig(
        presetId: _presetId,
        customBaseUrl: _baseUrlCtrl.text.trim(),
        customModel: _modelCtrl.text.trim(),
      );

  Future<void> _openConsoleUrl(String url) async {
    if (url.isEmpty) return;
    final uri = Uri.parse(url);
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      showAppToast(context, '未能唤起浏览器，请手动访问：$url');
    }
  }

  Future<void> _saveCloudConfig() async {
    final keyText = _apiKeyCtrl.text.trim();
    if (keyText.isEmpty && !widget.controller.hasCloudAiKey) {
      showAppToast(context, '请先粘贴从官网复制的 API Key');
      return;
    }
    if (_presetId == 'custom') {
      if (_baseUrlCtrl.text.trim().isEmpty || _modelCtrl.text.trim().isEmpty) {
        showAppToast(context, '自定义接口需要填写 Base URL 和模型名称');
        return;
      }
    }
    await widget.controller.saveCloudAiSettings(
      config: _draftConfig,
      apiKey: keyText.isEmpty ? null : keyText,
    );
    _apiKeyCtrl.clear();
    if (!mounted) return;
    showAppToast(context, '已保存到本机加密存储');
  }

  Future<void> _testCloudConfig() async {
    setState(() {
      _isTesting = true;
      _testFeedback = null;
    });
    try {
      final msg = await widget.controller.testCloudAiConnection(
        overrideConfig: _draftConfig,
        overrideApiKey: _apiKeyCtrl.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        _testSucceeded = true;
        _testFeedback = msg;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _testSucceeded = false;
        _testFeedback = e.toString();
      });
    } finally {
      if (mounted) {
        setState(() => _isTesting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        final preset = CloudAiService.presetById(_presetId);

        return Scaffold(
          appBar: AppBar(title: const Text('AI 整理与识图引擎')),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 36),
            children: [
              // 官方免费 / 自配 API Key（支持直接看复杂截图）
              _buildSectionHeader(
                title: '官方免费 / 自配 API（直接看复杂截图与整理通知）',
                statusText: ctrl.hasCloudAiKey ? '已配置' : '未配置',
                statusActive: ctrl.hasCloudAiKey,
              ),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '选择服务商（默认智谱官方免费视觉模型，无需充值，一般 2~4 秒出结果）：',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: AppPalette.inkSecondary,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String>(
                        initialValue: _presetId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'AI 服务商预设',
                        ),
                        items: CloudAiService.presets.map((p) {
                          return DropdownMenuItem<String>(
                            value: p.id,
                            child: Text(
                              '${p.name} · ${p.badge}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 13.5),
                            ),
                          );
                        }).toList(),
                        onChanged: (v) {
                          if (v == null) return;
                          setState(() {
                            _presetId = v;
                            _testFeedback = null;
                          });
                        },
                      ),
                      if (preset.consoleUrl.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: AppPalette.paperCanvas,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: AppPalette.hairline),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Icon(
                                    Icons.menu_book_outlined,
                                    size: 16,
                                    color: AppPalette.cobaltBrand,
                                  ),
                                  const SizedBox(width: 6),
                                  const Text(
                                    '3 步免费获取 Key 教程',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: AppPalette.inkPrimary,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              for (var i = 0; i < preset.tutorialSteps.length; i++)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 5),
                                  child: Text(
                                    '${i + 1}. ${preset.tutorialSteps[i]}',
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      color: AppPalette.inkSecondary,
                                      height: 1.4,
                                    ),
                                  ),
                                ),
                              const SizedBox(height: 6),
                              SizedBox(
                                width: double.infinity,
                                child: FilledButton.tonalIcon(
                                  onPressed: () =>
                                      _openConsoleUrl(preset.consoleUrl),
                                  icon: const Icon(Icons.open_in_new, size: 17),
                                  label: Text(
                                    _presetId == 'zhipu_free'
                                        ? '打开智谱官网免费领 Key'
                                        : '打开官网 API Key 页面',
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      if (_presetId == 'custom') ...[
                        const SizedBox(height: 12),
                        TextField(
                          controller: _baseUrlCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Base URL',
                            hintText: '如：https://dashscope.aliyuncs.com/compatible-mode/v1',
                          ),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _modelCtrl,
                          decoration: const InputDecoration(
                            labelText: '模型名称',
                            hintText: '如：qwen-vl-plus 或 qwen-turbo',
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      TextField(
                        controller: _apiKeyCtrl,
                        obscureText: _obscureKey,
                        decoration: InputDecoration(
                          labelText: ctrl.hasCloudAiKey
                              ? 'API Key（已加密保存，留空则沿用原密钥）'
                              : '粘贴 API Key',
                          hintText: '粘贴从官网复制的完整密钥…',
                          suffixIcon: IconButton(
                            onPressed: () =>
                                setState(() => _obscureKey = !_obscureKey),
                            icon: Icon(
                              _obscureKey
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                              size: 20,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton(
                            onPressed: _saveCloudConfig,
                            child: const Text('保存配置'),
                          ),
                          OutlinedButton.icon(
                            onPressed: _isTesting ? null : _testCloudConfig,
                            icon: _isTesting
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.bolt_outlined, size: 17),
                            label: const Text('测试连通'),
                          ),
                          if (ctrl.hasCloudAiKey)
                            TextButton(
                              onPressed: () async {
                                await ctrl.clearCloudAiKey();
                                if (!context.mounted) return;
                                showAppToast(context, '已清除本地 API Key');
                              },
                              child: const Text(
                                '清除 Key',
                                style: TextStyle(color: AppPalette.urgencyRed),
                              ),
                            ),
                        ],
                      ),
                      if (_testFeedback != null) ...[
                        const SizedBox(height: 10),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: _testSucceeded
                                ? AppPalette.cobaltSoft
                                : AppPalette.urgencyRedSoft,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            _testFeedback!,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: _testSucceeded
                                  ? AppPalette.cobaltBrand
                                  : AppPalette.urgencyRed,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildSectionHeader({
    required String title,
    required String statusText,
    required bool statusActive,
  }) {
    return Padding(
      padding: const EdgeInsets.only(left: 2, bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppPalette.inkSecondary,
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: statusActive
                  ? AppPalette.cobaltSoft
                  : AppPalette.paperCanvas,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: statusActive
                    ? AppPalette.cobaltBrand.withValues(alpha: 0.35)
                    : AppPalette.hairline,
              ),
            ),
            child: Text(
              statusText,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: statusActive
                    ? AppPalette.cobaltBrand
                    : AppPalette.inkMuted,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
