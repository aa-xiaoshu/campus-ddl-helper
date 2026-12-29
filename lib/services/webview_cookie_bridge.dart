import 'package:flutter/services.dart';

/// 通过 Android 系统 WebView CookieManager 安全读取本机当前登录态（包含 HttpOnly Cookie）。
/// 绝不接触用户账号密码，仅读取用户已登录域名的会话 Cookie 并交由 Keystore 加密存储。
class WebViewCookieBridge {
  WebViewCookieBridge._();

  static const _channel =
      MethodChannel('io.github.aaxiaoshu.campus_ddl/cookies');

  static Future<Map<String, String>> readMergedCookies(List<String> urls) async {
    final merged = <String, String>{};
    for (final url in urls) {
      final raw = await _channel.invokeMethod<String>(
            'getCookies',
            {'url': url},
          ) ??
          '';
      for (final part in raw.split(';')) {
        final trimmed = part.trim();
        final eq = trimmed.indexOf('=');
        if (eq > 0) {
          final name = trimmed.substring(0, eq).trim();
          final value = trimmed.substring(eq + 1).trim();
          if (name.isNotEmpty && value.isNotEmpty) {
            merged[name] = value;
          }
        }
      }
    }
    return merged;
  }

  static String toHeader(Map<String, String> cookies) =>
      cookies.entries.map((e) => '${e.key}=${e.value}').join('; ');
}
