import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:prova_social/core/backend/user_data_export.dart';
import 'package:prova_social/core/theme/app_theme.dart';
import 'package:prova_social/features/home/privacy_data_page.dart';
import 'package:prova_social/features/home/profile_page.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Widget _profile() => ProfilePage(
  onSaved: () {},
  onOffline: () {},
  onSync: () {},
  onSignIn: () {},
  onSignOut: () async {},
  signingOut: false,
  onPrivacy: () {},
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.test',
      publishableKey: 'public-key',
      httpClient: MockClient(
        (request) async => http.Response('{}', 200, request: request),
      ),
      authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
    );
  });

  setUp(() async {
    await Supabase.instance.client.auth.signOut();
    SharedPreferences.setMockInitialValues({});
  });

  tearDownAll(() => Supabase.instance.dispose());

  group('buildLocalUserDataExport', () {
    test('packages local sources with an honest local scope marker', () async {
      final data = await buildLocalUserDataExport(
        loadExams: () async => <Map<String, dynamic>>[
          {'id': 'exam-1', 'title': 'Prova Exemplo'},
        ],
        loadAttempts: () async => <String, dynamic>{
          'pending': <dynamic>[],
          'completed': <String, dynamic>{},
        },
        loadSettings: () async => <String, dynamic>{
          'limit': 'none',
          'totalMinutes': 60,
          'questionSeconds': 90,
          'timerVisible': false,
        },
      );

      expect(data['app'], 'Prova Social');
      expect(data['schemaVersion'], 1);
      expect(data['scope'], 'local');
      expect(data['localExams'], isA<List>());
      expect((data['localExams'] as List).single, isA<Map>());
      expect(data['attempts'], isA<Map>());
      expect(data['focusTimerSettings'], isA<Map>());
      expect(DateTime.tryParse(data['exportedAt'] as String), isNotNull);

      final encoded = encodeUserDataExport(data);
      expect(jsonDecode(encoded), isA<Map<String, dynamic>>());
    });
  });

  group('decodeAccountExport', () {
    test('aceita mapa decodificado e JSON cru', () {
      expect(decodeAccountExport({'scope': 'account'}), {'scope': 'account'});
      expect(decodeAccountExport('{"scope":"account"}'), {'scope': 'account'});
    });

    test('recusa resposta vazia ou em formato inesperado', () {
      expect(() => decodeAccountExport(null), throwsFormatException);
      expect(() => decodeAccountExport(''), throwsFormatException);
      expect(() => decodeAccountExport('[]'), throwsFormatException);
      expect(() => decodeAccountExport(42), throwsFormatException);
    });
  });

  group('privacy surface', () {
    testWidgets('profile exposes a privacy and data entry', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: Scaffold(body: _profile()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Configurações'));
      await tester.pumpAndSettle();
      final entry = find.text('Privacidade e seus dados');
      expect(entry, findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('privacy page states local scope and honest deletion status', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(theme: AppTheme.dark, home: const PrivacyDataPage()),
      );
      await tester.pumpAndSettle();

      expect(find.text('Exportar meus dados'), findsOneWidget);
      expect(find.text('O que fica no aparelho'), findsOneWidget);
      expect(find.text('O que fica na conta'), findsOneWidget);
      expect(find.text('Exportar dados da conta'), findsOneWidget);
      expect(find.textContaining('1 exportação por hora'), findsOneWidget);
      expect(find.text('Excluir minha conta'), findsWidgets);
      expect(find.textContaining('não pode ser desfeita'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('limite de 1 exportação por hora vira mensagem clara', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: PrivacyDataPage(
            onExportAccount: () async =>
                throw const FunctionException(status: 429),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final button = find.widgetWithText(
        OutlinedButton,
        'Exportar dados da conta',
      );
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();

      expect(
        find.textContaining('já exportou os dados nesta hora'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('exclusão pede confirmação antes de chamar o servidor', (
      tester,
    ) async {
      var calls = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: PrivacyDataPage(onDeleteAccount: () async => calls++),
        ),
      );
      await tester.pumpAndSettle();

      final button = find.widgetWithText(OutlinedButton, 'Excluir minha conta');
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.text('Excluir sua conta?'), findsOneWidget);

      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(calls, 0);

      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Excluir conta'));
      await tester.pumpAndSettle();
      expect(calls, 1);
    });
  });
}
