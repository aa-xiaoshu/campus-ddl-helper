import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// 基于 Android Keystore / EncryptedSharedPreferences 的本地凭证仓库。
/// 仅存储用户官方网页登录后的会话 Cookie，绝不上传云端，也不明文落盘。
class SecureSessionStore {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  static const _chaoxingCookieKey = 'session_chaoxing_cookie_v1';

  Future<String?> readChaoxingCookie() async {
    final raw = await _storage.read(key: _chaoxingCookieKey);
    if (raw == null || raw.trim().isEmpty) return null;
    return raw.trim();
  }

  Future<void> saveChaoxingCookie(String cookie) async {
    await _storage.write(key: _chaoxingCookieKey, value: cookie.trim());
  }

  Future<void> clearChaoxingCookie() async {
    await _storage.delete(key: _chaoxingCookieKey);
  }
}
