import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme.dart';
import '../../services/qr_router_service.dart';
import 'webview_launcher_page.dart';

/// 课堂二维码安全识别与官方跳转页（不代签、不造假，仅识别平台并快速直达官方端）。
class QrScannerPage extends StatefulWidget {
  const QrScannerPage({super.key});

  @override
  State<QrScannerPage> createState() => _QrScannerPageState();
}

class _QrScannerPageState extends State<QrScannerPage> {
  final MobileScannerController _scanner = MobileScannerController();
  QrRouteDecision? _decision;

  @override
  void dispose() {
    _scanner.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_decision != null) return;
    final raw = capture.barcodes.firstOrNull?.rawValue;
    if (raw == null || raw.trim().isEmpty) return;
    setState(() {
      _decision = QrRouterService.classify(raw);
    });
  }

  Future<void> _executeDecision(QrRouteDecision d) async {
    if (d.platform == QrPlatform.plainText) {
      await Clipboard.setData(ClipboardData(text: d.rawContent));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已复制二维码内容到剪贴板')),
      );
      return;
    }

    if (d.launchUri != null) {
      final launched = await launchUrl(
        d.launchUri!,
        mode: LaunchMode.externalApplication,
      );
      if (launched) return;
    }

    if (d.fallbackWebUrl != null && mounted) {
      await Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => WebViewLauncherPage(
            title: d.platform.label,
            url: d.fallbackWebUrl!,
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final decision = _decision;

    return Scaffold(
      appBar: AppBar(title: const Text('课堂扫码直达')),
      body: Stack(
        children: [
          MobileScanner(
            controller: _scanner,
            onDetect: _onDetect,
          ),
          Align(
            alignment: Alignment.topCenter,
            child: Container(
              margin: const EdgeInsets.all(16),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.65),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Text(
                '对准学习通 / 雨课堂 / 智慧树课堂二维码，自动识别并跳转官方端完成签到',
                style: TextStyle(color: Colors.white, fontSize: 12.5),
              ),
            ),
          ),
          if (decision != null)
            Align(
              alignment: Alignment.bottomCenter,
              child: SafeArea(
                child: Container(
                  margin: const EdgeInsets.all(16),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppPalette.surfaceCard,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppPalette.hairline),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: AppPalette.cobaltSoft,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              decision.platform.label,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: AppPalette.cobaltBrand,
                              ),
                            ),
                          ),
                          const Spacer(),
                          TextButton(
                            onPressed: () => setState(() => _decision = null),
                            child: const Text('重新扫描'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        decision.summary,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: AppPalette.inkPrimary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        decision.rawContent,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppPalette.inkMuted,
                        ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: () => _executeDecision(decision),
                          child: Text(decision.actionLabel),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
