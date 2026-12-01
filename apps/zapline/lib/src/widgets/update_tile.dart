import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_state.dart';
import '../l10n.dart';
import '../theme.dart';
import '../updates.dart';
import 'settings_widgets.dart';

/// Installs the update where Zapline installs updates itself, opens the
/// release page elsewhere, and says what happened.
Future<void> startUpdate(BuildContext context, AppState state) async {
  final update = state.update;
  if (update == null) return;
  if (!state.installsUpdates) {
    await launchUrl(update.page, mode: LaunchMode.externalApplication);
    return;
  }
  final l = context.l10n;
  final messenger = ScaffoldMessenger.maybeOf(context);
  void snack(String text) => messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
  try {
    switch (await state.installUpdate()) {
      case UpdateInstall.permission:
        snack(l.updateAllowInstall);
      case UpdateInstall.silent:
        snack(l.updateInstalling);
      case UpdateInstall.confirm:
        break;
    }
  } catch (e) {
    snack(l.updateFailed('$e'));
  }
}

/// "New version" in Settings: shows the download while it runs.
class UpdateTile extends StatelessWidget {
  const UpdateTile({super.key, required this.state, required this.update});

  final AppState state;
  final AppUpdate update;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return ValueListenableBuilder<double?>(
      valueListenable: state.updateProgress,
      builder: (context, done, _) => SettingsTile(
        leading: done == null
            ? const Icon(
                Icons.system_update_rounded,
                color: ZaplineColors.accent,
              )
            : SizedBox.square(
                dimension: 24,
                child: CircularProgressIndicator(
                  value: done == 0 ? null : done,
                  strokeWidth: 3,
                  color: ZaplineColors.accent,
                ),
              ),
        title: l.updateAvailable(update.version),
        subtitle: done != null
            ? l.updateDownloading((done * 100).round())
            : !state.installsUpdates
            ? l.updateHintDesktop
            : state.updateFile != null
            ? l.updateHintReady
            : l.updateHint,
        value: done != null
            ? null
            : state.installsUpdates
            ? l.updateInstall
            : l.updateNow,
        accent: true,
        chevron: false,
        // A tap while downloading installs as soon as the package is in.
        onTap: () => startUpdate(context, state),
      ),
    );
  }
}
