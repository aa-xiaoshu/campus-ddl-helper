/// 智慧树 / 知到合规官方网页入口配置。
/// 设计原则：严禁破解或硬编码其私有 AES 密钥，不爬取加密后台接口；
/// 仅提供持久化官方网页直达 + 用户主动点击「提取本页可见课程与 DDL」零风险导入。
class ZhihuishuShortcut {
  ZhihuishuShortcut._();

  static const String webHomeUrl = 'https://onlineweb.zhihuishu.com/onlinestuh5';
  static const String hikeHomeUrl = 'https://hike.zhihuishu.com/';
  static const String studyH5Url = 'https://studyh5.zhihuishu.com/';
  static const String mobileHomeUrl = studyH5Url;
  static const String loginUrl = 'https://passport.zhihuishu.com/login';
  static const String displayName = '知到 / 智慧树';
  static const String complianceNote =
      '打开网页登录后，点右上角「提取本页」即可把课程与待办导入看板';
}
