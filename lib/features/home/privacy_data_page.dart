import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show FunctionException;

import '../../core/backend/auth_repository.dart';
import '../../core/backend/user_data_export.dart';
import '../../core/theme/app_theme.dart';

/// Escopo do export local: apenas dados que vivem no aparelho.
const _localScopeNote =
    'Este arquivo inclui somente os dados que ficam no seu aparelho: provas '
    'baixadas, rascunhos, respostas e preferências. Dados da conta (perfil, '
    'provas salvas, assuntos seguidos e publicações) ficam no servidor e são '
    'exportados separadamente pelo botão de dados da conta.';

/// Escopo do export da conta, igual ao aprovado para a Edge Function.
const _accountScopeNote =
    'Inclui perfil, provas salvas, assuntos e fontes seguidos, tentativas e '
    'respostas, comentários, coleções, comunidades e provas que você publicou. '
    'Não inclui dados de outras pessoas, arquivos binários nem gabaritos. '
    'Limite: 1 exportação por hora.';

/// Página de direitos de dados (LGPD/GDPR): resumo honesto do que é armazenado
/// e exportação dos dados do aparelho e da conta.
class PrivacyDataPage extends StatefulWidget {
  const PrivacyDataPage({
    this.onDeleteAccount,
    this.onExportAccount,
    super.key,
  });

  /// Exclusão real da conta; em produção usa a Edge Function
  /// `delete-account`. Injetável para teste da confirmação.
  final Future<void> Function()? onDeleteAccount;

  /// Exportação dos dados do servidor; em produção usa a Edge Function
  /// `export-user-data`. Injetável para teste.
  final Future<Map<String, dynamic>> Function()? onExportAccount;

  @override
  State<PrivacyDataPage> createState() => _PrivacyDataPageState();
}

class _PrivacyDataPageState extends State<PrivacyDataPage> {
  bool _exporting = false;
  bool _exportingAccount = false;
  bool _deleting = false;

  Future<void> _deleteAccount() async {
    if (_deleting) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.warning_amber_rounded),
        title: const Text('Excluir sua conta?'),
        content: const Text(
          'Isso apaga sua conta e seus dados do servidor. '
          'Esta ação não pode ser desfeita. Exporte seus dados antes, '
          'se quiser guardá-los.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Excluir conta'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _deleting = true);
    try {
      final delete = widget.onDeleteAccount ?? AuthRepository().deleteAccount;
      await delete();
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Sua conta foi excluída.')));
      Navigator.of(context).pop();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Não foi possível excluir a conta agora. Tente novamente.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  Future<void> _export() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      final data = await buildLocalUserDataExport();
      final contents = encodeUserDataExport(data);
      final stamp = DateTime.now().toIso8601String().replaceAll(':', '-');
      final saved = await FilePicker.saveFile(
        fileName: 'prova-social-meus-dados-$stamp.json',
        bytes: utf8.encode('$contents\n'),
        mimeType: 'application/json',
        dialogTitle: 'Exportar meus dados',
        type: FileType.custom,
        allowedExtensions: const ['json'],
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            saved == null
                ? 'Exportação cancelada.'
                : 'Arquivo exportado com os dados deste aparelho.',
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Não foi possível exportar os dados. Tente novamente.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _exportAccount() async {
    if (_exportingAccount) return;
    setState(() => _exportingAccount = true);
    try {
      final export =
          widget.onExportAccount ?? AuthRepository().exportAccountData;
      final data = await export();
      final contents = encodeUserDataExport(data);
      final stamp = DateTime.now().toIso8601String().replaceAll(':', '-');
      final saved = await FilePicker.saveFile(
        fileName: 'prova-social-dados-da-conta-$stamp.json',
        bytes: utf8.encode('$contents\n'),
        mimeType: 'application/json',
        dialogTitle: 'Exportar dados da conta',
        type: FileType.custom,
        allowedExtensions: const ['json'],
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            saved == null
                ? 'Exportação cancelada.'
                : 'Arquivo exportado com os dados da sua conta.',
          ),
        ),
      );
    } on FunctionException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_accountErrorMessage(error))));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Não foi possível exportar os dados da conta. Tente novamente.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _exportingAccount = false);
    }
  }

  String _accountErrorMessage(FunctionException error) {
    switch (error.status) {
      case 401:
        return 'Entre na sua conta para exportar os dados do servidor.';
      case 413:
        return 'Sua conta tem dados demais para uma exportação só.';
      case 429:
        return 'Você já exportou os dados nesta hora. Tente novamente mais tarde.';
      case 502:
      case 503:
        return 'A exportação dos dados da conta está indisponível agora.';
    }
    return 'Não foi possível exportar os dados da conta. Tente novamente.';
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Privacidade e seus dados')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 40),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('O que fica no aparelho', style: text.headlineSmall),
                  const SizedBox(height: AppSpacing.sm),
                  const _InfoRow(
                    icon: Icons.download_rounded,
                    text: 'Provas que você baixou para estudar sem internet.',
                  ),
                  const _InfoRow(
                    icon: Icons.edit_note_rounded,
                    text: 'Rascunhos e respostas das provas em andamento.',
                  ),
                  const _InfoRow(
                    icon: Icons.tune_rounded,
                    text: 'Suas preferências, como o cronômetro do Modo Foco.',
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Text('O que fica na conta', style: text.headlineSmall),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    'Se você entrar, o perfil, as provas salvas, os assuntos '
                    'seguidos e as publicações são guardados no servidor da '
                    'conta (Supabase), protegidos por regras de acesso.',
                    style: text.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xl),
                  FilledButton.icon(
                    onPressed: _exporting ? null : _export,
                    icon: _exporting
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.ios_share_rounded),
                    label: Text(
                      _exporting ? 'Exportando...' : 'Exportar meus dados',
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    _localScopeNote,
                    style: text.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Divider(color: Theme.of(context).colorScheme.outlineVariant),
                  const SizedBox(height: AppSpacing.lg),
                  OutlinedButton.icon(
                    onPressed: _exportingAccount ? null : _exportAccount,
                    icon: _exportingAccount
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.cloud_download_rounded),
                    label: Text(
                      _exportingAccount
                          ? 'Exportando da conta...'
                          : 'Exportar dados da conta',
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    _accountScopeNote,
                    style: text.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Card(
                    elevation: 1,
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Excluir minha conta',
                            style: text.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          Text(
                            'Apaga sua conta e seus dados do servidor. '
                            'Esta ação não pode ser desfeita — exporte seus '
                            'dados antes, se quiser guardá-los.',
                            style: text.bodyMedium?.copyWith(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.md),
                          OutlinedButton.icon(
                            onPressed: _deleting ? null : _deleteAccount,
                            icon: _deleting
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.delete_outline_rounded),
                            label: Text(
                              _deleting
                                  ? 'Excluindo...'
                                  : 'Excluir minha conta',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.xs),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: Theme.of(context).colorScheme.primary),
        const SizedBox(width: 12),
        Expanded(
          child: Text(text, style: Theme.of(context).textTheme.bodyMedium),
        ),
      ],
    ),
  );
}
