import 'package:dsh_app/state/agents_state.dart';
import 'package:dsh_app/state/connection_state.dart';
import 'package:dsh_app/state/plugins_state.dart';
import 'package:dsh_app/state/sessions_state.dart';
import 'package:dsh_app/ui/agents/team_mode_switch.dart';
import 'package:dsh_app/ui/chat/model_sheet.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import '../chat/support/harness.dart' show FakeSessions, testCatalog;
import '../plugins/support/fake_plugin_host.dart' show FakePluginCarrier, fakeHost;
import '../providers/support.dart' show settle;
import '../shell/golden_harness.dart' show goldenApp;
import 'support.dart';

class _Host {
  _Host({this.enabled = false, this.used = false, this.settingsOk = true, this.refuse = false, this.unsupported = false});

  bool enabled;
  bool used;
  bool settingsOk;
  bool refuse;
  bool unsupported;
  int _seq = 0;
  final carrier = FakePluginCarrier();
  final settingsWrites = <Map<String, Object?>>[];

  void install() {
    carrier.handlers['agentTeams/setEnabled'] = (args) {
      if (unsupported) {
        throw const DshRemoteException('gateway/invocation-unavailable', 'absent', {'endpoint': 'agentTeams/setEnabled'});
      }
      if (refuse) throw const DshRemoteException('gateway/internal', 'refused');
      enabled = args['enabled'] == true;
      return null;
    };
    carrier.handlers['session/projections'] = (_) {
      return {
        'asOfSeq': ++_seq,
        'values': {
          'agentTeam': {'enabled': enabled, 'tasks': <Object?>[]},
          'modelSelection': {
            if (used) 'lastUsed': {'provider': 'deepseek-official', 'model': 'deepseek-v4-pro'},
            'next': {'provider': 'deepseek-official', 'model': 'deepseek-v4-pro'},
          },
        },
      };
    };
    carrier.handlers['settings/describe'] = (_) => {
      'writable': true,
      'namespaces': [
        {'ns': 'agent-team', 'value': {'defaultEnabled': false}, 'revision': 7},
      ],
    };
    carrier.handlers['settings/mutate'] = (args) {
      if (!settingsOk) throw const DshRemoteException('settings/conflict', 'stale');
      settingsWrites.add(args);
      return {'ns': 'agent-team', 'revision': 8, 'value': {'defaultEnabled': args['ops']}};
    };
  }
}

Map<String, SessionSummary> _sessions({required bool enabled}) {
  final rows = sampleAgentSessions();
  final lead = rows[parentId]!;
  rows[parentId] = lead.copyWith(
    projections: lead.projections.withValue('agentTeam', {'enabled': enabled, 'tasks': <Object?>[]}, 12),
  );
  return rows;
}

List<Override> _overrides(_Host host, Map<String, SessionSummary> sessions) {
  final client = DshClient.withCarrier(host.carrier);
  addTearDown(client.close);
  return [
    activeConnectionProvider.overrideWithValue(AsyncData<HostConnection?>(fakeHost(client))),
    hostSessionsProvider.overrideWithValue(sessions),
    sessionsProvider.overrideWith(() => FakeSessions()),
    installedPluginsProvider.overrideWith(() => FakeInstalled(const [])),
  ];
}

Future<_Host> _pumpSwitch(
  WidgetTester tester, {
  String sessionId = parentId,
  bool enabled = false,
  bool used = false,
  bool settingsOk = true,
  bool refuse = false,
  bool unsupported = false,
  Map<String, SessionSummary>? sessions,
}) async {
  final host = _Host(
    enabled: enabled,
    used: used,
    settingsOk: settingsOk,
    refuse: refuse,
    unsupported: unsupported,
  )..install();
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(420, 900);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    goldenApp(
      home: Scaffold(body: TeamModeSwitch(sessionId: sessionId)),
      brightness: Brightness.light,
      overrides: _overrides(host, sessions ?? _sessions(enabled: enabled)),
    ),
  );
  await settle(tester);
  return host;
}

Future<void> _tapSwitch(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('team-mode-switch')));
  await settle(tester);
}

