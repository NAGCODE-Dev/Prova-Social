import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prova_social/core/update/github_release_service.dart';
import 'package:prova_social/core/update/update_gate.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _ReleaseService extends GithubReleaseService {
  _ReleaseService(this.release);

  final ReleaseInfo? release;
  int calls = 0;

  @override
  Future<ReleaseInfo?> findUpdate() async {
    calls++;
    return release;
  }
}

final _release = ReleaseInfo(
  version: '9.9.9',
  name: 'Prova Social 9.9.9',
  notes: '',
  downloadUrl: Uri.parse(
    'https://github.com/NAGCODE-Dev/Prova-Social/releases/download/v9.9.9/app-arm64-v8a-release.apk',
  ),
  releaseUrl: Uri.parse(
    'https://github.com/NAGCODE-Dev/Prova-Social/releases/tag/v9.9.9',
  ),
);

Future<void> _onAndroid(Future<void> Function() body) async {
  debugDefaultTargetPlatformOverride = TargetPlatform.android;
  try {
    await body();
  } finally {
    debugDefaultTargetPlatformOverride = null;
  }
}

Future<void> _pumpGate(WidgetTester tester, _ReleaseService service) =>
    tester.pumpWidget(
      MaterialApp(
        home: UpdateGate(
          releaseService: service,
          child: const Scaffold(body: Text('Pronto')),
        ),
      ),
    );

void main() {
  testWidgets('onboarding incomplete skips the update check', (tester) async {
    await _onAndroid(() async {
      SharedPreferences.setMockInitialValues({'onboarding_complete': false});
      final service = _ReleaseService(_release);

      await _pumpGate(tester, service);
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();

      expect(service.calls, 0);
      expect(find.byType(MaterialBanner), findsNothing);
    });
  });

  testWidgets('missing onboarding state skips the update check', (
    tester,
  ) async {
    await _onAndroid(() async {
      SharedPreferences.setMockInitialValues({});
      final service = _ReleaseService(_release);

      await _pumpGate(tester, service);
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();

      expect(service.calls, 0);
      expect(find.byType(MaterialBanner), findsNothing);
    });
  });

  testWidgets('completed onboarding shows a non-blocking banner after delay', (
    tester,
  ) async {
    await _onAndroid(() async {
      SharedPreferences.setMockInitialValues({'onboarding_complete': true});
      final service = _ReleaseService(_release);

      await _pumpGate(tester, service);
      await tester.pump(const Duration(milliseconds: 1000));
      expect(service.calls, 0);

      await tester.pump(const Duration(milliseconds: 700));
      await tester.pumpAndSettle();

      expect(service.calls, 1);
      expect(find.byType(MaterialBanner), findsOneWidget);
      expect(
        find.textContaining('A versão 9.9.9 do Prova Social'),
        findsOneWidget,
      );
      expect(find.text('Agora não'), findsOneWidget);
      expect(find.text('Baixar'), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Pronto'), findsOneWidget);

      await tester.tap(find.text('Agora não'));
      await tester.pumpAndSettle();

      expect(find.byType(MaterialBanner), findsNothing);
    });
  });

  testWidgets('release com link fora da allowlist não mostra banner', (
    tester,
  ) async {
    await _onAndroid(() async {
      SharedPreferences.setMockInitialValues({'onboarding_complete': true});
      final service = _ReleaseService(
        ReleaseInfo(
          version: '9.9.9',
          name: 'Prova Social 9.9.9',
          notes: '',
          downloadUrl: Uri.parse('https://evil.example/app.apk'),
          releaseUrl: Uri.parse('https://evil.example/release'),
        ),
      );

      await _pumpGate(tester, service);
      await tester.pump(const Duration(milliseconds: 1700));
      await tester.pumpAndSettle();

      expect(service.calls, 1);
      expect(find.byType(MaterialBanner), findsNothing);
    });
  });
}
