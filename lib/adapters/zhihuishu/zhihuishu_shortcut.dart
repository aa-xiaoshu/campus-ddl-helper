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
  static const String displayName = '知到 / 智慧树（官方网页 + 本页提取）';
  static const String complianceNote =
      '零 AES 逆向风险：在内置官方网页（含共享课、翻转课与手机端）登录后，随时点右上角「提取本页」把屏幕可见的课程进度、作业/考试 DDL 与成绩预览同步到看板。';
}
