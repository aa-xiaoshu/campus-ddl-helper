import 'dart:convert';
import 'dart:io';

import '../core/brand.dart';

class AppUpdateInfo {
  const AppUpdateInfo({
    required this.currentVersion,
    required this.latestVersion,
    required this.tagName,
    required this.hasUpdate,
    required this.releaseUrl,
    required this.releaseNotes,
    this.apkDownloadUrl,
    this.apkName,
    this.apkSizeBytes,
    this.publishedAt,
  });

  final String currentVersion;
  final String latestVersion;
  final String tagName;
  final bool hasUpdate;
  final String releaseUrl;
  final String releaseNotes;
  final String? apkDownloadUrl;
  final String? apkName;
  final int? apkSizeBytes;
  final DateTime? publishedAt;

  String get preferredDownloadUrl => apkDownloadUrl ?? releaseUrl;

  String? get formattedApkSize {
    final bytes = apkSizeBytes;
    if (bytes == null || bytes <= 0) return null;
    final mb = bytes / (1024 * 1024);
    if (mb >= 1) {
      return '${mb.toStringAsFixed(1)} MB';
    }
    return '${(bytes / 1024).toStringAsFixed(0)} KB';
  }
}

typedef UpdateJsonFetcher = Future<Map<String, dynamic>> Function(Uri uri);

/// 纯手动触发的 GitHub Releases 更新检查器。
/// 不在后台静默上报设备信息，仅在用户主动点击「检查更新」时请求公开 Release 元数据。
class AppUpdateService {
  AppUpdateService._();

  static const String repoOwner = 'aa-xiaoshu';
  static const String repoName = 'campus-ddl-helper';

  static final Uri latestReleaseApiUri = Uri.https(
    'api.github.com',
    '/repos/$repoOwner/$repoName/releases/latest',
  );

  static const String releasesPageUrl =
      'https://github.com/$repoOwner/$repoName/releases';

  /// 比较两个语义化版本号：返回 >0 表示 a > b，0 表示相等，<0 表示 a < b。
  static int compareVersions(String a, String b) {
    final parsedA = _ParsedVersion.parse(a);
    final parsedB = _ParsedVersion.parse(b);

    final maxLen = parsedA.numbers.length > parsedB.numbers.length
        ? parsedA.numbers.length
        : parsedB.numbers.length;
    for (var i = 0; i < maxLen; i++) {
      final na = i < parsedA.numbers.length ? parsedA.numbers[i] : 0;
      final nb = i < parsedB.numbers.length ? parsedB.numbers[i] : 0;
      if (na != nb) return na.compareTo(nb);
    }

    // 同主版本下：正式版（无预发布后缀）高于预发布版（如 0.1.8 > 0.1.8-beta.1）
    if (parsedA.prerelease.isEmpty && parsedB.prerelease.isEmpty) return 0;
    if (parsedA.prerelease.isEmpty) return 1;
    if (parsedB.prerelease.isEmpty) return -1;

    final preA = parsedA.prerelease.split('.');
    final preB = parsedB.prerelease.split('.');
    final preMax = preA.length > preB.length ? preA.length : preB.length;
    for (var i = 0; i < preMax; i++) {
      if (i >= preA.length) return -1;
      if (i >= preB.length) return 1;
      final ia = int.tryParse(preA[i]);
      final ib = int.tryParse(preB[i]);
      if (ia != null && ib != null) {
        if (ia != ib) return ia.compareTo(ib);
      } else {
        final cmp = preA[i].compareTo(preB[i]);
        if (cmp != 0) return cmp;
      }
    }
    return 0;
  }

