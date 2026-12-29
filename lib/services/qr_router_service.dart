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
    if (trimmed.isEmpty) {
      return const QrRouteDecision(
        platform: QrPlatform.plainText,
        rawContent: '',
        summary: '二维码内容为空，请重新对准清晰二维码扫描',
        actionLabel: '复制内容',
      );
    }

    final lower = trimmed.toLowerCase();

    // 安全拦截：绝不执行 javascript:/data:/file:/vbscript: 等高危协议
    if (lower.startsWith('javascript:') ||
        lower.startsWith('data:') ||
        lower.startsWith('file:') ||
        lower.startsWith('vbscript:')) {
      return QrRouteDecision(
        platform: QrPlatform.plainText,
        rawContent: trimmed,
        summary: '检测到非网页脚本或本地协议内容，出于安全考虑不直接跳转，仅按纯文本展示',
        actionLabel: '复制内容',
      );
    }

    final parsedUri = Uri.tryParse(trimmed);
    final isHttp = parsedUri != null &&
        (parsedUri.scheme == 'http' || parsedUri.scheme == 'https') &&
        parsedUri.host.isNotEmpty;
    final host = isHttp ? parsedUri.host.toLowerCase() : '';

    // 1. 超星学习通（SIGNIN:、mobilelearn.chaoxing.com、mooc1.chaoxing.com、fanya、xuexitong）
    final isChaoxingHttp = isHttp &&
        (_matchesDomain(host, 'chaoxing.com') ||
            _matchesDomain(host, 'xuexitong.com') ||
            host.contains('fanya') ||
            host.contains('xuexitong'));
    final isChaoxingCode = !isHttp &&
        (lower.startsWith('signin:') ||
            lower.startsWith('chaoxing://') ||
            lower.contains('chaoxing.com') ||
            lower.contains('xuexitong') ||
            lower.contains('fanya'));

    if (isChaoxingHttp || isChaoxingCode) {
      final isSignIn = lower.startsWith('signin:') ||
          lower.contains('sign') ||
          lower.contains('activeid') ||
          lower.contains('aid=') ||
          host == 'mobilelearn.chaoxing.com';

      return QrRouteDecision(
        platform: QrPlatform.chaoxing,
        rawContent: trimmed,
        summary: isSignIn
            ? '检测到学习通课堂签到/活动码，将跳转官方学习通由你本人手动确认签到'
            : '检测到学习通 / 泛雅课程链接，将在官方页面安全打开',
        actionLabel: isHttp ? '在官方网页 / 学习通打开' : '唤起官方学习通处理',
        launchUri: isHttp ? parsedUri : Uri.parse('chaoxing://'),
        fallbackWebUrl: isHttp ? trimmed : 'https://i.chaoxing.com/',
      );
    }

    // 2. 雨课堂 / 长江雨课堂 / 荷塘雨课堂（yuketang.cn、xuetangx.com、rainclassroom）
    final isYuketangHttp = isHttp &&
        (_matchesDomain(host, 'yuketang.cn') ||
            _matchesDomain(host, 'xuetangx.com') ||
            host.contains('rainclassroom'));
    final isYuketangCode = !isHttp &&
        (lower.contains('yuketang.cn') ||
            lower.contains('xuetangx.com') ||
            lower.contains('rainclassroom'));

    if (isYuketangHttp || isYuketangCode) {
      final isCustomScheme =
          !isHttp && parsedUri != null && parsedUri.scheme.isNotEmpty;
      return QrRouteDecision(
        platform: QrPlatform.yuketang,
        rawContent: trimmed,
        summary: '检测到雨课堂课堂二维码，将跳转官方雨课堂页面由你本人手动操作',
        actionLabel: '打开雨课堂官方页面',
        launchUri: (isHttp || isCustomScheme) ? parsedUri : null,
        fallbackWebUrl: isHttp ? trimmed : 'https://changjiang.yuketang.cn/',
      );
    }

    // 3. 智慧树 / 知到（zhihuishu.com、zhidao，排除无关的 baidu.com）
    final isZhihuishuHttp = isHttp &&
        (_matchesDomain(host, 'zhihuishu.com') ||
            (host.contains('zhidao') && !_matchesDomain(host, 'baidu.com')));
    final isZhihuishuCode = !isHttp &&
        (lower.contains('zhihuishu.com') ||
            lower.contains('zhihuishu') ||
            lower.startsWith('zhidao://') ||
            lower.startsWith('zhidao:'));

    if (isZhihuishuHttp || isZhihuishuCode) {
      final isCustomScheme =
          !isHttp && parsedUri != null && parsedUri.scheme.isNotEmpty;
      return QrRouteDecision(
        platform: QrPlatform.zhihuishu,
        rawContent: trimmed,
        summary: '检测到智慧树 / 知到课堂链接，将跳转官方页面由你本人手动操作',
        actionLabel: '打开智慧树官方页面',
        launchUri: (isHttp || isCustomScheme) ? parsedUri : null,
        fallbackWebUrl: isHttp
            ? trimmed
            : 'https://onlineh5.zhihuishu.com/onlineWeb.html',
      );
    }

    // 4. 常见高校 SSO / 教务 / 问卷与协作文档链接（严格仅跳转官方页面）
    if (isHttp) {
      if (_matchesDomain(host, 'wjx.cn') || _matchesDomain(host, 'wjx.top')) {
        return QrRouteDecision(
          platform: QrPlatform.webUrl,
          rawContent: trimmed,
          summary: '检测到问卷星表单链接（$host），将在官方页面打开由你本人填写',
          actionLabel: '打开问卷星填写',
          launchUri: parsedUri,
          fallbackWebUrl: trimmed,
        );
      }

      if (_matchesDomain(host, 'docs.qq.com')) {
        return QrRouteDecision(
          platform: QrPlatform.webUrl,
          rawContent: trimmed,
          summary: '检测到腾讯文档/收集表链接（$host），将在官方页面安全打开',
          actionLabel: '打开腾讯文档',
          launchUri: parsedUri,
          fallbackWebUrl: trimmed,
        );
      }

      if (_matchesDomain(host, 'kdocs.cn')) {
        return QrRouteDecision(
          platform: QrPlatform.webUrl,
          rawContent: trimmed,
          summary: '检测到金山文档/表单链接（$host），将在官方页面安全打开',
          actionLabel: '打开金山文档',
          launchUri: parsedUri,
          fallbackWebUrl: trimmed,
        );
      }

      final isSsoPath = host.startsWith('id.') ||
          host.startsWith('ids.') ||
          host.startsWith('sso.') ||
          host.startsWith('cas.') ||
          lower.contains('authserver') ||
          lower.contains('/sso/');

      if (_matchesDomain(host, 'scu.edu.cn')) {
        return QrRouteDecision(
          platform: QrPlatform.webUrl,
          rawContent: trimmed,
          summary: isSsoPath
              ? '检测到四川大学统一身份认证页面（$host），将跳转官方页面由你本人手动登录'
              : '检测到四川大学校园网官方链接（$host），将在官方页面安全打开',
          actionLabel: isSsoPath ? '打开川大统一认证' : '打开川大官方页面',
          launchUri: parsedUri,
          fallbackWebUrl: trimmed,
        );
      }

      if (host.endsWith('.edu.cn')) {
        return QrRouteDecision(
          platform: QrPlatform.webUrl,
          rawContent: trimmed,
          summary: isSsoPath
              ? '检测到高校统一身份认证页面（$host），将跳转官方页面由你本人手动登录'
              : '检测到高校官方网页（$host），将在浏览器或内置网页打开',
          actionLabel: isSsoPath ? '打开高校官方认证页' : '打开高校官方页面',
          launchUri: parsedUri,
          fallbackWebUrl: trimmed,
        );
      }

      return QrRouteDecision(
        platform: QrPlatform.webUrl,
        rawContent: trimmed,
        summary: '外部网页链接（$host），可直接在浏览器或内置网页打开',
        actionLabel: '打开链接',
        launchUri: parsedUri,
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

  static bool _matchesDomain(String host, String domain) {
    return host == domain || host.endsWith('.$domain');
  }
}
