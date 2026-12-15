import 'package:flutter_test/flutter_test.dart';
import 'package:prova_social/core/navigation/share_link_service.dart';

void main() {
  const examId = '6a9212b2-9d58-83ea-aaf0-31857216bc8c';
  const questionStableId = 'questa-eh-uma-questao-de-exemplo';

  test('builds and parses exam and question URLs with stable_id', () {
    final examUrl = ShareLinkService.exam(examId);
    final questionUrl = ShareLinkService.question(examId, questionStableId);

    expect(examUrl.toString(), 'https://prova-social.pages.dev/provas/$examId');
    expect(ShareLinkService.parse(examUrl.path)?.examId, examId);
    final question = ShareLinkService.parse(questionUrl.path)!;
    expect(question.examId, examId);
    expect(question.questionStableId, questionStableId);
  });

  test('questionLink recusa stableId ausente em vez de gerar link morto', () {
    expect(ShareLinkService.questionLink(examId, null), isNull);
    expect(ShareLinkService.questionLink(examId, ''), isNull);
    expect(
      ShareLinkService.questionLink(examId, questionStableId)?.toString(),
      contains('/questao/$questionStableId'),
    );
  });

  test('questionLink valida o formato que parse aceita', () {
    const uuid = '1a9212b2-9d58-83ea-aaf0-31857216bc8c';
    expect(ShareLinkService.questionLink(examId, uuid), isNull);
    expect(ShareLinkService.questionLink(examId, 'MAIUSCULA'), isNull);
    expect(ShareLinkService.questionLink(examId, 'com espaco'), isNull);
    expect(ShareLinkService.questionLink(examId, 'slug-valido-1'), isNotNull);
  });

  test('rejects unknown routes and malformed identifiers', () {
    expect(ShareLinkService.parse('/outro/$examId'), isNull);
    expect(ShareLinkService.parse('/provas/../../secrets'), isNull);
    expect(
      ShareLinkService.parse('/provas/$examId/questao/invalid_id!'),
      isNull,
    );
    expect(
      ShareLinkService.parse('/provas/not-a-uuid/questao/$questionStableId'),
      isNull,
    );
  });

  test('parses legacy UUID question URLs as null (migration path)', () {
    // URLs antigas com UUID devem retornar null para não quebrar links existentes
    // que serão redirecionados no frontend
    const legacyQuestionUrl =
        '/provas/$examId/questao/1a9212b2-9d58-83ea-aaf0-31857216bc8c';
    expect(ShareLinkService.parse(legacyQuestionUrl), isNull);
  });

  test('aceita rota interna path-only e HTTPS do host oficial', () {
    expect(ShareLinkService.parse('/provas/$examId')?.examId, examId);
    expect(
      ShareLinkService.parse('https://prova-social.pages.dev/provas/$examId')
          ?.examId,
      examId,
    );
  });

  test('rejeita links forjados por host, scheme, userinfo e porta', () {
    const forged = <String>[
      'https://evil.example/provas/$examId',
      'http://prova-social.pages.dev/provas/$examId',
      'provasocial://login-callback/provas/$examId',
      'provasocial://prova-social.pages.dev/provas/$examId',
      'provasocial:/provas/$examId',
      'https://user@prova-social.pages.dev/provas/$examId',
      'https://prova-social.pages.dev:8443/provas/$examId',
      '//prova-social.pages.dev/provas/$examId',
    ];
    for (final route in forged) {
      expect(ShareLinkService.parse(route), isNull, reason: route);
    }
  });
}
