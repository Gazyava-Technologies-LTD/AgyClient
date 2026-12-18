import 'package:agy_client/core/agy_controller.dart';
import 'package:agy_client/core/models.dart';
import 'package:agy_client/ui/app_shell.dart';
import 'package:agy_client/ui/pages/chat_page.dart';
import 'package:agy_client/ui/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/fake_backend.dart';

const _running = 'CASCADE_RUN_STATUS_RUNNING';
const _waiting = 'CASCADE_RUN_STATUS_WAITING';
const _poll = Duration(milliseconds: 33);

class _StreamingBackend extends FakeNativeBackend {
  _StreamingBackend() : super(nativeLoaded: false, serverState: 'running');

  final _events = <CoreEvent>[];

  void emit(String type, Map<String, dynamic> raw) {
    _events.add(CoreEvent(type: type, raw: raw));
  }

  void stream(String id, Map<String, dynamic> payload) {
    emit('streamMessage', {'streamId': id, 'payload': payload});
  }

  void step(String conversation, String status, String text) {
    stream(conversation == 'main' ? 'agent_state' : 'agent_state_split', {
      'update': {
        'conversationId': conversation,
        'mainTrajectoryUpdate': {
          'status': status,
          'stepsUpdate': {
            'indices': [0],
            'steps': [
              {
                'status': 'CORTEX_STEP_STATUS_RUNNING',
                'plannerResponse': {'response': text},
              },
            ],
          },
        },
      },
    });
  }

  @override
  void rpcAsync(
    String requestId,
    String service,
    String method,
    Map<String, dynamic> body,
  ) {
    emit('rpcResult', {
      'requestId': requestId,
      'ok': true,
      'data': switch (method) {
        'ListTerminals' => {
          'terminals': [
            {'terminalId': 'one'},
          ],
        },
        'GetCascadeTrajectorySteps' => {'steps': []},
        _ => <String, dynamic>{},
      },
    });
  }

  @override
  List<CoreEvent> pollEvents() {
    final events = List<CoreEvent>.of(_events);
    _events.clear();
    return events;
  }
}

Future<void> _pumpPolls(WidgetTester tester, int count) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(_poll);
  }
}

Future<void> _ready(WidgetTester tester, AgyController controller) async {
  await controller.initialize();
  await _pumpPolls(tester, 20);
  // Finish the post-connect refresh before measuring streamed changes.
  await tester.pump(const Duration(seconds: 4));
  await _pumpPolls(tester, 20);
}

Map<String, Listenable> _listenables(AgyController ctrl) => {
  'server': ctrl.serverChanges,
  'settings': ctrl.settingsChanges,
  'conversation': ctrl.conversationChanges,
  'workspace': ctrl.workspaceChanges,
  'terminal': ctrl.terminalChanges,
  'extensions': ctrl.extensionsChanges,
  'sidebar': ctrl.sidebarChanges,
  'shell': ctrl.shellChanges,
  'draft': ctrl.draftChanges,
  'controller': ctrl,
};

