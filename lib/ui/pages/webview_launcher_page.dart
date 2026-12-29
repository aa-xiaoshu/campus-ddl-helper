import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme.dart';

/// 官方页面安全承接页：所有写操作（交作业、签到、下载资料、智慧树浏览）都在官方原页面由本人手动完成。
class WebViewLauncherPage extends StatefulWidget {
  const WebViewLauncherPage({
    super.key,
    required this.title,
    required this.url,
  });

  final String title;
  final String url;

  @override
  State<WebViewLauncherPage> createState() => _WebViewLauncherPageState();
}

class _WebViewLauncherPageState extends State<WebViewLauncherPage> {
  double _progress = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: '在外部浏览器/官方 App 打开',
            icon: const Icon(Icons.open_in_browser),
            onPressed: () async {
              final uri = Uri.tryParse(widget.url);
              if (uri != null) {
                await launchUrl(uri, mode: LaunchMode.externalApplication);
              }
            },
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
          Expanded(
            child: InAppWebView(
              initialUrlRequest: URLRequest(url: WebUri(widget.url)),
              initialSettings: InAppWebViewSettings(
                javaScriptEnabled: true,
                domStorageEnabled: true,
                thirdPartyCookiesEnabled: true,
              ),
              onProgressChanged: (_, p) {
                setState(() => _progress = p / 100.0);
              },
            ),
          ),
        ],
      ),
    );
  }
}
