import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// 基于 Android Keystore 的本地加密凭证仓库。
/// 使用标准 Keystore 模式 + resetOnError（避开旧版 security-crypto alpha 在部分国产 ROM 上的启动崩溃），
/// 所有读写均带异常保护，绝不会因密钥区异常导致 App 闪退。
class SecureSessionStore {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(
      encryptedSharedPreferences: false,
      resetOnError: true,
    ),
  );

  static const _chaoxingCookieKey = 'session_chaoxing_cookie_v1';
  static const _yuketangCookieKey = 'session_yuketang_cookie_v1';
  static const _yuketangHostKey = 'session_yuketang_host_v1';
  static const _cloudAiApiKey = 'ai_cloud_api_key_v1';

  Future<String?> _safeRead(String key) async {
    try {
      final raw = await _storage.read(key: key);
      if (raw == null || raw.trim().isEmpty) return null;
      return raw.trim();
    } catch (_) {
      return null;
    }
  }

  Future<void> _safeWrite(String key, String value) async {
    try {
      await _storage.write(key: key, value: value.trim());
    } catch (_) {
      // 密钥区异常时清空重来一次
      try {
        await _storage.deleteAll();
        await _storage.write(key: key, value: value.trim());
      } catch (_) {}
    }
  }

  Future<void> _safeDelete(String key) async {
    try {
      await _storage.delete(key: key);
    } catch (_) {}
  }

  Future<String?> readChaoxingCookie() => _safeRead(_chaoxingCookieKey);

  Future<void> saveChaoxingCookie(String cookie) =>
      _safeWrite(_chaoxingCookieKey, cookie);

  Future<void> clearChaoxingCookie() => _safeDelete(_chaoxingCookieKey);

  Future<String?> readYuketangCookie() => _safeRead(_yuketangCookieKey);

  Future<String> readYuketangHost() async {
    return (await _safeRead(_yuketangHostKey)) ?? 'changjiang.yuketang.cn';
  }

  Future<void> saveYuketangSession({
    required String cookie,
    required String host,
  }) async {
    await _safeWrite(_yuketangCookieKey, cookie);
    await _safeWrite(_yuketangHostKey, host);
  }

  Future<void> clearYuketangSession() => _safeDelete(_yuketangCookieKey);

  Future<String?> readCloudAiKey() => _safeRead(_cloudAiApiKey);

  Future<void> saveCloudAiKey(String apiKey) =>
      _safeWrite(_cloudAiApiKey, apiKey);

  Future<void> clearCloudAiKey() => _safeDelete(_cloudAiApiKey);
}
