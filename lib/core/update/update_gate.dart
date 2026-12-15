import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'github_release_service.dart';

class UpdateGate extends StatefulWidget {
  const UpdateGate({
    required this.child,
    this.releaseService = const GithubReleaseService(),
    super.key,
  });

  final Widget child;
  final GithubReleaseService releaseService;

  @override
  State<UpdateGate> createState() => _UpdateGateState();
}

class _UpdateGateState extends State<UpdateGate> {
  static const _firstFrameDelay = Duration(milliseconds: 1500);

  bool checked = false;
  Timer? _delayTimer;

  @override
  void dispose() {
    _delayTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!checked &&
        !kIsWeb &&
        defaultTargetPlatform == TargetPlatform.android) {
      checked = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _scheduleCheck());
    }
  }

  Future<void> _scheduleCheck() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      if (!mounted || preferences.getBool('onboarding_complete') != true) {
        return;
      }
      // Não competir com a primeira pintura nem com o onboarding.
      _delayTimer = Timer(_firstFrameDelay, _findUpdate);
    } catch (error, stackTrace) {
      debugPrint('[UPDATE_CHECK] ignorada: ${error.runtimeType}');
      debugPrint('[UPDATE_CHECK] stack: $stackTrace');
      // Atualizações nunca devem impedir a abertura do aplicativo.
    }
  }

  Future<void> _findUpdate() async {
    try {
      final release = await widget.releaseService.findUpdate();
      if (release == null || !mounted) return;
      if (!GithubReleaseService.isTrustedReleaseUri(release.downloadUrl)) {
        debugPrint('[UPDATE_CHECK] download fora da allowlist');
        return;
      }
      _showBanner(release);
    } catch (error, stackTrace) {
      debugPrint('[UPDATE_CHECK] ignorada: ${error.runtimeType}');
      debugPrint('[UPDATE_CHECK] stack: $stackTrace');
      // Atualizações nunca devem impedir a abertura do aplicativo.
    }
  }

  void _showBanner(ReleaseInfo release) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger.showMaterialBanner(
      MaterialBanner(
        content: Text(
          'A versão ${release.version} do Prova Social já pode ser instalada.',
        ),
        leading: const Icon(Icons.download_rounded),
        actions: [
          TextButton(
            onPressed: messenger.hideCurrentMaterialBanner,
            child: const Text('Agora não'),
          ),
          TextButton(
            onPressed: () async {
              messenger.hideCurrentMaterialBanner();
              try {
                await launchUrl(
                  release.downloadUrl,
                  mode: LaunchMode.externalApplication,
                );
              } catch (error, stackTrace) {
                debugPrint('[UPDATE_DOWNLOAD] ignorada: ${error.runtimeType}');
                debugPrint('[UPDATE_DOWNLOAD] stack: $stackTrace');
              }
            },
            child: const Text('Baixar'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
