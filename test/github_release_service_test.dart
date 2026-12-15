import 'package:flutter_test/flutter_test.dart';
import 'package:prova_social/core/update/github_release_service.dart';

void main() {
  test('identifica uma versão mais recente', () {
    expect(GithubReleaseService.isNewer('0.2.1', '0.2.0'), isTrue);
    expect(GithubReleaseService.isNewer('1.0.0', '0.9.9'), isTrue);
    expect(GithubReleaseService.isNewer('0.2.0', '0.2.0'), isFalse);
    expect(GithubReleaseService.isNewer('0.1.9', '0.2.0'), isFalse);
  });

  test('prefers the ABI-specific APK', () {
    final assets = [
      {'name': 'prova-social-android.apk', 'browser_download_url': 'universal'},
      {'name': 'app-arm64-v8a-release.apk', 'browser_download_url': 'arm64'},
      {'name': 'app-x86_64-release.apk', 'browser_download_url': 'x64'},
    ];

    expect(
      GithubReleaseService.selectApkAsset(
        assets,
        abi: 'arm64-v8a',
      )?['browser_download_url'],
      'arm64',
    );
    expect(
      GithubReleaseService.selectApkAsset(
        assets,
        abi: 'x86_64',
      )?['browser_download_url'],
      'x64',
    );
    expect(
      GithubReleaseService.selectApkAsset([
        {'name': 'app-arm64-v8a-release.apk'},
      ], abi: 'x86_64'),
      isNull,
    );
  });

  test('new split releases do not fall back to a universal APK', () {
    final assets = [
      {'name': 'prova-social-android.apk', 'browser_download_url': 'universal'},
      {'name': 'app-arm64-v8a-release.apk', 'browser_download_url': 'arm64'},
    ];

    expect(GithubReleaseService.selectApkAsset(assets, abi: null), isNull);
    expect(GithubReleaseService.selectApkAsset(assets, abi: 'unknown'), isNull);
  });

  test('legacy releases keep the universal APK fallback', () {
    final assets = [
      {'name': 'prova-social-android.apk', 'browser_download_url': 'universal'},
    ];

    for (final abi in [null, 'unknown', 'arm64-v8a']) {
      expect(
        GithubReleaseService.selectApkAsset(
          assets,
          abi: abi,
        )?['browser_download_url'],
        'universal',
      );
    }
  });

  test('aceita link de release e download do repositório oficial', () {
    for (final url in [
      'https://github.com/NAGCODE-Dev/Prova-Social/releases/tag/v1.2.3',
      'https://github.com/NAGCODE-Dev/Prova-Social/releases/download/v1.2.3/app-arm64-v8a-release.apk',
    ]) {
      expect(
        GithubReleaseService.isTrustedReleaseUri(Uri.parse(url)),
        isTrue,
        reason: url,
      );
    }
  });

  test('recusa link de release fora da allowlist', () {
    for (final url in [
      'https://evil.example/NAGCODE-Dev/Prova-Social/releases/tag/v1.2.3',
      'https://github.com/atacante/Prova-Social/releases/tag/v1.2.3',
      'https://github.com/NAGCODE-Dev/Prova-Social',
      'http://github.com/NAGCODE-Dev/Prova-Social/releases/tag/v1.2.3',
      'https://user@github.com/NAGCODE-Dev/Prova-Social/releases/tag/v1.2.3',
      'https://github.com:8443/NAGCODE-Dev/Prova-Social/releases/tag/v1.2.3',
      'provasocial://github.com/NAGCODE-Dev/Prova-Social/releases/tag/v1.2.3',
      '/NAGCODE-Dev/Prova-Social/releases/tag/v1.2.3',
    ]) {
      expect(
        GithubReleaseService.isTrustedReleaseUri(Uri.parse(url)),
        isFalse,
        reason: url,
      );
    }
  });
}
