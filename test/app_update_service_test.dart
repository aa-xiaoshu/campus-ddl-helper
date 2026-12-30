import 'package:campus_ddl/services/app_update_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AppUpdateService.compareVersions', () {
    test('handles standard semver, v prefix, build number and multi-digit segments', () {
      expect(AppUpdateService.compareVersions('v0.1.8', '0.1.7'), greaterThan(0));
      expect(AppUpdateService.compareVersions('0.1.10', '0.1.9'), greaterThan(0));
      expect(AppUpdateService.compareVersions('v0.2.0', '0.1.99'), greaterThan(0));
      expect(AppUpdateService.compareVersions('0.1.7+8', 'v0.1.7'), equals(0));
      expect(AppUpdateService.compareVersions('0.1.6', '0.1.7'), lessThan(0));
    });

    test('treats stable release as newer than same-version prerelease', () {
      expect(
        AppUpdateService.compareVersions('0.1.8', '0.1.8-beta.1'),
        greaterThan(0),
      );
      expect(
        AppUpdateService.compareVersions('0.1.8-beta.2', '0.1.8-beta.1'),
        greaterThan(0),
      );
    });
  });

  group('AppUpdateService.isTrustedReleaseUrl', () {
    test('allows only official repo GitHub URLs and rejects untrusted hosts/schemes', () {
      expect(
        AppUpdateService.isTrustedReleaseUrl(
          'https://github.com/aa-xiaoshu/campus-ddl-helper/releases/download/v0.1.8/campus-ddl-helper-v0.1.8.apk',
        ),
        isTrue,
      );
      expect(
        AppUpdateService.isTrustedReleaseUrl(
          'https://objects.githubusercontent.com/github-production-release-asset/foo.apk',
        ),
        isTrue,
      );
      expect(
        AppUpdateService.isTrustedReleaseUrl(
          'https://github.com/evil/other-repo/releases/download/v9.9.9/evil.apk',
        ),
        isFalse,
      );
      expect(
        AppUpdateService.isTrustedReleaseUrl('http://github.com/aa-xiaoshu/campus-ddl-helper'),
        isFalse,
      );
      expect(
        AppUpdateService.isTrustedReleaseUrl('javascript:alert(1)'),
        isFalse,
      );
    });
  });

  group('AppUpdateService.checkForUpdate & parseReleaseJson', () {
    test('detects newer version, extracts trusted APK asset and formats size', () async {
      final info = await AppUpdateService.checkForUpdate(
        currentVersion: '0.1.7',
        fetcher: (_) async => <String, dynamic>{
          'tag_name': 'v0.1.8',
          'html_url':
              'https://github.com/aa-xiaoshu/campus-ddl-helper/releases/tag/v0.1.8',
          'body': '新增检查更新功能',
          'published_at': '2026-12-31T08:00:00Z',
          'assets': [
            {
              'name': 'checksums.txt',
              'size': 256,
              'browser_download_url':
                  'https://github.com/aa-xiaoshu/campus-ddl-helper/releases/download/v0.1.8/checksums.txt',
            },
            {
              'name': 'campus-ddl-helper-v0.1.8.apk',
              'size': 112986272,
              'browser_download_url':
                  'https://github.com/aa-xiaoshu/campus-ddl-helper/releases/download/v0.1.8/campus-ddl-helper-v0.1.8.apk',
            },
          ],
        },
      );

      expect(info.hasUpdate, isTrue);
      expect(info.tagName, 'v0.1.8');
      expect(info.latestVersion, '0.1.8');
      expect(info.apkName, 'campus-ddl-helper-v0.1.8.apk');
      expect(info.formattedApkSize, '107.8 MB');
      expect(
        info.preferredDownloadUrl,
        'https://github.com/aa-xiaoshu/campus-ddl-helper/releases/download/v0.1.8/campus-ddl-helper-v0.1.8.apk',
      );
    });

    test('falls back safely when APK URL points to untrusted host', () {
      final info = AppUpdateService.parseReleaseJson(
        <String, dynamic>{
          'tag_name': 'v0.1.8',
          'html_url': 'https://evil.example.com/fake',
          'body': 'test',
          'assets': [
            {
              'name': 'fake.apk',
              'size': 1024,
              'browser_download_url': 'https://evil.example.com/fake.apk',
            },
          ],
        },
        currentVersion: '0.1.7',
      );

      expect(info.hasUpdate, isTrue);
      expect(info.apkDownloadUrl, isNull);
      expect(info.releaseUrl, AppUpdateService.releasesPageUrl);
      expect(info.preferredDownloadUrl, AppUpdateService.releasesPageUrl);
    });

    test('reports up-to-date when remote version equals or lags current', () {
      final info = AppUpdateService.parseReleaseJson(
        <String, dynamic>{
          'tag_name': 'v0.1.7',
          'html_url':
              'https://github.com/aa-xiaoshu/campus-ddl-helper/releases/tag/v0.1.7',
          'body': '',
          'assets': const [],
        },
        currentVersion: '0.1.7',
      );

      expect(info.hasUpdate, isFalse);
      expect(info.currentVersion, '0.1.7');
      expect(info.latestVersion, '0.1.7');
    });
  });
}