void main() {
  testWidgets(
    '100 streamed steps update ChatPage without rebuilding the shell',
    (tester) async {
      tester.view.physicalSize = const Size(1340, 860);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final backend = _StreamingBackend();
      final ctrl = AgyController(backend: backend);
      addTearDown(ctrl.dispose);
      await _ready(tester, ctrl);
      final selection = ctrl.selectConversation('main');
      await _pumpPolls(tester, 12);
      await selection;
      backend.step('main', _running, 'Starting response');
      await _pumpPolls(tester, 8);

      var rootBuilds = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAgyTheme(
            brightness: Brightness.light,
            seedColor: const Color(kAgyDefaultSeedArgb),
          ),
          home: AgyAppShell(
            controller: ctrl,
            onRootShellBuild: () => rootBuilds++,
          ),
        ),
      );
      await tester.pump();
      var conversationEvents = 0;
      var legacyEvents = 0;
      var sidebarEvents = 0;
      ctrl.conversationChanges.addListener(() => conversationEvents++);
      ctrl.addListener(() => legacyEvents++);
      ctrl.sidebarChanges.addListener(() => sidebarEvents++);
      final before = rootBuilds;
      expect(before, greaterThan(0));
      for (var i = 1; i <= 100; i++) {
        backend.step('main', _running, 'Streamed response number $i');
        await tester.pump(_poll);
      }
      await tester.pump();

      expect(conversationEvents, 100);
      expect(sidebarEvents, 0);
      expect(legacyEvents, 0);
      expect(rootBuilds - before, lessThanOrEqualTo(2));
      expect(
        find
            .descendant(
              of: find.byType(ChatPage),
              matching: find.text(
                'Streamed response number 100',
                findRichText: true,
              ),
            )
            .hitTestable(),
        findsOneWidget,
      );
    },
  );

  testWidgets('controller events notify only their affected slices', (
    tester,
  ) async {
    final backend = _StreamingBackend();
    final ctrl = AgyController(backend: backend);
    addTearDown(ctrl.dispose);
    await _ready(tester, ctrl);
    final events = <String>[];
    for (final entry in _listenables(ctrl).entries) {
      entry.value.addListener(() => events.add(entry.key));
    }
    void expectEvents(List<String> expected) {
      expect(events, unorderedEquals(expected));
      events.clear();
    }

    ctrl.setDraftText(null, 'draft');
    expectEvents(['draft', 'conversation']);
    ctrl.setDraftText(null, 'draft');
    expectEvents([]);
    ctrl.clearDraft(null);
    expectEvents(['draft', 'conversation']);

    ctrl.updateClientSettings(
      ctrl.settings.copyWith(showThinking: !ctrl.settings.showThinking),
    );
    expectEvents(['settings', 'shell', 'controller']);

    await ctrl.searchFilesInWorkspace('');
    expectEvents(['workspace', 'controller']);

    backend.stream('term_one', {'output': 'aGVsbG8='});
    await tester.pump(_poll);
    expectEvents(['terminal', 'controller']);

    backend.stream('mcp_states', {'states': []});
    await tester.pump(_poll);
    expectEvents(['extensions', 'controller']);

    backend.emit('serverStatus', {
      'status': {
        'state': 'running',
        'port': 7671,
        'pid': 4242,
        'baseUrl': 'http://localhost:7671',
      },
    });
    await tester.pump(_poll);
    expectEvents(['server', 'shell', 'controller']);

    backend.stream('summaries_local', {
      'updates': {
        'main': {'title': 'Updated sidebar title'},
      },
    });
    await tester.pump(_poll);
    expectEvents(['sidebar', 'conversation', 'shell', 'controller']);

    final opening = ctrl.openSplitConversation('split');
    expectEvents(['conversation', 'shell', 'controller']);
    await _pumpPolls(tester, 8);
    await opening;
    expectEvents(['conversation']);

    backend.step('split', _running, 'split response');
    await tester.pump(_poll);
    expectEvents(['conversation', 'sidebar', 'shell', 'controller']);

    backend.step('split', _running, 'longer split response');
    await tester.pump(_poll);
    expectEvents(['conversation']);

    backend.step('split', _waiting, 'Waiting for input');
    await tester.pump(_poll);
    expectEvents(['conversation', 'sidebar', 'shell', 'controller']);

    ctrl.closeSplitConversation();
    expectEvents(['conversation', 'shell', 'controller']);
  });

  test('direct notifications reach all listeners and disposal is clean', () {
    final ctrl = AgyController(backend: FakeNativeBackend(nativeLoaded: false));
    final listenables = _listenables(ctrl);
    final events = <String>[];
    for (final entry in listenables.entries) {
      entry.value.addListener(() => events.add(entry.key));
    }

    ctrl.notifyListeners();
    expect(
      events,
      unorderedEquals(listenables.keys.where((key) => key != 'draft')),
    );
    expect(ctrl.dispose, returnsNormally);
    expect(ctrl.dispose, returnsNormally);
    for (final listenable in listenables.values) {
      expect(() => listenable.addListener(() {}), throwsFlutterError);
    }
  });
}
