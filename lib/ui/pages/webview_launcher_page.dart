import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../../core/theme.dart';
import '../widgets/app_toast.dart';

/// 官方页面安全承接页：所有写操作（交作业、签到、下载资料、查看批阅详情）都在官方原页面由本人手动完成。
/// - 开启 Android 原生 `setUseWideViewPort(true)`，彻底解决 `webview_flutter` 默认忽略 viewport 导致的页面裁切与异常放大；
/// - 默认「整页适配」模式按页面真实宽度完整缩放进手机屏宽，100% 显示全且支持双指平滑放大；
/// - 同时提供「手机排版」单栏阅读模式（基于 computedStyle 重排，绝不 overflow-x: hidden 裁切内容），右上角一键切换。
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

  /// false = 原生整页完整适配（默认，保证 100% 内容完整可见不裁切，无需自己缩小）；
  /// true  = 单栏手机重排阅读模式（字号更大，适合纯文字题目与批语阅读）。
  bool _mobileReflowMode = false;
  bool _canGoBack = false;
  Timer? _delayedReflowTimer;

  static const String _mobileReflowCss = r'''
html, body {
  width: 100% !important;
  max-width: 100% !important;
  min-width: 0 !important;
  box-sizing: border-box !important;
  margin: 0 !important;
  padding: 0 !important;
  -webkit-text-size-adjust: 100% !important;
}
body {
  padding: 10px 12px 48px 12px !important;
  font-size: 15px !important;
  line-height: 1.6 !important;
  word-break: break-word !important;
  background: #f7f8fa !important;
}
.subNav, .topNav, .header_box, .nav_top, .breadCrumb {
  display: none !important;
}
.fanyaPage, .fanya_left, .fanya_right, .fanyaMarking, .fanyaMarking_left,
.fanyaMarking_right, .marking_content, .detailsHead, .mark_table, .mark_item,
.mark_title, .mark_name, .mark_answer, .mark_score, .mark_fill, .mark_key,
.padBom50, .padBom20, .padTop20, .ceyan_name, .TiMu, .Zy_TItle, .questionLi,
.stem_answer, .answerCard, .topicNumber, .topicNumber_list, .mark_right,
.whiteDiv, .borderBom, .left, .right, .main, .main_content, .content,
.container, .wrap, .wrapper, .py_detail, .stu_work, .work_box, .exam_box {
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
            _delayedReflowTimer?.cancel();
            _delayedReflowTimer = Timer(const Duration(milliseconds: 500), () {
              if (mounted) _applyLayoutMode();
            });
          },
        ),
      );

    // 关键修复：Android WebView 默认关闭 useWideViewPort，开启后才能真正按整页宽完整缩放，绝不裁切右侧内容
    final platform = _webCtrl.platform;
    if (platform is AndroidWebViewController) {
      unawaited(platform.setUseWideViewPort(true));
    }

    _webCtrl.loadRequest(Uri.parse(widget.url));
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
      if (_mobileReflowMode) {
        await _injectMobileReflow();
      } else {
        await _applyFullPageOverviewFit();
      }
    } catch (_) {}
  }

  /// 默认模式：原生整页宽适配（不破坏原页面任何按钮/表格/编辑器，自动把整页完整缩放到屏宽）
  Future<void> _applyFullPageOverviewFit() async {
    const js = r'''
