import 'package:flutter/material.dart';

import '../../core/brand.dart';
import '../../core/theme.dart';

/// 简短直观的 30 秒功能介绍与上手技巧页，突出容易被忽略的微信/QQ 划词与文件直达入口。
class FeatureGuidePage extends StatelessWidget {
  const FeatureGuidePage({super.key});

  @override
  Widget build(BuildContext context) {
    final cardBg = Theme.of(context).cardTheme.color ?? AppPalette.surfaceCard;

    return Scaffold(
      appBar: AppBar(title: const Text('30 秒上手指南')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          // 顶部一句定位
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppPalette.cobaltSoft,
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${AppBrand.displayName} · 帮你盯紧每一场作业与考试',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppPalette.cobaltBrand,
                  ),
                ),
                SizedBox(height: 6),
                Text(
                  '把学习通、雨课堂、智慧树和微信/QQ 群里的作业、考表、文件统一汇总到一个页面，本地运行、免记密码、不漏事。',
                  style: TextStyle(
                    fontSize: 13,
                    color: AppPalette.inkPrimary,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // 最容易忽略的隐藏神技放在第一位高亮
          _GuideCard(
            cardBg: cardBg,
            icon: Icons.send_to_mobile_rounded,
            accent: AppPalette.cobaltBrand,
            badge: '推荐必看',
            title: '1. 微信 / QQ 群消息与文件直达导入',
            bullets: const [
              '群里文字通知：双击或长按选中文字 → 悬浮条点「导入高校DDL」（若没看到就点右侧 ⋮），一步提取截止时间。',
              '考表 / 截图：点开图片 → 右下角「…」→「用其他应用打开」→ 选「高校 DDL 助手」，直接离线识图建卡。',
              'PDF / Word 作业文件：在微信/QQ 点开群文件 →「用其他应用打开」→ 选本应用，自动提取内容并把原文件挂成附件。',
              '注：微信自带「转发」仅限转给微信好友，所有外部 App 都通过上面两条入口进入。',
            ],
          ),
          const SizedBox(height: 10),

          _GuideCard(
            cardBg: cardBg,
            icon: Icons.event_note_rounded,
            accent: AppPalette.examViolet,
            title: '2. 底部「考试周」专属看板',
            bullets: const [
              '直接点底栏第 2 个「考试周」即可查看全部待考科目、倒计时、考场教室与座位号。',
              '自动检测 2 小时内的考试时间冲突；每门课可记录复习进度（0%~100%）并挂载本地复习资料附件。',
              '右上角「识图导考表」支持直接把教务处/不高山考表截图或 PDF/Word 批量导入。',
            ],
          ),
          const SizedBox(height: 10),

          _GuideCard(
            cardBg: cardBg,
            icon: Icons.school_outlined,
            accent: AppPalette.calmTeal,
            title: '3. 学习通 / 雨课堂 / 智慧树三平台汇总',
            bullets: const [
              '在底栏「工具」页连接常用学习平台，首页自动按紧急度分桶（已逾期 / 24h 内 / 3 天内 / 更晚）。',
              '下拉刷新增量快同步；若老师突然提前或延后了截止时间，首页顶部会弹出变更提醒横幅。',
              '底栏「课程」看章节任务点进度与课件资料，「成绩」独立查看已交作业分数与教师评语。',
            ],
          ),
          const SizedBox(height: 10),

          _GuideCard(
            cardBg: cardBg,
            icon: Icons.auto_awesome_outlined,
            accent: AppPalette.urgencyAmber,
            title: '4. 离线识图 + 可选免费 AI 整理',
            bullets: const [
              '点首页右下角「记一条」可手动新建、粘贴文字、选图或导入 PDF/Word，默认 100% 在手机本地识别。',
              '遇到复杂多列考表截图时，可在「工具 → AI 整理与识图引擎」按教程免费领智谱 Key，需要时再手动点「云端识别」。',
            ],
          ),
          const SizedBox(height: 10),

          _GuideCard(
            cardBg: cardBg,
            icon: Icons.notifications_active_outlined,
            accent: AppPalette.cobaltBrand,
            title: '5. 提醒、壁纸、备份与更新',
            bullets: const [
              '本地定时闹钟默认关闭防打扰，可在「工具 → 本地定时提醒与自检」按需开启（附华为手机保活检测与 5 秒实测）。',
              '支持导出 .ics 到手机系统日历、添加 4×2 桌面倒计时小组件。',
              '「工具」页还支持自定义相册背景与卡片透明度、一键 JSON 备份恢复与「检查更新」覆盖升级。',
            ],
          ),
        ],
      ),
    );
  }
}

class _GuideCard extends StatelessWidget {
  const _GuideCard({
    required this.cardBg,
    required this.icon,
    required this.accent,
    required this.title,
    required this.bullets,
    this.badge,
  });

  final Color cardBg;
  final IconData icon;
  final Color accent;
  final String title;
  final List<String> bullets;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppPalette.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 19, color: accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: AppPalette.inkPrimary,
                  ),
                ),
              ),
              if (badge != null)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    badge!,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: accent,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          for (final line in bullets)
            Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '· ',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: accent,
                      height: 1.45,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      line,
                      style: const TextStyle(
                        fontSize: 12.8,
                        color: AppPalette.inkSecondary,
                        height: 1.45,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
