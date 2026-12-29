import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/theme.dart';
import '../../services/webview_cookie_bridge.dart';

/// 超星学习通官方网页登录页：
/// 用户直接在官方页面完成密码/验证码/学校统一认证登录，本应用绝不保存密码，
/// 仅在登录完成后通过系统 WebView CookieManager 读取 5 个核心子域的本地会话 Cookie 并加密存储。
class ChaoxingLoginPage extends StatefulWidget {
  const ChaoxingLoginPage({super.key});

  @override
  State<ChaoxingLoginPage> createState() => _ChaoxingLoginPageState();
}

class _ChaoxingLoginPageState extends State<ChaoxingLoginPage> {
  static const _defaultLoginUrl =
      'https://passport2.chaoxing.com/login?fid=&newversion=true&refer=https%3A%2F%2Fi.chaoxing.com%2F';
  static const _scuLoginUrl =
      'https://passport2.chaoxing.com/login?fid=23112&newversion=true&refer=https%3A%2F%2Fi.chaoxing.com%2F';

  late final WebViewController _webCtrl;
  bool _extracting = false;
  double _progress = 0;

  @override
  void initState() {
    super.initState();
    _webCtrl = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (p) {
            if (mounted) setState(() => _progress = p / 100.0);
          },
          onPageFinished: (url) async {
            final lower = url.toLowerCase();
            final isLoginOrSso = lower.contains('passport2.chaoxing.com/login') ||
                lower.contains('passport2.chaoxing.com/mlogin') ||
                lower.contains('passport2.chaoxing.com/v8/login') ||
                lower.contains('authserver') ||
                lower.contains('/cas/') ||
                lower.contains('ids.');
            if (lower.contains('chaoxing.com') && !isLoginOrSso) {
              // 略等 600ms，让 i.chaoxing.com 完整写入 fid / spaceFid / uf / vc3
              await Future<void>.delayed(const Duration(milliseconds: 600));
              await _tryExtractCookie(manualTrigger: false);
            }
          },
        ),
      )
      ..loadRequest(Uri.parse(_defaultLoginUrl));
  }

  Future<void> _tryExtractCookie({required bool manualTrigger}) async {
    if (_extracting) return;
    _extracting = true;
    try {
      final merged = await WebViewCookieBridge.readMergedCookies(const [
        'https://passport2.chaoxing.com/',
        'https://i.chaoxing.com/',
        'https://mooc1.chaoxing.com/',
        'https://mooc1-api.chaoxing.com/',
        'https://mooc2-ans.chaoxing.com/',
      ]);

      final hasAuth = merged.containsKey('vc3') &&
          (merged.containsKey('_uid') || merged.containsKey('UID'));

      if (hasAuth) {
        if (mounted) {
          Navigator.pop(context, WebViewCookieBridge.toHeader(merged));
        }
      } else if (manualTrigger && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('尚未检测到有效登录态，请先完成登录并进入学习通首页后再点此按钮。'),
          ),
        );
      }
    } finally {
      _extracting = false;
    }
  }

  Future<void> _showManualCookieDialog() async {
    final ctrl = TextEditingController();
    final pasted = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('手动粘贴浏览器 Cookie（备用）'),
        content: TextField(
          controller: ctrl,
          maxLines: 5,
          decoration: const InputDecoration(
            hintText: '粘贴在电脑浏览器 i.chaoxing.com 复制的整段 Cookie（含 vc3 与 _uid）',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('使用此 Cookie'),
          ),
        ],
      ),
    );
    ctrl.dispose();

    if (pasted != null && pasted.contains('vc3=') && mounted) {
      Navigator.pop(context, pasted);
    } else if (pasted != null && pasted.isNotEmpty && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('未检测到 vc3 字段，请确认复制的是完整的学习通 Cookie。')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('登录超星学习通'),
        actions: [
          TextButton(
            onPressed: () => _tryExtractCookie(manualTrigger: true),
            child: const Text('我已登录'),
          ),
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'scu') {
                _webCtrl.loadRequest(Uri.parse(_scuLoginUrl));
              } else if (v == 'default') {
                _webCtrl.loadRequest(Uri.parse(_defaultLoginUrl));
              } else if (v == 'paste') {
                _showManualCookieDialog();
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'scu',
                child: Text('切换四川大学单位/学号登录'),
              ),
              PopupMenuItem(
                value: 'default',
                child: Text('切回通用手机号/密码登录'),
              ),
              PopupMenuItem(
                value: 'paste',
                child: Text('手动粘贴浏览器 Cookie（备用）'),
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
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: const Text(
              '请使用平时上课的同一账号登录；若课程在学校学号下，可点右上角菜单切换「单位/学号登录」。本应用不记录密码。',
              style: TextStyle(fontSize: 12, color: AppPalette.cobaltBrand),
            ),
          ),
          Expanded(child: WebViewWidget(controller: _webCtrl)),
        ],
      ),
    );
  }
}
