import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../adapters/yuketang/yuketang_adapter.dart';
import '../../adapters/zhihuishu/zhihuishu_shortcut.dart';
import '../../core/brand.dart';
import '../../core/theme.dart';
import '../../data/app_controller.dart';
import '../../services/app_update_service.dart';
import '../../services/local_attachment_service.dart';
import '../widgets/app_toast.dart';
import 'ai_settings_page.dart';
import 'appearance_settings_page.dart';
import 'chaoxing_login_page.dart';
import 'exam_week_page.dart';
import 'feature_guide_page.dart';
import 'qr_scanner_page.dart';
import 'reminder_settings_page.dart';
import 'yuketang_login_page.dart';
import 'zhihuishu_portal_page.dart';

class ToolsPage extends StatelessWidget {
  const ToolsPage({super.key, required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final yktHostLabel =
            YuketangHost.fromDomain(controller.yuketangHost).label;

        return Scaffold(
          appBar: AppBar(title: const Text('工具与连接')),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              if (controller.statusBanner != null) ...[
                Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  decoration: BoxDecoration(
                    color: AppPalette.cobaltSoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    controller.statusBanner!,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppPalette.cobaltBrand,
                    ),
                  ),
                ),
              ],
              if (controller.lastError != null) ...[
                Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  decoration: BoxDecoration(
                    color: AppPalette.urgencyRedSoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    controller.lastError!,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppPalette.urgencyRed,
                    ),
                  ),
                ),
              ],
              // 1. 常用工具卡片
              Card(
                child: Column(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.event_note_outlined,
                          color: AppPalette.examViolet),
                      title: const Text('考试周视图',
                          style: TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text(
                        '倒计时、考场座位、冲突检测、每科复习进度与资料（当前 ${controller.visibleExamTasks.where((e) => !e.status.isDone).length} 场待考）',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) =>
                                ExamWeekPage(controller: controller),
                          ),
                        );
                      },
                    ),
                    const Divider(),
                    ListTile(
                      leading: const Icon(Icons.qr_code_scanner,
                          color: AppPalette.cobaltBrand),
                      title: const Text('课堂扫码直达',
                          style: TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: const Text(
                        '识别学习通 / 雨课堂 / 智慧树二维码并跳转官方 App 或官方页面手动签到',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) => const QrScannerPage(),
                          ),
                        );
                      },
                    ),
                    const Divider(),
                    ListTile(
                      leading: const Icon(Icons.notifications_active_outlined,
                          color: AppPalette.urgencyAmber),
                      title: const Text('本地定时提醒与自检',
                          style: TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text(controller.reminderSummary),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) =>
                                ReminderSettingsPage(controller: controller),
                          ),
                        );
                      },
                    ),
                    const Divider(),
                    ListTile(
                      leading: const Icon(Icons.calendar_month_outlined,
                          color: AppPalette.calmTeal),
                      title: const Text('导出 .ics 日历文件',
                          style: TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: const Text(
                        '将当前可见的未完成作业与考试导出到手机系统日历（含提前 24h/2h 提醒）',
                      ),
                      trailing: const Icon(Icons.share_outlined),
                      onTap: () async {
                        final count = await controller.exportAndShareIcs();
                        if (!context.mounted) return;
                        if (count == 0) {
                          showAppToast(context, '当前没有带截止时间的未完成待办可导出');
                        }
                      },
                    ),
                    const Divider(),
                    ListTile(
                      leading: const Icon(Icons.auto_awesome_outlined,
                          color: AppPalette.examViolet),
                      title: const Text('AI 整理与识图引擎',
                          style: TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text(controller.aiEngineSummary),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) =>
                                AiSettingsPage(controller: controller),
                          ),
                        );
                      },
                    ),
                    const Divider(),
                    ListTile(
                      leading: const Icon(Icons.palette_outlined,
                          color: AppPalette.calmTeal),
                      title: const Text('外观与背景设置',
                          style: TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text(controller.appearanceSummary),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) =>
                                AppearanceSettingsPage(controller: controller),
                          ),
                        );
                      },
                    ),
                    const Divider(),
                    ListTile(
                      leading: const Icon(Icons.backup_outlined,
                          color: AppPalette.cobaltBrand),
                      title: const Text('本地数据备份与恢复',
                          style: TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: const Text(
                        '导出/恢复手填待办、课程设置与成绩 JSON（不含 Cookie、Key 等隐私）',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => _showBackupSheet(context),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // 2. 平台连接区（学习通 + 雨课堂 + 知到/智慧树）
              const Padding(
                padding: EdgeInsets.only(left: 2, bottom: 8),
                child: Text(
                  '学习平台',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppPalette.inkSecondary,
                  ),
                ),
              ),
              Card(
                child: Column(
                  children: [
                    // 超星学习通
                    ListTile(
                      leading: Icon(
                        controller.hasChaoxingSession
                            ? Icons.check_circle
                            : Icons.school_outlined,
                        color: controller.hasChaoxingSession
                            ? AppPalette.calmTeal
                            : AppPalette.cobaltBrand,
                      ),
                      title: const Text('超星学习通',
                          style: TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text(
                        controller.hasChaoxingSession
                            ? '已连接'
                            : '登录以同步课程、作业 DDL 与成绩',
                      ),
                      trailing: FilledButton.tonal(
                        onPressed: () async {
                          final cookie = await Navigator.push<String>(
                            context,
                            MaterialPageRoute<String>(
                              builder: (_) => const ChaoxingLoginPage(),
                            ),
                          );
                          if (cookie != null && cookie.isNotEmpty) {
                            await controller.saveChaoxingCookieAndSync(cookie);
                          }
                        },
                        child: Text(
                            controller.hasChaoxingSession ? '重新登录' : '去登录'),
                      ),
                    ),
                    if (controller.hasChaoxingSession)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                        child: Row(
                          children: [
                            OutlinedButton(
                              onPressed: controller.isSyncing
                                  ? null
                                  : () => controller.syncChaoxing(),
                              child: const Text('快速同步'),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton(
                              onPressed: controller.isSyncing
                                  ? null
                                  : () => controller.syncChaoxing(
                                        forceFull: true,
                                      ),
                              child: const Text('全量刷新'),
                            ),
                            const SizedBox(width: 8),
                            TextButton(
                              onPressed: controller.disconnectChaoxing,
                              child: const Text(
                                '退出登录',
                                style: TextStyle(color: AppPalette.urgencyRed),
                              ),
                            ),
                          ],
                        ),
                      ),
                    const Divider(),

                    // 雨课堂 / 长江雨课堂
                    ListTile(
                      leading: Icon(
                        controller.hasYuketangSession
                            ? Icons.check_circle
                            : Icons.cast_for_education_outlined,
                        color: controller.hasYuketangSession
                            ? AppPalette.calmTeal
                            : AppPalette.cobaltBrand,
                      ),
                      title: const Text('雨课堂 / 长江雨课堂',
                          style: TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text(
                        controller.hasYuketangSession
                            ? '已连接 · $yktHostLabel'
                            : '支持长江雨课堂、标准版与荷塘雨课堂',
                      ),
                      trailing: FilledButton.tonal(
                        onPressed: () async {
                          final res = await Navigator.push<YuketangLoginResult>(
                            context,
                            MaterialPageRoute<YuketangLoginResult>(
                              builder: (_) => YuketangLoginPage(
                                initialHost: controller.yuketangHost,
                              ),
                            ),
                          );
                          if (res != null && res.cookie.isNotEmpty) {
                            await controller.saveYuketangSessionAndSync(
                              cookie: res.cookie,
                              host: res.host,
                            );
                          }
                        },
                        child: Text(
                            controller.hasYuketangSession ? '重新登录' : '去登录'),
                      ),
                    ),
                    if (controller.hasYuketangSession)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                        child: Row(
                          children: [
                            OutlinedButton(
                              onPressed: controller.isSyncing
                                  ? null
                                  : () => controller.syncYuketang(),
                              child: const Text('立即同步'),
                            ),
                            const SizedBox(width: 10),
                            TextButton(
                              onPressed: controller.disconnectYuketang,
                              child: const Text(
                                '退出登录',
                                style: TextStyle(color: AppPalette.urgencyRed),
                              ),
                            ),
                          ],
                        ),
                      ),
                    const Divider(),

                    // 知到 / 智慧树
                    ListTile(
                      leading: const Icon(Icons.public,
                          color: AppPalette.examViolet),
                      title: const Text(ZhihuishuShortcut.displayName,
                          style: TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: const Text(ZhihuishuShortcut.complianceNote),
                      trailing: FilledButton.tonal(
                        onPressed: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  ZhihuishuPortalPage(controller: controller),
                            ),
                          );
                        },
                        child: const Text('打开'),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // 3. 指南、日志、更新与隐私说明
              Card(
                child: Column(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.menu_book_outlined,
                          color: AppPalette.cobaltBrand),
                      title: const Text('30 秒功能指南',
                          style: TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: const Text(
                        '微信/QQ 划词与 PDF/Word 导入、考试周与小组件玩法',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) => const FeatureGuidePage(),
                          ),
                        );
                      },
                    ),
                    const Divider(),
                    ListTile(
                      leading: const Icon(Icons.history_outlined,
                          color: AppPalette.inkSecondary),
                      title: const Text('同步日志',
                          style: TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text(
                        controller.auditLogs.isEmpty
                            ? '暂无同步记录'
                            : '最近 ${controller.auditLogs.length} 条记录',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => _showSyncLogsSheet(context),
                    ),
                    const Divider(),
                    const _CheckUpdateTile(),
                    const Divider(),
                    ListTile(
                      leading: const Icon(Icons.privacy_tip_outlined,
                          color: AppPalette.inkSecondary),
                      title: const Text('关于与隐私说明',
                          style: TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text('${AppBrand.displayName} v${AppBrand.version}'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => _showPrivacyDialog(context),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              Center(
                child: InkWell(
                  key: const Key('tools_github_star_link'),
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => _openGitHubRepo(context),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.star_border_rounded,
                          size: 14,
                          color: AppPalette.inkMuted,
                        ),
                        SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            '开源免费 · 喜欢的话欢迎去 GitHub 点颗 Star',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: AppPalette.inkMuted,
                            ),
                          ),
                        ),
                        SizedBox(width: 4),
                        Icon(
                          Icons.open_in_new_rounded,
                          size: 12,
                          color: AppPalette.inkMuted,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _openGitHubRepo(BuildContext context) async {
    final uri = Uri.parse(AppBrand.repoUrl);
    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched && context.mounted) {
        showAppToast(context, '无法调起浏览器，请手动访问 GitHub 仓库');
      }
    } catch (_) {
      if (context.mounted) {
        showAppToast(context, '无法调起浏览器，请手动访问 GitHub 仓库');
      }
    }
  }

  void _showSyncLogsSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '同步日志',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 10),
              if (controller.auditLogs.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Center(
                    child: Text(
                      '暂无同步记录',
                      style: TextStyle(color: AppPalette.inkMuted),
                    ),
                  ),
                )
              else
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: controller.auditLogs.take(25).length,
                    separatorBuilder: (_, __) => const Divider(),
                    itemBuilder: (context, index) {
                      final log = controller.auditLogs[index];
                      final t = log.timestamp;
                      final ts =
                          '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';
                      return ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          log.trippedCircuitBreaker
                              ? Icons.warning_amber_rounded
                              : Icons.check_circle_outline,
                          size: 18,
                          color: log.trippedCircuitBreaker
                              ? AppPalette.urgencyRed
                              : AppPalette.calmTeal,
                        ),
                        title: Text(
                          '[${log.platform}] ${log.summary}',
                          style: const TextStyle(fontSize: 13),
                        ),
                        subtitle: Text(
                          '$ts · HTTP ${log.statusCode} · ${log.endpoint}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11.5),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _showPrivacyDialog(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('关于与隐私说明'),
        content: const Text(
          '1. 数据仅存本机：本应用无任何云端服务器，所有课程、待办、成绩和登录态均保存在你的手机本地，登录凭证经系统加密存储。\n\n'
          '2. 不保存账号密码：各平台均通过官方网页完成登录，本应用不记录账号密码，也不自动读取系统剪贴板。\n\n'
          '3. 仅只读同步：所有同步均为低频只读查询，遇限流自动暂停；交作业、课堂签到等操作均跳转对应官方应用或官方网页由你本人完成。\n\n'
          '4. 识图与 AI 整理：选图默认仅在本机离线 OCR 与规则解析，绝不自动上传图片；只有你手动点击「云端识别」并在每次弹窗确认目标域名与内容后，才会直连对应官方接口，不经过作者服务器。',
          style: TextStyle(fontSize: 13.5, height: 1.5),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }

  void _showBackupSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetCtx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                '本地数据备份与恢复',
                style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              const Text(
                '用于换机或迁移前保留全部手填待办、课程追踪开关、置顶/隐藏状态和成绩缓存。备份文件为纯 JSON，严格排除 Cookie、API Key 与临时授权链接。',
                style: TextStyle(
                  fontSize: 12.5,
                  color: AppPalette.inkSecondary,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: () async {
                  Navigator.pop(sheetCtx);
                  try {
                    final count = await controller.exportAndShareBackup();
                    if (!context.mounted) return;
                    showAppToast(context, '已生成备份文件（含 $count 条待办）');
                  } catch (e) {
                    if (!context.mounted) return;
                    showAppToast(context, '导出备份失败：$e');
                  }
                },
                icon: const Icon(Icons.upload_file_outlined, size: 18),
                label: const Text('导出 JSON 备份文件'),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () async {
                  Navigator.pop(sheetCtx);
                  try {
                    final picked =
                        await LocalAttachmentService.pickAttachment();
                    if (picked == null) return;
                    final raw = await File(picked.path).readAsString();
                    final summary =
                        await controller.restoreFromBackupJson(raw);
                    await LocalAttachmentService.deleteAttachmentFileIfPrivate(
                      picked.path,
                    );
                    if (!context.mounted) return;
                    showAppToast(
                      context,
                      '恢复完成：新增 ${summary.tasksRestored} 条待办'
                      '（跳过 ${summary.skippedDuplicates} 条已有）',
                    );
                  } catch (e) {
                    if (!context.mounted) return;
                    showAppToast(context, '恢复备份失败：$e');
                  }
                },
                icon: const Icon(Icons.download_for_offline_outlined, size: 18),
                label: const Text('从 JSON 备份文件合并恢复'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CheckUpdateTile extends StatefulWidget {
  const _CheckUpdateTile();

  @override
  State<_CheckUpdateTile> createState() => _CheckUpdateTileState();
}

class _CheckUpdateTileState extends State<_CheckUpdateTile> {
  bool _checking = false;
  AppUpdateInfo? _lastFound;

  Future<void> _handleCheckUpdate() async {
    if (_checking) return;
    setState(() => _checking = true);
    try {
      final info = await AppUpdateService.checkForUpdate();
      if (!mounted) return;
      if (info.hasUpdate) {
        setState(() => _lastFound = info);
        _showUpdateAvailableDialog(info);
      } else {
        setState(() => _lastFound = null);
        showAppToast(context, '当前已是最新版本 (v${info.currentVersion})');
      }
    } catch (e) {
      if (!mounted) return;
      _showCheckFailedDialog(e.toString());
    } finally {
      if (mounted) {
        setState(() => _checking = false);
      }
    }
  }

  Future<void> _openExternalUrl(String rawUrl) async {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null) return;
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched && mounted) {
      showAppToast(context, '无法调起浏览器，请复制链接后手动打开');
    }
  }

  void _showUpdateAvailableDialog(AppUpdateInfo info) {
    final sizeText = info.formattedApkSize;
    final pub = info.publishedAt;
    final dateText = pub == null
        ? null
        : '${pub.year}-${pub.month.toString().padLeft(2, '0')}-${pub.day.toString().padLeft(2, '0')}';
    final metaParts = <String>[
      'v${info.currentVersion} → ${info.tagName}',
      if (sizeText != null) sizeText,
      if (dateText != null) dateText,
    ];

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('发现新版本 ${info.tagName}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: AppPalette.cobaltSoft,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  metaParts.join(' · '),
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: AppPalette.cobaltBrand,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                info.releaseNotes.isEmpty
                    ? '本次更新包含问题修复与体验优化，下载后可直接覆盖安装。'
                    : info.releaseNotes,
                style: const TextStyle(fontSize: 13.5, height: 1.5),
              ),
              const SizedBox(height: 10),
              const Text(
                '说明：从 v0.1.7 起使用固定正式签名，下载 APK 后可直接覆盖安装，本地待办与设置不会丢失。',
                style: TextStyle(
                  fontSize: 12,
                  color: AppPalette.inkSecondary,
                  height: 1.45,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('稍后再说'),
          ),
          TextButton(
            onPressed: () async {
              await Clipboard.setData(
                ClipboardData(text: info.preferredDownloadUrl),
              );
              if (!mounted) return;
              if (ctx.mounted) Navigator.pop(ctx);
              showAppToast(context, '已复制新版本下载链接');
            },
            child: const Text('复制直链'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              _openExternalUrl(info.preferredDownloadUrl);
            },
            child: const Text('前往下载'),
          ),
        ],
      ),
    );
  }

  void _showCheckFailedDialog(String errorDetail) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('检查更新失败'),
        content: Text(
          '暂时无法连接 GitHub 获取最新版本信息（国内网络波动或接口限流时常见）。你可以直接用浏览器打开 Releases 页面查看并下载。\n\n详情：$errorDetail',
          style: const TextStyle(fontSize: 13.5, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('关闭'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              _openExternalUrl(AppUpdateService.releasesPageUrl);
            },
            child: const Text('打开 Releases 页面'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final subtitle = _checking
        ? '正在向 GitHub 查询最新版本…'
        : _lastFound != null
            ? '发现新版本 ${_lastFound!.tagName}，点击查看更新内容'
            : '当前版本 v${AppBrand.version} · 点击检查 GitHub 新版本';

    return ListTile(
      leading: _checking
          ? const SizedBox(
              width: 24,
              height: 24,
              child: Padding(
                padding: EdgeInsets.all(2),
                child: CircularProgressIndicator(strokeWidth: 2.2),
              ),
            )
          : Icon(
              Icons.system_update_outlined,
              color: _lastFound != null
                  ? AppPalette.cobaltBrand
                  : AppPalette.inkSecondary,
            ),
      title: const Text(
        '检查更新',
        style: TextStyle(fontWeight: FontWeight.w600),
      ),
      subtitle: Text(
        subtitle,
        style: _lastFound != null
            ? const TextStyle(
                color: AppPalette.cobaltBrand,
                fontWeight: FontWeight.w600,
              )
            : null,
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: _checking ? null : _handleCheckUpdate,
    );
  }
}
