import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'supabase_config.dart';
import 'user_data_export.dart';

class AuthRepository {
  AuthRepository({SupabaseClient? client})
    : _client = client ?? Supabase.instance.client;

  final SupabaseClient _client;

  User? get currentUser => _client.auth.currentUser;
  Stream<AuthState> get changes => _client.auth.onAuthStateChange;

  String get _redirectTo =>
      kIsWeb ? SupabaseConfig.webAuthCallback : 'provasocial://login-callback';

  Future<AuthResponse> signUp({
    required String email,
    required String password,
    required String displayName,
  }) => _client.auth.signUp(
    email: email.trim(),
    password: password,
    data: {'display_name': displayName.trim()},
    emailRedirectTo: _redirectTo,
  );

  Future<AuthResponse> signIn({
    required String email,
    required String password,
  }) =>
      _client.auth.signInWithPassword(email: email.trim(), password: password);

  Future<bool> signInWithGoogle() => _client.auth.signInWithOAuth(
    OAuthProvider.google,
    redirectTo: _redirectTo,
    authScreenLaunchMode: kIsWeb
        ? LaunchMode.platformDefault
        : LaunchMode.externalApplication,
  );

  Future<void> sendPasswordReset(String email) =>
      _client.auth.resetPasswordForEmail(email.trim(), redirectTo: _redirectTo);

  Future<void> updatePassword(String password) async {
    await _client.auth.updateUser(UserAttributes(password: password));
  }

  Future<void> resendSignupConfirmation(String email) async {
    await _client.auth.resend(
      type: OtpType.signup,
      email: email.trim(),
      emailRedirectTo: _redirectTo,
    );
  }

  Future<void> signOut() => _client.auth.signOut();

  /// Exclui a conta e os dados do servidor via Edge Function
  /// `delete-account` (a service role nunca chega ao cliente) e encerra a
  /// sessão local. Lança em caso de falha — nada é apagado localmente antes
  /// da confirmação do servidor.
  Future<void> deleteAccount() async {
    await _client.functions.invoke('delete-account', body: <String, dynamic>{});
    await _client.auth.signOut();
  }

  /// Exporta os dados mantidos no servidor via Edge Function
  /// `export-user-data`, autenticada pelo JWT da própria pessoa. O servidor
  /// devolve só dados da conta e limita a 1 exportação por hora.
  Future<Map<String, dynamic>> exportAccountData() async {
    final response = await _client.functions.invoke(
      'export-user-data',
      method: HttpMethod.get,
    );
    return decodeAccountExport(response.data);
  }
}
