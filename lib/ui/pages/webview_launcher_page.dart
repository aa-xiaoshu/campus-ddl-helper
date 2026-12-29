import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/theme.dart';
import '../widgets/app_toast.dart';

/// 官方页面安全承接页：所有写操作（交作业、签到、下载资料、查看批阅详情）都在官方原页面由本人手动完成。
/// - 默认开启「手机排版」模式：自动注入移动端 viewport 与响应式重排样式，解决学习通等桌面网页
///   在手机上出现超宽页面、需要反复双指缩放拖动的痛点；
/// - 保留弹窗与富文本答题框完整可用，同时支持一键切换「原版视图（自动缩放到屏宽）」。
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
  late final WebViewController _webCtrl;
  double _progress = 0;
  bool _mobileFitMode = true;
  bool _canGoBack = false;
  Timer? _delayedReflowTimer;

  static const String _mobileReflowCss = r'''
html, body {
  max-width: 100vw !important;
  min-width: 0 !important;
  width: 100% !important;
  overflow-x: hidden !important;
  box-sizing: border-box !important;
  margin: 0 !important;
  padding: 0 !important;
  -webkit-text-size-adjust: 100% !important;
}
body {
  padding: 10px 12px 44px 12px !important;
  font-size: 15px !important;
  line-height: 1.6 !important;
  word-break: break-word !important;
  background: #f7f8fa !important;
}
/* 隐藏桌面端冗余顶部导航栏，保留核心题目/成绩/提交区域 */
.subNav, .topNav, .header_box, .header, .nav_top, .breadCrumb {
  display: none !important;
}
/* 解除桌面端固定宽容器与左右双栏浮动，适配手机单栏阅读与作答 */
.fanyaPage, .fanya_left, .fanya_right, .mark_table, .mark_item, .mark_title,
.mark_name, .mark_answer, .mark_score, .mark_fill, .mark_key, .padBom50,
.padTop20, .ceyan_name, .TiMu, .Zy_TItle, .questionLi, .stem_answer,
.answerCard, .topicNumber, .topicNumber_list, .mark_right, .left, .right,
.main, .main_content, .content, .container, .wrap, .wrapper, .box,
.py_detail, .stu_work, .work_box, .exam_box, .edu-container {
  width: 100% !important;
  max-width: 100% !important;
  min-width: 0 !important;
  float: none !important;
  position: static !important;
  left: auto !important;
  right: auto !important;
  top: auto !important;
  margin-left: 0 !important;
  margin-right: 0 !important;
  box-sizing: border-box !important;
}
.mark_table, .mark_item, .questionLi, .TiMu, .answerCard {
  background: #ffffff !important;
  border-radius: 10px !important;
  padding: 12px !important;
  margin-bottom: 10px !important;
  box-shadow: 0 1px 4px rgba(0, 0, 0, 0.04) !important;
}
/* 保护图片、表格、公式与富文本编辑器不超出屏幕，不破坏 iframe 编辑器高度 */
img, video, canvas, svg {
  max-width: 100% !important;
  height: auto !important;
}
iframe, textarea, input[type="text"], input[type="search"], .edui-editor, .edui-default {
  max-width: 100% !important;
  box-sizing: border-box !important;
}
.edui-editor, .edui-editor-iframeholder {
  width: 100% !important;
}
table {
  display: block !important;
  max-width: 100% !important;
  overflow-x: auto !important;
  -webkit-overflow-scrolling: touch !important;
}
pre, code {
  white-space: pre-wrap !important;
  word-break: break-word !important;
  max-width: 100% !important;
}
/* 优化提交/保存/操作按钮在手机上的触控面积 */
.jb_btn, .jb_btn_92, .jb_btn_104, .btnBlue, .btn_submit, .submitBtn {
  min-height: 38px !important;
  line-height: 38px !important;
  padding: 0 16px !important;
  border-radius: 8px !important;
  font-size: 14px !important;
}
''';

  @override
  void initState() {
    super.initState();
    _webCtrl = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..enableZoom(true)
      ..setBackgroundColor(AppPalette.paperCanvas)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (p) {
            if (mounted) setState(() => _progress = p / 100.0);
          },
          onPageFinished: (_) {
            _syncCanGoBack();
            _applyLayoutMode();
            // 兼容异步 AJAX 渲染的题目与批阅区域，延迟补跑一次重排
            _delayedReflowTimer?.cancel();
            _delayedReflowTimer = Timer(const Duration(milliseconds: 450), () {
              if (mounted) _applyLayoutMode();
            });
          },
        ),
      )
      ..loadRequest(Uri.parse(widget.url));
  }

  @override
  void dispose() {
    _delayedReflowTimer?.cancel();
    super.dispose();
  }

  Future<void> _syncCanGoBack() async {
    try {
      final canBack = await _webCtrl.canGoBack();
      if (mounted && canBack != _canGoBack) {
        setState(() => _canGoBack = canBack);
      }
    } catch (_) {}
  }

  Future<void> _applyLayoutMode() async {
    try {
      if (_mobileFitMode) {
        await _injectMobileReflow();
      } else {
        await _restoreDesktopAutoFit();
      }
    } catch (_) {}
  }

  Future<void> _injectMobileReflow() async {
    final escapedCss = _mobileReflowCss
        .replaceAll(r'\', r'\\')
        .replaceAll('`', r'\`')
        .replaceAll(r'$', r'\$');

    final js = '''
(function() {
  try {
    var head = document.head || document.documentElement;
    var vp = document.querySelector('meta[name="viewport"]');
    if (!vp) {
      vp = document.createElement('meta');
      vp.name = 'viewport';
      head.appendChild(vp);
    }
    vp.content = 'width=device-width, initial-scale=1.0, maximum-scale=3.0, user-scalable=yes';

    var styleId = 'campus-ddl-mobile-fit';
    var styleEl = document.getElementById(styleId);
    if (!styleEl) {
      styleEl = document.createElement('style');
      styleEl.id = styleId;
      head.appendChild(styleEl);
    }
    styleEl.textContent = `$escapedCss`;

    // 针对内联写死超宽像素（width > 屏幕宽）的桌面容器做温和收敛，跳过弹窗遮罩层
    var vw = Math.max(window.innerWidth || 360, 320);
    var nodes = document.querySelectorAll('div, section, article, main, form');
    for (var i = 0; i < nodes.length; i++) {
      var el = nodes[i];
      var cls = (el.className || '').toString().toLowerCase();
      if (cls.indexOf('pop') >= 0 || cls.indexOf('mask') >= 0 || cls.indexOf('modal') >= 0 || cls.indexOf('dialog') >= 0 || cls.indexOf('layer') >= 0) {
        continue;
      }
      var inlineW = el.style && el.style.width ? parseInt(el.style.width, 10) : 0;
      var inlineMinW = el.style && el.style.minWidth ? parseInt(el.style.minWidth, 10) : 0;
      if (inlineW > vw) {
        el.dataset.cddOrigWidth = el.style.width;
        el.style.width = '100%';
        el.style.maxWidth = '100%';
      }
      if (inlineMinW > vw) {
        el.dataset.cddOrigMinWidth = el.style.minWidth;
        el.style.minWidth = '0';
      }
    }
  } catch (e) {}
})();
''';
    await _webCtrl.runJavaScript(js);
  }

  Future<void> _restoreDesktopAutoFit() async {
    const js = r'''
(function() {
  try {
    var styleEl = document.getElementById('campus-ddl-mobile-fit');
    if (styleEl && styleEl.parentNode) {
      styleEl.parentNode.removeChild(styleEl);
    }
    var restored = document.querySelectorAll('[data-cdd-orig-width], [data-cdd-orig-min-width]');
    for (var i = 0; i < restored.length; i++) {
      var el = restored[i];
      if (el.dataset.cddOrigWidth) {
        el.style.width = el.dataset.cddOrigWidth;
        delete el.dataset.cddOrigWidth;
      }
      if (el.dataset.cddOrigMinWidth) {
        el.style.minWidth = el.dataset.cddOrigMinWidth;
        delete el.dataset.cddOrigMinWidth;
      }
    }
    // 切回原版时自动按整页宽度缩放，避免显示超大的局部裁切画面
    var sw = Math.max(document.documentElement.scrollWidth || 0, document.body ? document.body.scrollWidth : 0, 1000);
    var screenW = Math.max(window.screen ? window.screen.width : 360, 360);
    var scale = Math.min(1.0, Math.max(0.28, (screenW / sw)));
    var head = document.head || document.documentElement;
    var vp = document.querySelector('meta[name="viewport"]');
    if (!vp) {
      vp = document.createElement('meta');
      vp.name = 'viewport';
      head.appendChild(vp);
    }
    vp.content = 'width=' + sw + ', initial-scale=' + scale.toFixed(3) + ', minimum-scale=0.2, maximum-scale=3.0, user-scalable=yes';
  } catch (e) {}
})();
''';
    await _webCtrl.runJavaScript(js);
  }

  Future<void> _toggleLayoutMode() async {
    setState(() => _mobileFitMode = !_mobileFitMode);
    await _applyLayoutMode();
    if (!mounted) return;
    showAppToast(
      context,
      _mobileFitMode ? '已切换为手机自适应排版' : '已切换为原版视图（已自动缩放适配屏宽）',
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_canGoBack,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _webCtrl.canGoBack()) {
          await _webCtrl.goBack();
          await _syncCanGoBack();
        } else if (context.mounted) {
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            widget.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          actions: [
            TextButton.icon(
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                visualDensity: VisualDensity.compact,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: _toggleLayoutMode,
              icon: Icon(
                _mobileFitMode
                    ? Icons.smartphone_rounded
                    : Icons.desktop_windows_outlined,
                size: 16,
              ),
              label: Text(
                _mobileFitMode ? '手机排版' : '原版',
                style: const TextStyle(fontSize: 12),
              ),
            ),
            IconButton(
              tooltip: '刷新页面',
              icon: const Icon(Icons.refresh_rounded, size: 20),
              onPressed: () => _webCtrl.reload(),
            ),
            IconButton(
              tooltip: '在外部浏览器/官方 App 打开',
              icon: const Icon(Icons.open_in_browser, size: 20),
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
            Expanded(child: WebViewWidget(controller: _webCtrl)),
          ],
        ),
      ),
    );
  }
}