(function() {
  try {
    if (window.__cddObserver) {
      window.__cddObserver.disconnect();
      window.__cddObserver = null;
    }
    var styleEl = document.getElementById('campus-ddl-mobile-fit');
    if (styleEl && styleEl.parentNode) {
      styleEl.parentNode.removeChild(styleEl);
    }
    var touched = document.querySelectorAll('[data-cdd-reflow="1"]');
    for (var i = 0; i < touched.length; i++) {
      var el = touched[i];
      el.style.removeProperty('width');
      el.style.removeProperty('max-width');
      el.style.removeProperty('min-width');
      el.style.removeProperty('float');
      el.style.removeProperty('position');
      el.style.removeProperty('left');
      el.style.removeProperty('right');
      el.style.removeProperty('margin-left');
      el.style.removeProperty('margin-right');
      delete el.dataset.cddReflow;
    }
    // 测量真实桌面内容宽度（含超星固定宽容器），交给 Android useWideViewPort + loadWithOverviewMode 完整缩放到屏宽
    var maxW = Math.max(
      document.documentElement.scrollWidth || 0,
      document.body ? document.body.scrollWidth : 0
    );
    var head = document.head || document.documentElement;
    var vp = document.querySelector('meta[name="viewport"]');
    if (!vp) {
      vp = document.createElement('meta');
      vp.name = 'viewport';
      head.appendChild(vp);
    }
    if (maxW > 520) {
      var screenW = Math.max(window.screen ? window.screen.width : 360, 360);
      var targetW = Math.min(Math.max(maxW + 16, 980), 1400);
      var initScale = Math.min(1.0, Math.max(0.25, screenW / targetW));
      vp.content = 'width=' + targetW + ', initial-scale=' + initScale.toFixed(3) + ', minimum-scale=0.2, maximum-scale=4.0, user-scalable=yes';
    } else {
      vp.content = 'width=device-width, initial-scale=1.0, maximum-scale=4.0, user-scalable=yes';
    }
  } catch (e) {}
})();
''';
    await _webCtrl.runJavaScript(js);
  }

  /// 可选模式：基于 computedStyle 的手机单栏重排（绝不设置 overflow-x: hidden 裁切任何内容）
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

    function reflowPass() {
      var vw = Math.max(window.innerWidth || 360, 320);
      var nodes = document.querySelectorAll('div, section, article, main, aside, header, form, ul');
      for (var i = 0; i < nodes.length; i++) {
        var el = nodes[i];
        var cls = (el.className || '').toString().toLowerCase();
        if (cls.indexOf('pop') >= 0 || cls.indexOf('mask') >= 0 || cls.indexOf('modal') >= 0 || cls.indexOf('dialog') >= 0 || cls.indexOf('layer') >= 0) {
          continue;
        }
        var cs = window.getComputedStyle(el);
        if (!cs) continue;
        var rect = el.getBoundingClientRect();
        var compMinW = parseFloat(cs.minWidth) || 0;
        var compLeft = parseFloat(cs.left) || 0;
        var compML = parseFloat(cs.marginLeft) || 0;
        var compMR = parseFloat(cs.marginRight) || 0;

        if (rect.width > vw + 4 || compMinW > vw) {
          el.dataset.cddReflow = '1';
          el.style.setProperty('width', '100%', 'important');
          el.style.setProperty('max-width', '100%', 'important');
          el.style.setProperty('min-width', '0', 'important');
        }
        if (cs.float && cs.float !== 'none') {
          el.dataset.cddReflow = '1';
          el.style.setProperty('float', 'none', 'important');
        }
        if ((cs.position === 'fixed' || cs.position === 'absolute') && (compLeft > vw * 0.35 || rect.right > vw + 8)) {
          el.dataset.cddReflow = '1';
          el.style.setProperty('position', 'static', 'important');
          el.style.setProperty('left', 'auto', 'important');
          el.style.setProperty('right', 'auto', 'important');
          el.style.setProperty('width', '100%', 'important');
        }
        if (compML > 32) {
          el.dataset.cddReflow = '1';
          el.style.setProperty('margin-left', '0', 'important');
        }
        if (compMR > 32) {
          el.dataset.cddReflow = '1';
          el.style.setProperty('margin-right', '0', 'important');
        }
      }
    }

    reflowPass();
    if (!window.__cddObserver && document.body) {
      var timer = null;
      window.__cddObserver = new MutationObserver(function() {
        if (timer) clearTimeout(timer);
        timer = setTimeout(reflowPass, 220);
      });
      window.__cddObserver.observe(document.body, { childList: true, subtree: true });
    }
  } catch (e) {}
})();
''';
    await _webCtrl.runJavaScript(js);
  }

  Future<void> _toggleLayoutMode() async {
    setState(() => _mobileReflowMode = !_mobileReflowMode);
    await _applyLayoutMode();
    if (!mounted) return;
    showAppToast(
      context,
      _mobileReflowMode
          ? '已切换为单栏放大阅读模式（可自由双指缩放）'
          : '已切换为整页完整适配模式（全屏无裁切）',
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
                _mobileReflowMode
                    ? Icons.smartphone_rounded
                    : Icons.fit_screen_outlined,
                size: 16,
              ),
              label: Text(
                _mobileReflowMode ? '单栏模式' : '整页适配',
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
