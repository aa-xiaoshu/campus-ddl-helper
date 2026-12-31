import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/brand.dart';
import '../../core/theme.dart';
import '../widgets/app_toast.dart';

/// 30 秒上手指南：按核心使用路径排序，配原生轻量化图文步骤图示。
class FeatureGuidePage extends StatelessWidget {
  const FeatureGuidePage({super.key});

  @override
  Widget build(BuildContext context) {
    final cardBg = Theme.of(context).cardTheme.color ?? AppPalette.surfaceCard;

    return Scaffold(
      appBar: AppBar(title: const Text('30 秒上手指南')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 顶部一句定位
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: AppPalette.cobaltSoft,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: AppPalette.cobaltBrand.withValues(alpha: 0.14),
                ),
              ),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${AppBrand.displayName} · 作业与考试一站汇总',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: AppPalette.cobaltBrand,
                    ),
                  ),
                  SizedBox(height: 4),
                  Text(
                    '学习通、雨课堂、智慧树加上微信/QQ 群里的作业和考表，全收进同一处，本机运行不漏事。',
                    style: TextStyle(
                      fontSize: 12.6,
                      color: AppPalette.inkPrimary,
                      height: 1.45,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // 第 1 张卡：核心主打 —— 三大教务/学习平台汇总
            _GuideCard(
              cardBg: cardBg,
              icon: Icons.school_rounded,
              accent: AppPalette.cobaltBrand,
              badge: '最先配置',
              title: '1. 连接学习通 / 雨课堂 / 智慧树',
              illustration: const _PlatformSyncDiagram(),
              bullets: const [
                '打开底栏「工具」登录常用平台，首页自动按紧急度排好所有作业与考试。',
                '下拉刷新增量快同步；老师提前或改期截止时间时，首页顶部会弹横幅提醒。',
                '底栏「课程」查看章节任务点与课件资料，「成绩」独立看已批分数与老师评语。',
              ],
            ),
            const SizedBox(height: 10),

            // 第 2 张卡：微信 / QQ 群消息、截图与文件导入
            _GuideCard(
              cardBg: cardBg,
              icon: Icons.send_to_mobile_rounded,
              accent: AppPalette.calmTeal,
              badge: '群通知必备',
              title: '2. 微信 / QQ 群消息、截图与 PDF / Word 导入',
              illustration: const _WeChatImportDiagram(),
              bullets: const [
                '老师分条发的群作业，粘贴完第一条后点「+ 追加下一条」，会自动合在一起解析。',
                '考表或多条聊天记录支持一次多选最多 9 张截图，也可在截屏预览页直接点分享。',
                'PDF / Word 群文件用本应用打开后，可新建待办，或一键挂到已有待办当附件。',
              ],
            ),
            const SizedBox(height: 10),

            // 第 3 张卡：三视图切换 + 独立考试周
            _GuideCard(
              cardBg: cardBg,
              icon: Icons.calendar_view_week_rounded,
              accent: AppPalette.examViolet,
              title: '3. 清单 / 周表 / 月历三视图 + 独立「考试周」',
              illustration: const _ThreeViewsDiagram(),
              bullets: const [
                '待办与考试周彻底分开，各自右上角都能在清单、按周时间块网格、月历之间自由切换。',
                '底栏第 2 个「考试周」专盯期末：下一场大倒计时、考场座位、2 小时时间冲突预警、复习进度条，误操作还能随时撤销。',
              ],
            ),
            const SizedBox(height: 10),

            // 第 4 张卡：辅助能力放后 —— 可选免费 AI 整理
            _GuideCard(
              cardBg: cardBg,
              icon: Icons.auto_awesome_outlined,
              accent: AppPalette.urgencyAmber,
              badge: '按需开启',
              title: '4. 可选免费 AI 整理',
              bullets: const [
                '日常截图与群文字默认 100% 在手机本地离线解析，不上传内容，断网也能用。',
                '遇到密密麻麻的多列复杂考表，可在「工具 → AI 整理与识图引擎」按教程免费领智谱 Key，需要时再手动点「云端识别」。',
              ],
            ),
            const SizedBox(height: 10),

            // 第 5 张卡：提醒、独立壁纸、备份与更新
            _GuideCard(
              cardBg: cardBg,
              icon: Icons.notifications_active_outlined,
              accent: AppPalette.cobaltBrand,
              title: '5. 提醒、独立壁纸、备份与更新',
              bullets: const [
                '本地闹钟默认关闭防打扰，可在「工具」页按需开启，附带华为手机保活自检与实测。',
                '支持导出 .ics 到手机系统日历，以及添加 4×2 桌面倒计时小组件。',
                '待办与考试周支持各自换不同相册壁纸；同时提供 JSON 备份恢复与一键检查更新。',
              ],
            ),
            const SizedBox(height: 18),
            Center(
              child: InkWell(
                key: const Key('guide_github_star_link'),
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
      ),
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
}

class _GuideCard extends StatelessWidget {
  const _GuideCard({
    required this.cardBg,
    required this.icon,
    required this.accent,
    required this.title,
    required this.bullets,
    this.badge,
    this.illustration,
  });

  final Color cardBg;
  final IconData icon;
  final Color accent;
  final String title;
  final List<String> bullets;
  final String? badge;
  final Widget? illustration;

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
              if (badge != null) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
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
            ],
          ),
          if (illustration != null) ...[
            const SizedBox(height: 10),
            illustration!,
          ],
          const SizedBox(height: 10),
          for (var i = 0; i < bullets.length; i++)
            Padding(
              padding: EdgeInsets.only(bottom: i == bullets.length - 1 ? 0 : 5),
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
                      bullets[i],
                      style: const TextStyle(
                        fontSize: 12.6,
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

/// 第 1 张卡图示：学习通 / 雨课堂 / 知到标签 + 3 步同步流程图。
class _PlatformSyncDiagram extends StatelessWidget {
  const _PlatformSyncDiagram();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppPalette.paperCanvas,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppPalette.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _PlatformTag(
                label: '学习通',
                fg: AppPalette.cobaltBrand,
                bg: AppPalette.cobaltSoft,
              ),
              _PlatformTag(
                label: '雨课堂',
                fg: AppPalette.calmTeal,
                bg: AppPalette.calmTealSoft,
              ),
              _PlatformTag(
                label: '知到',
                fg: AppPalette.examViolet,
                bg: AppPalette.examVioletSoft,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              const Expanded(
                child: _FlowStepBox(
                  icon: Icons.build_circle_outlined,
                  accent: AppPalette.cobaltBrand,
                  title: '底栏「工具」',
                  subtitle: '选择平台',
                ),
              ),
              const _FlowArrow(),
              const Expanded(
                child: _FlowStepBox(
                  icon: Icons.login_rounded,
                  accent: AppPalette.calmTeal,
                  title: '官方网页登录',
                  subtitle: '免记密码',
                ),
              ),
              const _FlowArrow(),
              const Expanded(
                child: _FlowStepBox(
                  icon: Icons.fact_check_outlined,
                  accent: AppPalette.examViolet,
                  title: '首页自动汇总',
                  subtitle: 'DDL·考试·成绩',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PlatformTag extends StatelessWidget {
  const _PlatformTag({
    required this.label,
    required this.fg,
    required this.bg,
  });

  final String label;
  final Color fg;
  final Color bg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: fg.withValues(alpha: 0.22)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: fg, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: fg,
              height: 1.15,
            ),
          ),
        ],
      ),
    );
  }
}

class _FlowStepBox extends StatelessWidget {
  const _FlowStepBox({
    required this.icon,
    required this.accent,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final Color accent;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 8),
      decoration: BoxDecoration(
        color: AppPalette.surfaceCard,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: AppPalette.hairline),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(7),
            ),
            child: Icon(icon, size: 14, color: accent),
          ),
          const SizedBox(height: 5),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: AppPalette.inkPrimary,
              height: 1.2,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 9.5,
              color: AppPalette.inkMuted,
              height: 1.2,
            ),
          ),
        ],
      ),
    );
  }
}

