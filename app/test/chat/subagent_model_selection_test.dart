// A subagent child is owned by subagent routing. Model changes from its chat
// must use subagents/selectModelByUser; a normal session keeps session/selectModel.
import 'dart:io';

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/session_sync_host.dart';

const _fast = ModelSelection(provider: 'review', model: 'fast');
const _strong = ModelSelection(provider: 'review', model: 'strong', reasoningEffort: 'high');

Map<String, Object?> _error(String code) => {
  'ok': false,
  'error': {
    'code': code,
    'message': code,
    'details': {'childSessionId': 'S'},
  },
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> scenario(
    Future<void> Function(SyncHarness h) run, {
    SubagentMode mode = SubagentMode.continuable,
  }) => HttpOverrides.runWithHttpOverrides(() async {
    final h = await SyncHarness.start();
    h.client.routeSubagent(SubagentAddress(parentSessionId: 'P', childSessionId: 'S', mode: mode));
    try {
      await run(h);
    } finally {
      await h.close();
    }
  }, RealSyncHttp());

  test(
    'a subagent chat sends selectModelByUser and keeps the confirmed receipt',
    () => scenario((h) async {
      Map<String, Object?>? sent;
      h.host.handlers['subagents/selectModelByUser'] = (args) {
        sent = (args['request']! as Map).cast<String, Object?>();
        return {
          'ok': true,
          'value': {
            'selected': {
              'provider': 'review',
              'model': 'accepted-${sent!['model']}',
              'reasoningEffort': sent!['reasoningEffort'],
            },
          },
        };
      };
      expect(await h.chat.setModel(_strong), isTrue);
      expect(sent, {
        'childSessionId': 'S',
        'provider': 'review',
        'model': 'strong',
        'reasoningEffort': 'high',
      });
      expect(h.state.model!.toJson(), {
        'provider': 'review',
        'model': 'accepted-strong',
        'reasoningEffort': 'high',
      });
      expect(h.state.error, isNull);
      expect(h.state.defaultModelSaveFailed, isFalse);
      expect(h.methods, ['subagents/selectModelByUser']);
    }),
  );

  test(
    'a definite subagent refusal restores the previous model and explains why',
    () => scenario((h) async {
      var fail = false;
      h.host.handlers['subagents/selectModelByUser'] = (args) {
        if (fail) return _error('subagent/model-unavailable');
        return {
          'ok': true,
          'value': {
            'selected': {'provider': 'review', 'model': 'current'},
          },
        };
      };
      expect(await h.chat.setModel(_fast), isTrue);
      expect(h.state.model!.model, 'current');
      fail = true;
      expect(await h.chat.setModel(_strong), isFalse);
      expect(h.state.model!.model, 'current');
      expect(h.state.error, appL10n.stateActionReason(appL10n.stateChatModelSwitchFailed, appL10n.stateChatModelUnavailable));
      expect(h.methods, ['subagents/selectModelByUser', 'subagents/selectModelByUser']);
    }),
  );

  test(
    'an unconfirmed subagent choice stays visible and is never blindly rolled back',
    () => scenario((h) async {
      h.host.handlers['subagents/selectModelByUser'] = (_) => _error('subagent/model-selection-unconfirmed');
      expect(await h.chat.setModel(_strong), isFalse);
      expect(h.state.model!.toJson(), _strong.toJson());
      expect(
        h.state.error,
        appL10n.stateActionReason(appL10n.stateChatModelSwitchFailed, appL10n.stateChatSubagentModelUnconfirmed),
      );
      expect(h.methods, ['subagents/selectModelByUser']);
    }),
  );

  test(
    'a one-shot child is read-only and makes no model RPC',
    () => scenario(
      (h) async {
        expect(await h.chat.setModel(_fast), isFalse);
        // Let the harness's background projection read finish before teardown.
        await Future<void>.delayed(const Duration(milliseconds: 150));
        expect(h.state.model, isNull);
        expect(
          h.state.error,
          appL10n.stateActionReason(appL10n.stateChatModelSwitchFailed, appL10n.stateChatSubagentModelReadOnly),
        );
        expect(h.methods, isEmpty);
      },
      mode: SubagentMode.oneShot,
    ),
  );
}