  /// 仅放行本仓库官方 GitHub Release 或 GitHub 官方附件域名的 HTTPS 链接。
  static bool isTrustedReleaseUrl(String rawUrl) {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      return false;
    }
    final host = uri.host.toLowerCase();
    if (host == 'github.com') {
      final lowerPath = uri.path.toLowerCase();
      return lowerPath == '/$repoOwner/$repoName' ||
          lowerPath.startsWith('/$repoOwner/$repoName/');
    }
    return host == 'objects.githubusercontent.com' ||
        host == 'release-assets.githubusercontent.com';
  }

  static AppUpdateInfo parseReleaseJson(
    Map<String, dynamic> json, {
    String currentVersion = AppBrand.version,
  }) {
    final rawTag = (json['tag_name'] ?? '').toString().trim();
    if (rawTag.isEmpty) {
      throw const FormatException('Release 数据缺少 tag_name');
    }
    final cleanLatest = _stripVersionPrefix(rawTag);
    final cleanCurrent = _stripVersionPrefix(currentVersion);
    final hasUpdate = compareVersions(cleanLatest, cleanCurrent) > 0;

    final rawHtmlUrl = (json['html_url'] ?? '').toString().trim();
    final safeReleaseUrl =
        isTrustedReleaseUrl(rawHtmlUrl) ? rawHtmlUrl : releasesPageUrl;

    String? apkUrl;
    String? apkName;
    int? apkSize;
    final assets = json['assets'];
    if (assets is List) {
      for (final item in assets) {
        if (item is! Map) continue;
        final name = (item['name'] ?? '').toString().trim();
        final url = (item['browser_download_url'] ?? '').toString().trim();
        if (!name.toLowerCase().endsWith('.apk')) continue;
        if (!isTrustedReleaseUrl(url)) continue;
        apkUrl = url;
        apkName = name;
        final sizeRaw = item['size'];
        if (sizeRaw is int) {
          apkSize = sizeRaw;
        } else if (sizeRaw is num) {
          apkSize = sizeRaw.toInt();
        }
        break;
      }
    }

    final notes = (json['body'] ?? '').toString().trim();
    final publishedRaw = (json['published_at'] ?? '').toString().trim();
    final publishedAt =
        publishedRaw.isEmpty ? null : DateTime.tryParse(publishedRaw)?.toLocal();

    return AppUpdateInfo(
      currentVersion: cleanCurrent,
      latestVersion: cleanLatest,
      tagName: rawTag.startsWith('v') || rawTag.startsWith('V')
          ? rawTag
          : 'v$rawTag',
      hasUpdate: hasUpdate,
      releaseUrl: safeReleaseUrl,
      releaseNotes: notes,
      apkDownloadUrl: apkUrl,
      apkName: apkName,
      apkSizeBytes: apkSize,
      publishedAt: publishedAt,
    );
  }

  static Future<AppUpdateInfo> checkForUpdate({
    String currentVersion = AppBrand.version,
    UpdateJsonFetcher? fetcher,
    Duration timeout = const Duration(seconds: 12),
  }) async {
    final json = fetcher != null
        ? await fetcher(latestReleaseApiUri)
        : await _fetchReleaseJson(latestReleaseApiUri, timeout: timeout);
    return parseReleaseJson(json, currentVersion: currentVersion);
  }

  static Future<Map<String, dynamic>> _fetchReleaseJson(
    Uri uri, {
    required Duration timeout,
  }) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final request = await client.getUrl(uri).timeout(timeout);
      request.headers.set('Accept', 'application/vnd.github+json');
      request.headers.set(
        'User-Agent',
        '${AppBrand.codename}/${AppBrand.version}',
      );
      final response = await request.close().timeout(timeout);
      final body = await response.transform(utf8.decoder).join().timeout(timeout);
      if (response.statusCode == 403 || response.statusCode == 429) {
        throw const HttpException('GitHub 接口请求频率受限，请稍后再试或直接打开 Releases 页面');
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException('GitHub 接口返回 HTTP ${response.statusCode}');
      }
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('GitHub Release 响应格式无效');
      }
      return decoded;
    } finally {
      client.close(force: true);
    }
  }

  static String _stripVersionPrefix(String raw) {
    var s = raw.trim();
    if (s.startsWith('v') || s.startsWith('V')) {
      s = s.substring(1);
    }
    final plusIdx = s.indexOf('+');
    if (plusIdx >= 0) {
      s = s.substring(0, plusIdx);
    }
    return s.trim();
  }
}

class _ParsedVersion {
  const _ParsedVersion(this.numbers, this.prerelease);

  final List<int> numbers;
  final String prerelease;

  static _ParsedVersion parse(String raw) {
    var s = raw.trim();
    if (s.startsWith('v') || s.startsWith('V')) {
      s = s.substring(1);
    }
    final plusIdx = s.indexOf('+');
    if (plusIdx >= 0) {
      s = s.substring(0, plusIdx);
    }
    var prerelease = '';
    final dashIdx = s.indexOf('-');
    if (dashIdx >= 0) {
      prerelease = s.substring(dashIdx + 1).trim().toLowerCase();
      s = s.substring(0, dashIdx);
    }
    final nums = s
        .split('.')
        .map((part) => int.tryParse(part.trim()) ?? 0)
        .toList();
    return _ParsedVersion(nums, prerelease);
  }
}