class _FlowArrow extends StatelessWidget {
  const _FlowArrow();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(horizontal: 2),
      child: Icon(
        Icons.arrow_forward_rounded,
        size: 13,
        color: AppPalette.inkMuted,
      ),
    );
  }
}

/// 第 2 张卡图示：群文字 / 考表多图 / PDF与Word 三条步骤示意条。
class _WeChatImportDiagram extends StatelessWidget {
  const _WeChatImportDiagram();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppPalette.paperCanvas,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppPalette.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _ImportStepStrip(
            icon: Icons.chat_bubble_outline_rounded,
            label: '群文字',
            accent: AppPalette.cobaltBrand,
            steps: const ['长按复制', '粘贴并解析', '+ 追加下一条'],
            extraNote: 'QQ / 浏览器选字也能点悬浮条',
            extraChip: '导入高校DDL',
          ),
          const Divider(height: 14, color: AppPalette.hairline),
          const _ImportStepStrip(
            icon: Icons.collections_outlined,
            label: '考表 / 多图',
            accent: AppPalette.calmTeal,
            steps: ['多选最多 9 张截图', '或截屏点分享', '本地离线识别'],
          ),
          const Divider(height: 14, color: AppPalette.hairline),
          const _ImportStepStrip(
            icon: Icons.description_outlined,
            label: 'PDF / Word',
            accent: AppPalette.examViolet,
            steps: ['微信/QQ 点开文件', '右上角 …', '用其他应用打开', '新建 / 挂到已有'],
          ),
        ],
      ),
    );
  }
}

