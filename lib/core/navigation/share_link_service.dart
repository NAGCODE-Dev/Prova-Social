class ShareLinkDestination {
  const ShareLinkDestination({required this.examId, this.questionStableId});

  final String examId;
  final String? questionStableId;
}

class ShareLinkService {
  static const host = 'prova-social.pages.dev';

  static Uri exam(String examId) => Uri.https(host, '/provas/$examId');

  static Uri question(String examId, String questionStableId) =>
      Uri.https(host, '/provas/$examId/questao/$questionStableId');

  /// Link público de questão só existe com stable_id: usar o UUID da
  /// questão produz URL que [parse] rejeita (legado) — um link morto
  /// copiado comemorando sucesso. Retorna null nesse caso.
  static Uri? questionLink(String examId, String? questionStableId) {
    final stableId = questionStableId?.trim() ?? '';
    if (!_isValidStableId(stableId)) return null;
    return question(examId, stableId);
  }

  /// Aceita somente rotas internas path-only (`/provas/...`, usadas por
  /// `onGenerateRoute`/`initialRoute`) e links públicos HTTPS do host oficial.
  /// Qualquer outro host ou custom scheme — inclusive `provasocial://`, que é
  /// exclusivo do callback de autenticação — é rejeitado.
  static bool _isAllowedUri(Uri uri) {
    final isInternalPath =
        uri.scheme.isEmpty && uri.host.isEmpty && uri.userInfo.isEmpty;
    if (isInternalPath) return uri.path.startsWith('/');
    return uri.scheme == 'https' &&
        uri.host == host &&
        uri.userInfo.isEmpty &&
        uri.port == 443;
  }

  static ShareLinkDestination? parse(String? route) {
    if (route == null || route.isEmpty) return null;
    final uri = Uri.tryParse(route);
    if (uri == null || !_isAllowedUri(uri)) return null;
    final segments = uri.pathSegments;
    if (segments.length < 2 || segments.first != 'provas') return null;
    final examId = segments[1];
    if (!_isUuid(examId)) return null;
    if (segments.length == 2) return ShareLinkDestination(examId: examId);
    if (segments.length == 4 &&
        segments[2] == 'questao' &&
        _isValidStableId(segments[3])) {
      return ShareLinkDestination(
        examId: examId,
        questionStableId: segments[3],
      );
    }
    return null;
  }

  static bool _isUuid(String value) => RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
  ).hasMatch(value);

  static bool _isValidStableId(String value) {
    // UUIDs não são stable_ids válidos; stable_id segue slug lowercase
    if (_isUuid(value)) return false;
    return RegExp(r'^[a-z0-9]+(?:-[a-z0-9]+)*$').hasMatch(value);
  }
}
