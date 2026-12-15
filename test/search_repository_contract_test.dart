import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:prova_social/core/backend/search_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Contrato entre `public.search_exams` e a leitura feita pelo app.
///
/// O teste SQL (`supabase/tests/search_exams.sql`) garante os nomes e tipos das
/// colunas no Postgres. Aqui a verificação é do outro lado: o mesmo formato
/// precisa ser consumido por [SupabaseSearchRepository] sem `.as` quebrado.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final requests = <http.Request>[];

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.test',
      publishableKey: 'public-key',
      httpClient: MockClient((request) async {
        requests.add(request);
        if (request.url.path.endsWith('/rest/v1/rpc/search_exams')) {
          return http.Response(
            jsonEncode(const [
              {
                'id': '11111111-1111-4111-8111-111111111111',
                'title': 'ENEM 2024 — Matemática',
                'description': 'Prova revisada e publicada pela comunidade.',
                'category': 'ENEM',
                'source_name': 'INEP',
                'source_type': 'official',
                'year': 2024,
                'board': null,
                'institution': null,
                'instance': null,
                'duration_minutes': 180,
                'attempts_count': 12,
                'created_at': '2026-12-15T03:00:00.000Z',
                'author_display_name': 'Autora da busca',
                'rank': 0.75,
              },
            ]),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }
        return http.Response('{}', 200, request: request);
      }),
      authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
    );
  });

  tearDownAll(() => Supabase.instance.dispose());

  test(
    'lê o contrato de search_exams e envia os parâmetros esperados',
    () async {
      final repository = SupabaseSearchRepository(
        client: Supabase.instance.client,
      );

      final results = await repository.searchExams(
        query: 'matemática',
        year: 2024,
        limit: 10,
        offset: 5,
      );

      expect(results, hasLength(1));
      final row = results.single;
      expect(row.id, '11111111-1111-4111-8111-111111111111');
      expect(row.title, 'ENEM 2024 — Matemática');
      expect(row.category, 'ENEM');
      expect(row.sourceName, 'INEP');
      expect(row.sourceType, 'official');
      expect(row.year, 2024);
      expect(row.durationMinutes, 180);
      expect(row.attemptsCount, 12);
      expect(row.authorDisplayName, 'Autora da busca');
      expect(row.rank, 0.75);
      expect(row.createdAt, DateTime.utc(2026, 12, 15, 3));

      final body = jsonDecode(requests.last.body) as Map<String, dynamic>;
      expect(body['p_query'], 'matemática');
      expect(body['p_year'], 2024);
      expect(body['p_limit'], 10);
      expect(body['p_offset'], 5);
    },
  );
}
