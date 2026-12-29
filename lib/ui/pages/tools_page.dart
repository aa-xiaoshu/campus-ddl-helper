import 'package:flutter/material.dart';

import '../../adapters/yuketang/yuketang_adapter.dart';
import '../../adapters/zhihuishu/zhihuishu_shortcut.dart';
import '../../core/brand.dart';
import '../../core/theme.dart';
import '../../data/app_controller.dart';
import 'chaoxing_login_page.dart';
import 'qr_scanner_page.dart';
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
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('当前没有带截止时间的未完成待办可导出'),
                            ),
                          );
                        }
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // 2. 平台连接区（学习通 + 雨课堂 + 知到/智慧树）
              const Padding(
                padding: EdgeInsets.only(left: 2, bottom: 8),
                child: Text(
                  '学习平台连接（纯本地只读，零服务器中转）',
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
                            ? '已连接（会话加密保存在本机 Android Keystore）'
                            : '打开学习通官方登录页，登录后自动读取本机只读会话',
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
                              child: const Text('立即只读同步'),
                            ),
                            const SizedBox(width: 10),
                            TextButton(
                              onPressed: controller.disconnectChaoxing,
                              child: const Text(
                                '退出并清除会话',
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
                            ? '已连接（$yktHostLabel · 纯 JSON 只读同步）'
                            : '支持长江雨课堂、标准版与荷塘雨课堂，官方网页登录后纯 JSON 只读同步',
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
                              child: const Text('立即只读同步'),
                            ),
                            const SizedBox(width: 10),
                            TextButton(
                              onPressed: controller.disconnectYuketang,
                              child: const Text(
                                '退出并清除会话',
                                style: TextStyle(color: AppPalette.urgencyRed),
                              ),
                            ),
                          ],
                        ),
                      ),
                    const Divider(),

                    // 知到 / 智慧树（官方网页 + 本页可视内容零逆向提取）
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

              // 3. 本地只读请求审计日志
              const Padding(
                padding: EdgeInsets.only(left: 2, bottom: 8),
                child: Text(
                  '本地只读请求审计日志（合规透明）',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppPalette.inkSecondary,
                  ),
                ),
              ),
              Card(
                child: controller.auditLogs.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.all(16),
                        child: Text(
                          '暂无请求记录。本应用所有平台同步均为低频 GET 只读请求，且每次请求都会记录在这里供你核查。',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: AppPalette.inkMuted,
                          ),
                        ),
                      )
                    : ListView.separated(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: controller.auditLogs.take(15).length,
                        separatorBuilder: (_, __) => const Divider(),
                        itemBuilder: (context, index) {
                          final log = controller.auditLogs[index];
                          final t = log.timestamp;
                          final ts =
                              '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';
                          return ListTile(
                            dense: true,
                            leading: Icon(
                              log.trippedCircuitBreaker
                                  ? Icons.warning_amber_rounded
                                  : Icons.verified_user_outlined,
                              size: 18,
                              color: log.trippedCircuitBreaker
                                  ? AppPalette.urgencyRed
                                  : AppPalette.calmTeal,
                            ),
                            title: Text(
                              '[${log.platform}] ${log.method} ${log.summary}',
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
              const SizedBox(height: 16),
              Center(
                child: Text(
                  '${AppBrand.displayName} v${AppBrand.version} · 纯本地开源工具',
                  style:
                      const TextStyle(fontSize: 12, color: AppPalette.inkMuted),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
