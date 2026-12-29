import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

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
  late final WebViewController _webCtrl;
  double _progress = 0;
  String _currentUrl = ZhihuishuShortcut.webHomeUrl;
  bool _extracting = false;
  bool _canGoBack = false;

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
            final back = await _webCtrl.canGoBack();
            if (mounted) {
              setState(() {
                _currentUrl = url;
                _canGoBack = back;
              });
            }
          },
        ),
      )
      ..loadRequest(Uri.parse(ZhihuishuShortcut.webHomeUrl));
  }

  Future<void> _goBack() async {
    if (await _webCtrl.canGoBack()) {
      await _webCtrl.goBack();
      final back = await _webCtrl.canGoBack();
      if (mounted) setState(() => _canGoBack = back);
    }
  }

  void _openQuickUrl(String url) {
    setState(() => _currentUrl = url);
    _webCtrl.loadRequest(Uri.parse(url));
  }

  Future<void> _extractVisiblePage() async {
    if (_extracting) return;
    setState(() => _extracting = true);
    try {
      final raw = await _webCtrl.runJavaScriptReturningResult(
        'document.body ? document.body.innerText : ""',
      );
      var text = raw.toString();
      // Android WebView runJavaScriptReturningResult 会对字符串结果做 JSON 引号转义
      if (text.startsWith('"') && text.endsWith('"')) {
        try {
          final decoded = jsonDecode(text);
          if (decoded is String) text = decoded;
        } catch (_) {}
      }

      final snapshot = ZhihuishuParser.parseVisibleText(
        visibleText: text,
        pageUrl: _currentUrl,
      );

      if (!mounted) return;
      if (snapshot.courses.isEmpty &&
          snapshot.drafts.isEmpty &&
          snapshot.grades.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              '当前页面未识别到课程进度、截止时间或成绩，请先登录并进入「我的课程」「翻转课」或「作业/考试」列表页再试。',
            ),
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
            final hasImportable =
                snapshot.courses.isNotEmpty || snapshot.drafts.isNotEmpty;
            if (!hasImportable) {
              Navigator.pop(context);
              return;
            }
            final res = await widget.controller.importZhihuishuSnapshot(snapshot);
            if (!mounted) return;
            Navigator.pop(context);
            final gradeHint = snapshot.grades.isNotEmpty
                ? '（同时预览 ${snapshot.grades.length} 条本页成绩/提交状态）'
                : '';
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  '已从当前页导入 ${res.coursesImported} 门知到课程、${res.tasksImported} 条作业/考试 DDL$gradeHint',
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

  Widget _buildQuickChip({
    required String label,
    required String url,
    required bool selected,
  }) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => _openQuickUrl(url),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isHike = _currentUrl.contains('hike.zhihuishu.com');
    final isStudyH5 = _currentUrl.contains('studyh5.zhihuishu.com') ||
        _currentUrl.contains('onlineh5.zhihuishu.com');
    final isLogin = _currentUrl.contains('passport.zhihuishu.com');
    final isWebHome = !isHike && !isStudyH5 && !isLogin;

    return Scaffold(
      appBar: AppBar(
        title: const Text('知到 / 智慧树', overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: '页面返回',
            visualDensity: VisualDensity.compact,
            onPressed: _canGoBack ? _goBack : null,
            icon: const Icon(Icons.arrow_back_ios_new, size: 18),
          ),
          IconButton(
            tooltip: '刷新页面',
            visualDensity: VisualDensity.compact,
            onPressed: () => _webCtrl.reload(),
            icon: const Icon(Icons.refresh, size: 20),
          ),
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
                  _buildQuickChip(
                    label: '我的课程',
                    url: ZhihuishuShortcut.webHomeUrl,
                    selected: isWebHome,
                  ),
                  const SizedBox(width: 8),
                  _buildQuickChip(
                    label: '翻转课',
                    url: ZhihuishuShortcut.hikeHomeUrl,
                    selected: isHike,
                  ),
                  const SizedBox(width: 8),
                  _buildQuickChip(
                    label: '手机端',
                    url: ZhihuishuShortcut.studyH5Url,
                    selected: isStudyH5,
                  ),
                  const SizedBox(width: 8),
                  _buildQuickChip(
                    label: '登录',
                    url: ZhihuishuShortcut.loginUrl,
                    selected: isLogin,
                  ),
                ],
              ),
            ),
          ),
          Expanded(child: WebViewWidget(controller: _webCtrl)),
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
    final hasImportable =
        snapshot.courses.isNotEmpty || snapshot.drafts.isNotEmpty;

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
              '以下内容全部来自当前屏幕可见文字（零后台抓包、零 AES 逆向），确认后合并到你的本地看板：',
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
                        leading: const Icon(
                          Icons.menu_book_outlined,
                          color: AppPalette.cobaltBrand,
                        ),
                        title: Text(c.name),
                        trailing: Text(
                          c.totalTasks == 100
                              ? '${c.completedTasks}%'
                              : '${c.completedTasks}/${c.totalTasks}',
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
                  if (snapshot.grades.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(
                      '本页可见成绩与提交状态（${snapshot.grades.length} 条）',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppPalette.inkSecondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    ...snapshot.grades.map(
                      (g) => ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          g.hasNumericScore
                              ? Icons.grade_outlined
                              : Icons.task_alt_outlined,
                          color: g.hasNumericScore
                              ? AppPalette.calmTeal
                              : AppPalette.inkSecondary,
                        ),
                        title: Text(g.title),
                        subtitle: Text(g.courseName),
                        trailing: Text(
                          g.displayGrade,
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: g.hasNumericScore
                                ? AppPalette.calmTeal
                                : AppPalette.inkSecondary,
                          ),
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
                child: Text(hasImportable ? '确认导入到本地看板' : '关闭预览'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
