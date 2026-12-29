import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../../adapters/zhihuishu/zhihuishu_parser.dart';
import '../../adapters/zhihuishu/zhihuishu_shortcut.dart';
import '../../core/theme.dart';
import '../../data/app_controller.dart';

/// 知到 / 智慧树官方网页持久化门户 + 用户主动触发「提取本页可视课程与 DDL」。
/// 严禁触碰 AES 私有加密接口，仅在用户手动点击时读取屏幕已渲染的可见文本并弹窗预览确认。
class ZhihuishuPortalPage extends StatefulWidget {
  const ZhihuishuPortalPage({super.key, required this.controller});

  final AppController controller;

  @override
  State<ZhihuishuPortalPage> createState() => _ZhihuishuPortalPageState();
}

class _ZhihuishuPortalPageState extends State<ZhihuishuPortalPage> {
  InAppWebViewController? _webCtrl;
  double _progress = 0;
  String _currentUrl = ZhihuishuShortcut.webHomeUrl;
  bool _extracting = false;

  Future<void> _extractVisiblePage() async {
    final ctrl = _webCtrl;
    if (ctrl == null || _extracting) return;

    setState(() => _extracting = true);
    try {
      final raw = await ctrl.evaluateJavascript(
        source: 'document.body ? document.body.innerText : ""',
      );
      final text = raw?.toString() ?? '';
      final snapshot = ZhihuishuParser.parseVisibleText(
        visibleText: text,
        pageUrl: _currentUrl,
      );

      if (!mounted) return;
      if (snapshot.courses.isEmpty && snapshot.drafts.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('当前页面未识别到课程进度或截止时间，请先登录并进入「我的课程」或「作业/考试」列表页再试。'),
          ),
        );
        return;
      }

      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (_) => _ZhihuishuImportSheet(
          snapshot: snapshot,
          onConfirm: () async {
            final res = await widget.controller.importZhihuishuSnapshot(snapshot);
            if (!mounted) return;
            Navigator.pop(context);
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  '已从当前页导入 ${res.coursesImported} 门知到课程、${res.tasksImported} 条作业/考试 DDL',
                ),
              ),
            );
          },
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('提取失败：$e')),
      );
    } finally {
      if (mounted) setState(() => _extracting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('知到 / 智慧树'),
        actions: [
          TextButton.icon(
            onPressed: _extracting ? null : _extractVisiblePage,
            icon: _extracting
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.playlist_add_check, size: 19),
            label: const Text('提取本页'),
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
            color: AppPalette.paperCanvas,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  ActionChip(
                    label: const Text('我的课程'),
                    onPressed: () => _webCtrl?.loadUrl(
                      urlRequest: URLRequest(
                        url: WebUri(ZhihuishuShortcut.webHomeUrl),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ActionChip(
                    label: const Text('手机端首页'),
                    onPressed: () => _webCtrl?.loadUrl(
                      urlRequest: URLRequest(
                        url: WebUri(ZhihuishuShortcut.mobileHomeUrl),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ActionChip(
                    label: const Text('账号登录'),
                    onPressed: () => _webCtrl?.loadUrl(
                      urlRequest: URLRequest(
                        url: WebUri(ZhihuishuShortcut.loginUrl),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: InAppWebView(
              initialUrlRequest: URLRequest(
                url: WebUri(ZhihuishuShortcut.webHomeUrl),
              ),
              initialSettings: InAppWebViewSettings(
                javaScriptEnabled: true,
                domStorageEnabled: true,
                thirdPartyCookiesEnabled: true,
              ),
              onWebViewCreated: (ctrl) => _webCtrl = ctrl,
              onProgressChanged: (_, p) => setState(() => _progress = p / 100.0),
              onLoadStop: (_, uri) {
                if (uri != null) {
                  _currentUrl = uri.toString();
                }
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _ZhihuishuImportSheet extends StatelessWidget {
  const _ZhihuishuImportSheet({
    required this.snapshot,
    required this.onConfirm,
  });

  final ZhihuishuPageSnapshot snapshot;
  final Future<void> Function() onConfirm;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '本页可视内容提取预览',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            const Text(
              '以下内容全部来自当前屏幕可见文字（零后台抓包），确认后合并到你的本地看板：',
              style: TextStyle(fontSize: 12.5, color: AppPalette.inkSecondary),
            ),
            const SizedBox(height: 12),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  if (snapshot.courses.isNotEmpty) ...[
                    Text(
                      '课程与进度（${snapshot.courses.length} 门）',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppPalette.inkSecondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    ...snapshot.courses.map(
                      (c) => ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.menu_book_outlined,
                            color: AppPalette.cobaltBrand),
                        title: Text(c.name),
                        trailing: Text(
                          '${c.completedTasks}/${c.totalTasks}',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                  ],
                  if (snapshot.drafts.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(
                      '作业与考试 DDL（${snapshot.drafts.length} 条）',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppPalette.inkSecondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    ...snapshot.drafts.map(
                      (d) => ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          d.kind.code == 'exam'
                              ? Icons.event_note
                              : Icons.assignment_outlined,
                          color: AppPalette.examViolet,
                        ),
                        title: Text(d.title),
                        subtitle: d.deadline == null
                            ? null
                            : Text(
                                '${d.deadline!.year}-${d.deadline!.month.toString().padLeft(2, '0')}-${d.deadline!.day.toString().padLeft(2, '0')} '
                                '${d.deadline!.hour.toString().padLeft(2, '0')}:${d.deadline!.minute.toString().padLeft(2, '0')}',
                              ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: onConfirm,
                child: const Text('确认导入到本地看板'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