class _ImportStepStrip extends StatelessWidget {
  const _ImportStepStrip({
    required this.icon,
    required this.label,
    required this.accent,
    required this.steps,
    this.extraNote,
    this.extraChip,
  });

  final IconData icon;
  final String label;
  final Color accent;
  final List<String> steps;
  final String? extraNote;
  final String? extraChip;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 13.5, color: accent),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: accent,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 3,
          runSpacing: 5,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (var i = 0; i < steps.length; i++) ...[
              _StepChip(
                text: steps[i],
                accent: accent,
                highlighted: i == steps.length - 1,
              ),
              if (i != steps.length - 1)
                const Icon(
                  Icons.chevron_right_rounded,
                  size: 14,
                  color: AppPalette.inkMuted,
                ),
            ],
          ],
        ),
        if (extraNote != null && extraChip != null) ...[
          const SizedBox(height: 5),
          Wrap(
            spacing: 5,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                extraNote!,
                style: const TextStyle(
                  fontSize: 10.5,
                  color: AppPalette.inkMuted,
                ),
              ),
              _StepChip(
                text: extraChip!,
                accent: accent,
                highlighted: true,
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _StepChip extends StatelessWidget {
  const _StepChip({
    required this.text,
    required this.accent,
    this.highlighted = false,
  });

  final String text;
  final Color accent;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: highlighted
            ? accent.withValues(alpha: 0.10)
            : AppPalette.surfaceCard,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: highlighted
              ? accent.withValues(alpha: 0.30)
              : AppPalette.hairline,
        ),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10.8,
          fontWeight: highlighted ? FontWeight.w700 : FontWeight.w600,
          color: highlighted ? accent : AppPalette.inkPrimary,
          height: 1.2,
        ),
      ),
    );
  }
}

