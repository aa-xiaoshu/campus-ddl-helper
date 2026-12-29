import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../../core/theme.dart';

/// 超星学习通官方网页登录页：
/// 用户直接在官方页面完成密码/验证码/学校统一认证登录，本应用绝不保存密码，
/// 仅在登录完成后通过系统 WebView CookieManager 读取本地会话 Cookie 并加密存储。
class ChaoxingLoginPage extends StatefulWidget {
  const ChaoxingLoginPage({super.key});

  @override
  State<ChaoxingLoginPage> createState() => _ChaoxingLoginPageState();
}

class _ChaoxingLoginPageState extends State<ChaoxingLoginPage> {
  static const _loginUrl =
      'https://passport2.chaoxing.com/login?fid=&newversion=true&refer=https%3A%2F%2Fi.chaoxing.com%2F';

  bool _extracting = false;
  double _progress = 0;

  Future<void> _tryExtractCookie({required bool manualTrigger}) async {
    if (_extracting) return;
    _extracting = true;
    try {
      final manager = CookieManager.instance();
      final cookiesI =
          await manager.getCookies(url: WebUri('https://i.chaoxing.com/'));
      final cookiesMooc =
          await manager.getCookies(url: WebUri('https://mooc1.chaoxing.com/'));

      final merged = <String, String>{};
      for (final c in [...cookiesI, ...cookiesMooc]) {
        if (c.name.isNotEmpty && c.value != null && c.value.toString().isNotEmpty) {
          merged[c.name] = c.value.toString();
        }
      }

      final hasAuth = merged.containsKey('vc3') &&
          (merged.containsKey('_uid') || merged.containsKey('UID'));

      if (hasAuth) {
        final header =
            merged.entries.map((e) => '${e.key}=${e.value}').join('; ');
        if (mounted) {
          Navigator.pop(context, header);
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
              '你正在访问学习通官方登录页。本应用不记录账号密码，登录成功后会自动读取本机只读会话。',
              style: TextStyle(fontSize: 12, color: AppPalette.cobaltBrand),
            ),
          ),
          Expanded(
            child: InAppWebView(
              initialUrlRequest: URLRequest(url: WebUri(_loginUrl)),
              initialSettings: InAppWebViewSettings(
                javaScriptEnabled: true,
                domStorageEnabled: true,
                thirdPartyCookiesEnabled: true,
                useShouldOverrideUrlLoading: false,
              ),
              onProgressChanged: (_, p) {
                setState(() => _progress = p / 100.0);
              },
              onLoadStop: (_, uri) async {
                final urlStr = uri?.toString() ?? '';
                if (urlStr.contains('i.chaoxing.com/base') ||
                    urlStr.contains('i.chaoxing.com/space')) {
                  await _tryExtractCookie(manualTrigger: false);
                }
              },
            ),
          ),
        ],
      ),
    );
  }
}
