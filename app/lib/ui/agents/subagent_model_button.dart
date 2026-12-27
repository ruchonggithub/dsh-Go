import 'dart:async';

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../state/agents_state.dart';
import '../../state/chat_error_text.dart';
import '../../state/connection_state.dart';
import '../../state/models_state.dart';
import '../../state/sessions_state.dart';
import '../chat/model_sheet.dart' show effortLabel, modelShortName, showModelSheet;
import '../theme/app_icons.dart';

/// A child's model under its lineage row. It is read-only for one-shot or
/// external children; a continuable child opens the normal model picker and
/// receives the choice through its subagent route.
class SubagentModelButton extends ConsumerStatefulWidget {
  const SubagentModelButton({super.key, required this.node});

  final SubagentNode node;

  @override
  ConsumerState<SubagentModelButton> createState() => _SubagentModelButtonState();
}

class _SubagentModelButtonState extends ConsumerState<SubagentModelButton> {
  ModelSelection? _shown;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _shown = widget.node.model;
  }

  @override
  void didUpdateWidget(covariant SubagentModelButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.node.id != widget.node.id || oldWidget.node.model != widget.node.model) {
      _shown = widget.node.model;
    }
  }

  bool get _selectable => widget.node.mode == SubagentMode.continuable;

  Future<void> _pick() async {
    if (!_selectable || _saving) return;
    final client = ref.read(activeConnectionProvider).value?.client;
    if (client == null) return;
    final generation = client.mux.generation;
    final scope = ref.read(modelSelectionScopeProvider);
    final node = widget.node;
    showModelSheet(
      context,
      current: _shown,
      onSelected: (selection) {
        if (!mounted || _saving) return;
        final active = ref.read(activeConnectionProvider).value?.client;
        if (!identical(active, client) ||
            !identical(client.mux.generation, generation) ||
            !identical(ref.read(modelSelectionScopeProvider), scope)) {
          return;
        }
        unawaited(_save(client, node, selection));
      },
    );
  }

  Future<void> _save(DshClient client, SubagentNode node, ModelSelection selection) async {
    if (!mounted || _saving) return;
    setState(() => _saving = true);
    try {
      final selected = await client.selectSubagentModel(
        node.address,
        provider: selection.provider,
        model: selection.model,
        reasoningEffort: selection.reasoningEffort,
      );
      if (!mounted) return;
      setState(() => _shown = selected);
      ref.read(sessionsProvider.notifier).refresh().ignore();
    } catch (error) {
      if (!mounted) return;
      // The attempt may already be live; reread the authoritative projection
      // instead of claiming the old model is still in use.
      if (error is DshRemoteException && error.code == 'subagent/model-selection-unconfirmed') {
        ref.read(sessionsProvider.notifier).refresh().ignore();
      }
      final failure = chatError(error, action: appL10n.stateChatModelSwitchFailed);
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(failure.text)));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final model = _shown;
    if (model == null) return const SizedBox.shrink();
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final catalog = ref.watch(currentModelCatalogProvider);
    final name = modelShortName(model, catalog);
    final effort = model.reasoningEffort;
    final label = effort == null ? name : '$name · ${effortLabel(effort)}';
    final content = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: ShapeDecoration(
        color: theme.colorScheme.onSurface.withValues(alpha: 0.06),
        shape: const StadiumBorder(),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(AppIcons.model, size: 13, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                fontSize: 12,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          if (_saving) ...[
            const SizedBox(width: 5),
            const SizedBox.square(dimension: 11, child: CircularProgressIndicator(strokeWidth: 1.5)),
          ] else if (_selectable) ...[
            const SizedBox(width: 1),
            Icon(Icons.expand_more, size: 15, color: theme.colorScheme.onSurfaceVariant),
          ],
        ],
      ),
    );
    return Semantics(
      button: _selectable,
      enabled: _selectable ? !_saving : null,
      label: l10n.viewModelLabel(label),
      excludeSemantics: true,
      child: _selectable
          ? InkWell(
              key: ValueKey('subagent-model-${widget.node.id}'),
              borderRadius: BorderRadius.circular(999),
              onTap: _saving ? null : _pick,
              child: content,
            )
          : content,
    );
  }
}
