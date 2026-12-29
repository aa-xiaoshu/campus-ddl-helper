/// 智慧树 / 知到合规直达入口。
/// 设计原则：不破解、不硬编码其私有 AES 密钥，不爬取加密接口，
/// 仅提供官方网页快捷入口与课堂扫码跳转，确保零合规与法律风险。
class ZhihuishuShortcut {
  ZhihuishuShortcut._();

  static const String webHomeUrl = 'https://onlineh5.zhihuishu.com/onlineWeb.html';
  static const String loginUrl = 'https://passport.zhihuishu.com/login';
  static const String displayName = '智慧树 / 知到（官方网页直达）';
  static const String complianceNote =
      '为保证零逆向风险，智慧树不抓加密私有接口，仅通过官方网页或官方 App 打开查看与签到。';
}