/// 第 3 张卡图示：清单列表 / 横竖周时间表 / 整月日历 迷你缩略图三连卡。
class _ThreeViewsDiagram extends StatelessWidget {
  const _ThreeViewsDiagram();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppPalette.paperCanvas,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppPalette.hairline),
      ),
      child: const Row(
        children: [
          Expanded(
            child: _MiniViewThumbnail(
              label: '清单列表',
              accent: AppPalette.cobaltBrand,
              preview: _MiniListPreview(),
            ),
          ),
          SizedBox(width: 8),
          Expanded(
            child: _MiniViewThumbnail(
              label: '横竖周时间表',
              accent: AppPalette.calmTeal,
              preview: _MiniWeekGridPreview(),
            ),
          ),
          SizedBox(width: 8),
          Expanded(
            child: _MiniViewThumbnail(
              label: '整月日历',
              accent: AppPalette.examViolet,
              preview: _MiniMonthPreview(),
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniViewThumbnail extends StatelessWidget {
  const _MiniViewThumbnail({
    required this.label,
    required this.accent,
    required this.preview,
  });

  final String label;
  final Color accent;
  final Widget preview;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(7, 7, 7, 6),
      decoration: BoxDecoration(
        color: AppPalette.surfaceCard,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: AppPalette.hairline),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(height: 50, child: preview),
          const SizedBox(height: 6),
          Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 10.2,
              fontWeight: FontWeight.w700,
              color: accent,
              height: 1.15,
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniListPreview extends StatelessWidget {
  const _MiniListPreview();

  @override
  Widget build(BuildContext context) {
    return const Column(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        _MiniListRow(dotColor: AppPalette.urgencyRed, barFactor: 0.92),
        _MiniListRow(dotColor: AppPalette.urgencyAmber, barFactor: 0.74),
        _MiniListRow(dotColor: AppPalette.cobaltBrand, barFactor: 0.84),
      ],
    );
  }
}

class _MiniListRow extends StatelessWidget {
  const _MiniListRow({required this.dotColor, required this.barFactor});

  final Color dotColor;
  final double barFactor;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 13,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(
        color: AppPalette.paperCanvas,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Row(
        children: [
          Container(
            width: 3,
            height: 7,
            decoration: BoxDecoration(
              color: dotColor,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: barFactor,
              child: Container(
                height: 4,
                decoration: BoxDecoration(
                  color: AppPalette.inkMuted.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniWeekGridPreview extends StatelessWidget {
  const _MiniWeekGridPreview();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          children: [
            for (var i = 0; i < 5; i++)
              Expanded(
                child: Container(
                  height: 4,
                  margin: EdgeInsets.only(right: i == 4 ? 0 : 2),
                  decoration: BoxDecoration(
                    color: i == 2
                        ? AppPalette.calmTeal
                        : AppPalette.inkMuted.withValues(alpha: 0.28),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        Expanded(
          child: Row(
            children: [
              _weekColumn(topBlock: AppPalette.cobaltSoft, topBorder: AppPalette.cobaltBrand),
              const SizedBox(width: 2),
              _weekColumn(midBlock: AppPalette.urgencyAmberSoft, midBorder: AppPalette.urgencyAmber),
              const SizedBox(width: 2),
              _weekColumn(
                topBlock: AppPalette.calmTealSoft,
                topBorder: AppPalette.calmTeal,
                botBlock: AppPalette.examVioletSoft,
                botBorder: AppPalette.examViolet,
              ),
              const SizedBox(width: 2),
              _weekColumn(midBlock: AppPalette.cobaltSoft, midBorder: AppPalette.cobaltBrand),
              const SizedBox(width: 2),
              _weekColumn(botBlock: AppPalette.urgencyRedSoft, botBorder: AppPalette.urgencyRed),
            ],
          ),
        ),
      ],
    );
  }

  Widget _weekColumn({
    Color? topBlock,
    Color? topBorder,
    Color? midBlock,
    Color? midBorder,
    Color? botBlock,
    Color? botBorder,
  }) {
    return Expanded(
      child: Column(
        children: [
          _gridCell(topBlock, topBorder),
          const SizedBox(height: 2),
          _gridCell(midBlock, midBorder),
          const SizedBox(height: 2),
          _gridCell(botBlock, botBorder),
        ],
      ),
    );
  }

  Widget _gridCell(Color? fill, Color? border) {
    return Expanded(
      child: Container(
        decoration: BoxDecoration(
          color: fill ?? AppPalette.paperCanvas,
          borderRadius: BorderRadius.circular(2.5),
          border: Border.all(
            color: border?.withValues(alpha: 0.55) ?? AppPalette.hairline,
            width: 0.7,
          ),
        ),
      ),
    );
  }
}

class _MiniMonthPreview extends StatelessWidget {
  const _MiniMonthPreview();

  static const Set<int> _cobaltDays = {3, 11};
  static const Set<int> _violetDays = {6, 17};
  static const Set<int> _redDays = {9};

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(
          height: 5,
          margin: const EdgeInsets.only(bottom: 4),
          decoration: BoxDecoration(
            color: AppPalette.examVioletSoft,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        for (var row = 0; row < 3; row++)
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: row == 2 ? 0 : 2),
              child: Row(
                children: [
                  for (var col = 0; col < 7; col++)
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(right: col == 6 ? 0 : 1.5),
                        child: _dayCell(row * 7 + col),
                      ),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _dayCell(int index) {
    Color color = AppPalette.paperCanvas;
    if (_redDays.contains(index)) {
      color = AppPalette.urgencyRed.withValues(alpha: 0.80);
    } else if (_violetDays.contains(index)) {
      color = AppPalette.examViolet.withValues(alpha: 0.72);
    } else if (_cobaltDays.contains(index)) {
      color = AppPalette.cobaltBrand.withValues(alpha: 0.72);
    }
    return Container(
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(2),
      ),
    );
  }
}