void main() {
  testWidgets('turns team members on for the root and saves the default', (tester) async {
    final host = await _pumpSwitch(tester);
    expect(find.text('使用团队成员'), findsOneWidget);
    expect(tester.widget<Switch>(find.byKey(const ValueKey('team-mode-switch'))).value, isFalse);

    await _tapSwitch(tester);

    expect(host.enabled, isTrue);
    expect(host.carrier.argsOf('agentTeams/setEnabled'), [
      {'agentId': parentId, 'enabled': true},
    ]);
    expect(host.settingsWrites, [
      {
        'ns': 'agent-team',
        'ops': [
          {'op': 'set', 'path': ['defaultEnabled'], 'value': true},
        ],
        'expectedRevision': 7,
      },
    ]);
    expect(tester.widget<Switch>(find.byKey(const ValueKey('team-mode-switch'))).value, isTrue);
  });

  testWidgets('a teammate conversation has no team-member switch', (tester) async {
    final host = await _pumpSwitch(tester, sessionId: reviewerId, enabled: true);
    expect(find.byKey(const ValueKey('team-mode-switch')), findsNothing);
    expect(host.carrier.calls, isEmpty);
  });

  testWidgets('a cold root loads its team projection without relying on a list hint', (tester) async {
    final host = await _pumpSwitch(tester, sessions: sampleAgentSessions());
    expect(find.byKey(const ValueKey('team-mode-switch')), findsOneWidget);
    expect(host.carrier.calls.where((call) => call.$1 == 'session/projections'), isNotEmpty);
  });

  testWidgets('a root missing from the list still shows the switch from its projection', (tester) async {
    final host = await _pumpSwitch(tester, sessions: const {});
    expect(find.byKey(const ValueKey('team-mode-switch')), findsOneWidget);
    expect(host.carrier.calls.where((call) => call.$1 == 'session/projections'), isNotEmpty);
  });

  testWidgets('a root without a team projection has no switch', (tester) async {
    final host = _Host()..install();
    host.carrier.handlers['session/projections'] = (_) => {
      'asOfSeq': 1,
      'values': {
        'modelSelection': {'next': {'provider': 'deepseek-official', 'model': 'deepseek-v4-pro'}},
      },
    };
    await tester.pumpWidget(
      goldenApp(
        home: const Scaffold(body: TeamModeSwitch(sessionId: parentId)),
        brightness: Brightness.light,
        overrides: _overrides(host, sampleAgentSessions()),
      ),
    );
    await settle(tester);
    expect(find.byKey(const ValueKey('team-mode-switch')), findsNothing);
  });

  testWidgets('turning off without a model request does not ask for confirmation', (tester) async {
    final host = await _pumpSwitch(tester, enabled: true);
    await _tapSwitch(tester);
    expect(find.text('确认关闭团队成员？'), findsNothing);
    expect(host.enabled, isFalse);
    expect(host.carrier.argsOf('agentTeams/setEnabled'), [
      {'agentId': parentId, 'enabled': false},
    ]);
    expect(find.text('已关闭团队模式，队友和任务都还在'), findsOneWidget);
  });

  testWidgets('turning off after a model request asks first and cancel keeps it on', (tester) async {
    final host = await _pumpSwitch(tester, enabled: true, used: true);
    await _tapSwitch(tester);
    expect(find.text('确认关闭团队成员？'), findsOneWidget);
    expect(host.carrier.argsOf('agentTeams/setEnabled'), isEmpty);

    await tester.tap(find.text('取消'));
    await settle(tester);
    expect(host.enabled, isTrue);
    expect(host.settingsWrites, isEmpty);

    await _tapSwitch(tester);
    await tester.tap(find.text('确认'));
    await settle(tester);
    expect(host.enabled, isFalse);
    expect(host.settingsWrites.single['ops'], [
      {'op': 'set', 'path': ['defaultEnabled'], 'value': false},
    ]);
  });

  testWidgets('a refused switch stays off and does not save the default', (tester) async {
    final host = await _pumpSwitch(tester, refuse: true);
    await _tapSwitch(tester);
    expect(find.text('没切换成，请重试'), findsOneWidget);
    expect(host.enabled, isFalse);
    expect(host.settingsWrites, isEmpty);
    expect(tester.widget<Switch>(find.byKey(const ValueKey('team-mode-switch'))).value, isFalse);
  });

  testWidgets('an older connection says switching is unsupported', (tester) async {
    final host = await _pumpSwitch(tester, unsupported: true);
    await _tapSwitch(tester);
    expect(find.text('这条连接还切换不了团队模式'), findsOneWidget);
    expect(host.settingsWrites, isEmpty);
  });

  testWidgets('a failed default save keeps the session switch and warns separately', (tester) async {
    final host = await _pumpSwitch(tester, settingsOk: false);
    await _tapSwitch(tester);
    expect(host.enabled, isTrue);
    expect(find.text('本次会话已切换，但未能确认新对话的默认设置已保存'), findsOneWidget);
    expect(tester.widget<Switch>(find.byKey(const ValueKey('team-mode-switch'))).value, isTrue);
  });

  testWidgets('the model sheet carries the switch and targets the originating root', (tester) async {
    final host = _Host(enabled: false)..install();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 900);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      goldenApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => showModelSheet(
                  context,
                  current: testCatalog.defaultSelection,
                  onSelected: (_) {},
                  teamSessionId: parentId,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
        brightness: Brightness.light,
        overrides: _overrides(host, _sessions(enabled: false)),
      ),
    );
    await tester.tap(find.text('open'));
    await settle(tester);
    expect(find.text('使用团队成员'), findsOneWidget);
    await _tapSwitch(tester);
    expect(host.carrier.argsOf('agentTeams/setEnabled'), [
      {'agentId': parentId, 'enabled': true},
    ]);
  });

  test('request history only counts a recorded model request, not a next choice', () async {
    final host = _Host(used: false)..install();
    final client = DshClient.withCarrier(host.carrier);
    addTearDown(client.close);
    expect(await teamModeHasModelRequest(client, parentId), isFalse);
    host.used = true;
    expect(await teamModeHasModelRequest(client, parentId), isTrue);
    host.carrier.handlers['session/projections'] = (_) => {'asOfSeq': 2, 'values': <String, Object?>{}};
    expect(await teamModeHasModelRequest(client, parentId), isNull);
    host.carrier.handlers.remove('session/projections');
    expect(await teamModeHasModelRequest(client, parentId), isNull);
  });

  test('default saving uses the settings mutate revision and reports failure', () async {
    final host = _Host(settingsOk: true)..install();
    final client = DshClient.withCarrier(host.carrier);
    addTearDown(client.close);
    expect(await saveTeamModeDefault(client, true), isTrue);
    expect(host.settingsWrites, hasLength(1));
    expect(host.settingsWrites.single['ns'], 'agent-team');
    expect(host.settingsWrites.single['expectedRevision'], 7);
    host.settingsOk = false;
    expect(await saveTeamModeDefault(client, false), isFalse);
  });
}
