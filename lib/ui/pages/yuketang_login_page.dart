import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../../adapters/yuketang/yuketang_adapter.dart';
import '../../core/theme.dart';

class YuketangLoginResult {
  const YuketangLoginResult({required this.host, required this.cookie});
  final String host;
  final String cookie;
}

/// 雨课堂 / 长江雨课堂官方网页登录页：
/// 用户选择本校站点后，在官方网页通过微信扫码或手机号验证码登录，
/// 登录后自动读取 WebView CookieManager 里的本地只读会话（不接触密码）。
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
  InAppWebViewController? _webCtrl;
  bool _extracting = false;
  double _progress = 0;

  @override
  void initState() {
    super.initState();
    _selectedHost = YuketangHost.fromDomain(widget.initialHost);
  }

  String get _loginUrl => 'https://${_selectedHost.domain}/web';

  Future<void> _tryExtractSession({required bool manualTrigger}) async {
    if (_extracting) return;
    _extracting = true;
    try {
      final manager = CookieManager.instance();
      final cookies = await manager.getCookies(
        url: WebUri('https://${_selectedHost.domain}/'),
      );
      final merged = <String, String>{};
      for (final c in cookies) {
        if (c.name.isNotEmpty &&
            c.value != null &&
            c.value.toString().isNotEmpty) {
          merged[c.name] = c.value.toString();
        }
      }

      if (merged.containsKey('sessionid')) {
        final header =
            merged.entries.map((e) => '${e.key}=${e.value}').join('; ');
        if (mounted) {
          Navigator.pop(
            context,
            YuketangLoginResult(host: _selectedHost.domain, cookie: header),
          );
        }
      } else if (manualTrigger && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('尚未检测到雨课堂登录态（sessionid），请完成登录并看到课程列表后再点「我已登录」。'),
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
        title: const Text('登录雨课堂'),
        actions: [
          TextButton(
            onPressed: () => _tryExtractSession(manualTrigger: true),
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
                          _webCtrl?.loadUrl(
                            urlRequest: URLRequest(url: WebUri(_loginUrl)),
                          );
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                const Text(
                  '手机端若不方便微信扫码，可点网页右上角图标切到「手机号验证码登录」。',
                  style: TextStyle(fontSize: 11.5, color: AppPalette.inkSecondary),
                ),
              ],
            ),
          ),
          Expanded(
            child: InAppWebView(
              initialUrlRequest: URLRequest(url: WebUri(_loginUrl)),
              initialSettings: InAppWebViewSettings(
                javaScriptEnabled: true,
                domStorageEnabled: true,
                thirdPartyCookiesEnabled: true,
                userAgent: YuketangAdapter.desktopUa,
              ),
              onWebViewCreated: (ctrl) => _webCtrl = ctrl,
              onProgressChanged: (_, p) => setState(() => _progress = p / 100.0),
              onLoadStop: (_, uri) async {
                final urlStr = uri?.toString() ?? '';
                if (urlStr.contains('/v2/web/index')) {
                  await _tryExtractSession(manualTrigger: false);
                }
              },
            ),
          ),
        ],
      ),
    );
  }
}
