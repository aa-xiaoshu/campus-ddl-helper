enum QrPlatform {
  chaoxing('超星学习通'),
  yuketang('雨课堂 / 长江雨课堂'),
  zhihuishu('智慧树 / 知到'),
  webUrl('普通网页链接'),
  plainText('文本二维码');

  const QrPlatform(this.label);
  final String label;
}

class QrRouteDecision {
  const QrRouteDecision({
    required this.platform,
    required this.rawContent,
    required this.summary,
    required this.actionLabel,
    this.launchUri,
    this.fallbackWebUrl,
  });

  final QrPlatform platform;
  final String rawContent;
  final String summary;
  final String actionLabel;
  /// 优先唤起官方 App 的 URI（如果已安装）
  final Uri? launchUri;
  /// 未安装官方 App 或网页二维码时的官方 WebView 兜底地址
  final String? fallbackWebUrl;
}

/// 课堂扫码安全路由器。
/// 只负责识别二维码所属平台并跳转到官方 App 或官方网页由本人手动完成签到/加入课程，
/// 严禁自动代签、伪造定位或绕过官方校验。
class QrRouterService {
  QrRouterService._();

  static QrRouteDecision classify(String raw) {
    final trimmed = raw.trim();
    final lower = trimmed.toLowerCase();

    // 1. 超星学习通签到码（常见格式：SIGNIN:aid=xxx&source=15&Code=xxx 或 chaoxing.com 链接）
    if (lower.startsWith('signin:') ||
        lower.contains('chaoxing.com') ||
        lower.contains('xuexitong')) {
      final isSignIn = lower.startsWith('signin:') ||
          lower.contains('sign') ||
          lower.contains('activeid') ||
          lower.contains('aid=');

      final isHttp = lower.startsWith('http://') || lower.startsWith('https://');
      return QrRouteDecision(
        platform: QrPlatform.chaoxing,
        rawContent: trimmed,
        summary: isSignIn
            ? '检测到学习通课堂签到码，将跳转官方学习通由你本人确认签到'
            : '检测到学习通课程/活动链接，将在官方页面打开',
        actionLabel: isHttp ? '在官方网页 / 学习通打开' : '唤起官方学习通处理',
        launchUri: isHttp ? Uri.tryParse(trimmed) : Uri.parse('chaoxing://'),
        fallbackWebUrl: isHttp ? trimmed : 'https://i.chaoxing.com/',
      );
    }

    // 2. 雨课堂 / 长江雨课堂 / 荷塘雨课堂
    if (lower.contains('yuketang.cn') || lower.contains('xuetangx.com')) {
      return QrRouteDecision(
        platform: QrPlatform.yuketang,
        rawContent: trimmed,
        summary: '检测到雨课堂课堂二维码，将在官方网页或微信/雨课堂中打开',
        actionLabel: '打开雨课堂官方页面',
        launchUri: Uri.tryParse(trimmed),
        fallbackWebUrl: lower.startsWith('http') ? trimmed : 'https://changjiang.yuketang.cn/',
      );
    }

    // 3. 智慧树 / 知到
    if (lower.contains('zhihuishu.com')) {
      return QrRouteDecision(
        platform: QrPlatform.zhihuishu,
        rawContent: trimmed,
        summary: '检测到智慧树 / 知到链接，将通过官方页面打开',
        actionLabel: '打开智慧树官方页面',
        launchUri: Uri.tryParse(trimmed),
        fallbackWebUrl: lower.startsWith('http')
            ? trimmed
            : 'https://onlineh5.zhihuishu.com/onlineWeb.html',
      );
    }

    // 4. 通用 HTTP(S) 链接（教务系统、问卷星、腾讯文档等）
    if (lower.startsWith('http://') || lower.startsWith('https://')) {
      final host = Uri.tryParse(trimmed)?.host ?? trimmed;
      return QrRouteDecision(
        platform: QrPlatform.webUrl,
        rawContent: trimmed,
        summary: '外部网页链接（$host），可直接在浏览器或内置网页打开',
        actionLabel: '打开链接',
        launchUri: Uri.tryParse(trimmed),
        fallbackWebUrl: trimmed,
      );
    }

    // 5. 非链接纯文本
    return QrRouteDecision(
      platform: QrPlatform.plainText,
      rawContent: trimmed,
      summary: '纯文本内容，可复制到剪贴板或作为待办备注使用',
      actionLabel: '复制内容',
    );
  }
}
