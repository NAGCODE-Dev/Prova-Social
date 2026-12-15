import 'dart:convert';

import 'attempt_sync_service.dart';
import 'focus_timer_settings.dart';
import 'local_exam_store.dart';

/// Builds a JSON-serialisable snapshot of the user's on-device Prova Social data
/// for a data-rights (LGPD/GDPR access/portability) export.
///
/// The export is intentionally scoped to data that lives on the device. Data
/// held on the account backend (profile, saved exams, follows, published
/// content) is exported separately by `AuthRepository.exportAccountData` via
/// the `export-user-data` Edge Function. Callers must not present this file as
/// a full account export.
///
/// Each data source is injectable so the builder can be exercised in tests
/// without platform plugins or network access.
Future<Map<String, dynamic>> buildLocalUserDataExport({
  Future<List<Map<String, dynamic>>> Function()? loadExams,
  Future<Map<String, dynamic>> Function()? loadAttempts,
  Future<Map<String, dynamic>> Function()? loadSettings,
}) async {
  final examsLoader =
      loadExams ??
      (() async => (await LocalExamStore().load())
          .map((exam) => exam.toJson())
          .toList());
  final attemptsLoader =
      loadAttempts ?? (() async => AttemptQueueStore().exportSnapshot());
  final settingsLoader =
      loadSettings ??
      (() async {
        final settings = await FocusTimerSettings.load();
        return <String, dynamic>{
          'limit': settings.limit.name,
          'totalMinutes': settings.totalMinutes,
          'questionSeconds': settings.questionSeconds,
          'timerVisible': settings.timerVisible,
        };
      });

  return {
    'app': 'Prova Social',
    'schemaVersion': 1,
    'scope': 'local',
    'exportedAt': DateTime.now().toUtc().toIso8601String(),
    'localExams': await examsLoader(),
    'attempts': await attemptsLoader(),
    'focusTimerSettings': await settingsLoader(),
  };
}

/// Encodes [data] as pretty-printed UTF-8 JSON suitable for a `.json` file.
String encodeUserDataExport(Map<String, dynamic> data) =>
    const JsonEncoder.withIndent('  ').convert(data);

/// Normaliza a resposta da Edge Function `export-user-data` (mapa já decodificado
/// ou JSON cru) e recusa qualquer outro formato em vez de gerar arquivo vazio.
Map<String, dynamic> decodeAccountExport(Object? data) {
  if (data is Map<String, dynamic>) return data;
  if (data is String && data.isNotEmpty) {
    final decoded = jsonDecode(data);
    if (decoded is Map<String, dynamic>) return decoded;
  }
  throw const FormatException('Resposta inesperada da exportação da conta.');
}
