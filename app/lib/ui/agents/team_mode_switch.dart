import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../feel/feel.dart';
import '../../l10n/l10n.dart';
import '../../state/agents_state.dart';
import '../../state/connection_state.dart';
import '../../state/sessions_state.dart';
import '../common/app_dialog.dart';
import '../common/app_sheet.dart' show SheetGroup;
import '../common/brief_notice.dart';
import '../common/list_page_row.dart';
import '../theme/app_icons.dart';

/// Whether the root conversation uses the Host's built-in Agent Teams mode.
///
/// It lives in the model sheet, as in DSH's root model menu. Only a root whose
/// `agentTeam` projection exists sees it; the switch reads the saved projection
/// instead of flipping optimistically. Turning it off mid-conversation asks
/// first, then both the session mode and the default for new conversations are
/// saved independently.
class TeamModeSwitch extends ConsumerStatefulWidget {
  const TeamModeSwitch({super.key, required this.sessionId});

  /// The root conversation this sheet was opened for.
  final String sessionId;

  @override
  ConsumerState<TeamModeSwitch> createState() => _TeamModeSwitchState();
}

class _TeamModeSwitchState extends ConsumerState<TeamModeSwitch> {
  bool _saving = false;

  Future<void> _toggle(bool enabled) async {
    if (_saving) return;
    final client = ref.read(activeConnectionProvider).value?.client;
    if (client == null) return;
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.maybeOf(context);
    Feel.tick();
    setState(() => _saving = true);
    try {
      if (!enabled) {
        final used = await teamModeHasModelRequest(client, widget.sessionId);
        if (!mounted) return;
        if (used == null) {
          messenger?.showBriefNotice(l10n.botsTeamModeFailed);
          return;
        }
        if (used) {
          final confirmed = await showAppDialog<bool>(
            context: context,
            builder: (dialog) => AlertDialog(
              title: Text(l10n.botsTeamModeDisableTitle),
              content: Text(l10n.botsTeamModeDisableBody),
              actions: [
                TextButton(onPressed: () => Navigator.of(dialog).pop(false), child: Text(l10n.commonCancel)),
                FilledButton(onPressed: () => Navigator.of(dialog).pop(true), child: Text(l10n.commonConfirm)),
              ],
            ),
          );
          if (!mounted || confirmed != true) return;
        }
      }
      if (!await setTeamMode(client, widget.sessionId, enabled: enabled)) {
        if (mounted) messenger?.showBriefNotice(l10n.botsTeamModeUnsupported);
        return;
      }
      if (mounted) {
        await ref.read(teamProvider(widget.sessionId).notifier).refresh();
        unawaited(ref.read(sessionsProvider.notifier).refresh());
      }
      // The sheet may close while the Host is saving; the session mode already
      // changed, so remember its default even then.
      final defaultSaved = await saveTeamModeDefault(client, enabled);
      if (!mounted) return;
      if (!defaultSaved) {
        messenger?.showBriefNotice(l10n.botsTeamModeDefaultFailed);
      } else if (!enabled) {
        messenger?.showBriefNotice(l10n.botsTeamModeOffDone);
      } else {
        Feel.moment(Haptic.success);
      }
    } catch (_) {
      if (mounted) messenger?.showBriefNotice(l10n.botsTeamModeFailed);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sessions = ref.watch(hostSessionsProvider);
    final summary = sessions[widget.sessionId];
    if (ref.watch(activeConnectionProvider).value == null ||
        summary?.isSubagent == true ||
        summary?.parentSessionId != null ||
        ref.watch(subagentParentProvider(widget.sessionId)) != null) {
      return const SizedBox.shrink();
    }
    final team = ref.watch(teamProvider(widget.sessionId)).value;
    final enabled = team?.enabled;
    if (enabled == null) return const SizedBox.shrink();
    final l10n = context.l10n;
    void toggle() => unawaited(_toggle(!enabled));
    return SheetGroup(
      children: [
        ListPageRow(
          key: const ValueKey('team-mode-row'),
          icon: AppIcons.team,
          title: l10n.botsTeamModeSwitch,
          subtitle: l10n.botsTeamModeHint,
          subtitleMaxLines: 2,
          trailing: Switch.adaptive(
            key: const ValueKey('team-mode-switch'),
            value: enabled,
            onChanged: _saving ? null : (value) => unawaited(_toggle(value)),
          ),
          onTap: _saving ? null : toggle,
        ),
      ],
    );
  }
}
