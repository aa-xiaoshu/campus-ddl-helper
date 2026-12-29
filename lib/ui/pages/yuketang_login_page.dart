import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../adapters/yuketang/yuketang_adapter.dart';
import '../../core/theme.dart';
import '../../services/webview_cookie_bridge.dart';

class YuketangLoginResult {
  const YuketangLoginResult({required this.host, required this.cookie});
  final String host;
  final String cookie;
}

/// 雨课堂 / 长江雨课堂官方网页登录页：
/// 用户选择本校站点后，在官方网页通过微信扫码或手机号验证码登录，
/// 登录后自动读取系统 WebView CookieManager 里的本地只读会话（不接触密码），
/// 同时在右上角菜单提供可选「粘贴 Cookie」兜底，方便习惯电脑端扫码的用户。
class YuketangLoginPage extends StatefulWidget {
  const YuketangLoginPage({
    super.key,
    this.initialHost = 'changjiang.yuketang.cn',
  });

  final String initialHost;

  @override
  State<YuketangLoginPage> createState() => _YuketangLoginPageState();
}

class _YuketangLoginPageState extends State<YuketangLoginPage> {
  late YuketangHost _selectedHost;
  late final WebViewController _webCtrl;
  bool _extracting = false;
  double _progress = 0;

  String get _loginUrl => 'https://${_selectedHost.domain}/web';

  @override
  void initState() {
    super.initState();
    _selectedHost = YuketangHost.fromDomain(widget.initialHost);
    _webCtrl = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setUserAgent(YuketangAdapter.desktopUa)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (p) {
            if (mounted) setState(() => _progress = p / 100.0);
          },
          onPageFinished: (url) async {
            if (url.contains('/v2/web/index')) {
              // 等待前端首屏接口把 sessionid / csrftoken 写入 CookieManager
              await Future<void>.delayed(const Duration(milliseconds: 500));
              if (!mounted) return;
              await _tryExtractSession(manualTrigger: false);
            }
          },
        ),
      )
      ..loadRequest(Uri.parse(_loginUrl));
  }

  Future<void> _tryExtractSession({required bool manualTrigger}) async {
    if (_extracting) return;
    _extracting = true;
    try {
      // 合并标准域名与所选学校子域 Cookie，后读的所选站点优先生效
      final urls = <String>{
        'https://www.yuketang.cn/',
        'https://${_selectedHost.domain}/',
      }.toList();
      final merged = await WebViewCookieBridge.readMergedCookies(urls);

      if (merged.containsKey('sessionid')) {
        if (mounted) {
          Navigator.pop(
            context,
            YuketangLoginResult(
              host: _selectedHost.domain,
              cookie: WebViewCookieBridge.toHeader(merged),
            ),
          );
        }
      } else if (manualTrigger && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              '尚未检测到雨课堂登录态（sessionid），请完成登录并看到课程列表后再点「我已登录」，或从右上角菜单粘贴电脑端 Cookie。',
            ),
          ),
        );
      }
    } finally {
      _extracting = false;
    }
  }

  String _normalizePastedCookie(String raw) {
    var cleaned = raw.replaceAll(RegExp(r'[\r\n]+'), ' ').trim();
    if (cleaned.toLowerCase().startsWith('cookie:')) {
      cleaned = cleaned.substring(7).trim();
    }
    final map = <String, String>{};
    for (final part in cleaned.split(';')) {
      final trimmed = part.trim();
      final eq = trimmed.indexOf('=');
      if (eq > 0) {
        final k = trimmed.substring(0, eq).trim();
        final v = trimmed.substring(eq + 1).trim();
        if (k.isNotEmpty && v.isNotEmpty) {
          map[k] = v;
        }
      }
    }
    return WebViewCookieBridge.toHeader(map);
  }

  Future<void> _showPasteCookieDialog() async {
    final ctrl = TextEditingController();
    String? errorText;

    final confirmedCookie = await showDialog<String>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('粘贴电脑端 Cookie'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '当前站点：${_selectedHost.domain}\n'
                  '在电脑浏览器登录雨课堂后，按 F12 → Network → 任意接口请求头中复制完整 Cookie 粘贴到下方：',
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppPalette.inkSecondary,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: ctrl,
                  maxLines: 4,
                  minLines: 3,
                  decoration: InputDecoration(
                    hintText: 'sessionid=...; csrftoken=...',
                    errorText: errorText,
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: () async {
                      final data =
                          await Clipboard.getData(Clipboard.kTextPlain);
                      final text = data?.text?.trim() ?? '';
                      if (text.isNotEmpty) {
                        ctrl.text = text;
                        setDialogState(() => errorText = null);
                      }
                    },
                    icon: const Icon(Icons.content_paste, size: 16),
                    label: const Text('从剪贴板粘贴'),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogCtx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () {
                final normalized = _normalizePastedCookie(ctrl.text);
                if (!normalized.contains('sessionid=')) {
                  setDialogState(
                    () => errorText = '未检测到 sessionid，请确认复制了登录后的完整 Cookie',
                  );
                  return;
                }
                Navigator.pop(dialogCtx, normalized);
              },
              child: const Text('确认导入'),
            ),
          ],
        ),
      ),
    );

    ctrl.dispose();
    if (confirmedCookie != null && mounted) {
      Navigator.pop(
        context,
        YuketangLoginResult(
          host: _selectedHost.domain,
          cookie: confirmedCookie,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('登录雨课堂'),
        actions: [
          TextButton(
            onPressed: () => _tryExtractSession(manualTrigger: true),
            child: const Text('我已登录'),
          ),
          PopupMenuButton<String>(
            tooltip: '更多登录方式',
            onSelected: (value) {
              if (value == 'paste_cookie') {
                _showPasteCookieDialog();
              } else if (value == 'reload') {
                _webCtrl.reload();
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem<String>(
                value: 'paste_cookie',
                child: Row(
                  children: [
                    Icon(Icons.content_paste, size: 18),
                    SizedBox(width: 8),
                    Text('粘贴 Cookie'),
                  ],
                ),
              ),
              PopupMenuItem<String>(
                value: 'reload',
                child: Row(
                  children: [
                    Icon(Icons.refresh, size: 18),
                    SizedBox(width: 8),
                    Text('刷新网页'),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          if (_progress < 1.0)
            LinearProgressIndicator(
              value: _progress,
              minHeight: 2,
              color: AppPalette.cobaltBrand,
            ),
          Container(
            width: double.infinity,
            color: AppPalette.cobaltSoft,
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text(
                      '学校站点：',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: AppPalette.cobaltBrand,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: DropdownButton<YuketangHost>(
                        isExpanded: true,
                        isDense: true,
                        value: _selectedHost,
                        underline: const SizedBox.shrink(),
                        items: YuketangHost.values
                            .map(
                              (h) => DropdownMenuItem(
                                value: h,
                                child: Text(
                                  h.label,
                                  style: const TextStyle(fontSize: 12.5),
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (next) {
                          if (next == null) return;
                          setState(() => _selectedHost = next);
                          _webCtrl.loadRequest(Uri.parse(_loginUrl));
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                const Text(
                  '手机端可点网页右上角切到「手机号验证码登录」；若习惯电脑扫码，可点本页右上角菜单「粘贴 Cookie」。',
                  style: TextStyle(fontSize: 11.5, color: AppPalette.inkSecondary),
                ),
              ],
            ),
          ),
          Expanded(child: WebViewWidget(controller: _webCtrl)),
        ],
      ),
    );
  }
}
