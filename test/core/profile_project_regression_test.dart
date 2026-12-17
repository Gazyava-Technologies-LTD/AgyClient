import 'dart:async';

import 'package:agy_client/core/agy_controller.dart';
import 'package:agy_client/core/agy_ffi.dart';
import 'package:agy_client/core/models.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fake_backend.dart';

class _ProfileBackend extends FakeNativeBackend {
  _ProfileBackend({super.initialSettings}) : super(serverState: 'running');

  String? startedProfile;

  @override
  void startServerAsync({
    String? binaryPath,
    String? appDataDir,
    String? profileId,
    bool isolated = false,
  }) {
    super.startServerAsync(
      binaryPath: binaryPath,
      appDataDir: appDataDir,
      profileId: profileId,
      isolated: isolated,
    );
    startedProfile = profileId;
  }
}

class _Controller extends AgyController {
  _Controller(_ProfileBackend backend) : super(backend: backend);

  List<Map<String, dynamic>> projectRows = [];
  Completer<Map<String, dynamic>>? cancelResponse;
  bool failProjects = false;

  @override
  Future<void> checkBackendUpdates({bool silent = false}) async {}

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic> body = const {},
    String service = kLanguageServerService,
    Duration timeout = const Duration(seconds: 60),
  ]) async {
    switch (method) {
      case 'CancelLogin':
        return cancelResponse == null ? {} : await cancelResponse!.future;
      case 'ListProjects':
        if (failProjects) throw StateError('Projects unavailable');
        return {
          'projectIds': body.isEmpty
              ? projectRows.map((row) => row['id']).toList()
              : [],
        };
      case 'ReadProjects':
        return {'projects': projectRows};
      case 'CreateProject':
        return {'id': 'new'};
      case 'DeleteProject':
        projectRows.removeWhere((row) => row['id'] == body['id']);
        return {};
      default:
        return {};
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const pending = AccountProfile(
    id: 'pending',
    appDataDir: 'antigravity',
    isolated: true,
  );

  _Controller create(_ProfileBackend backend) {
    final controller = _Controller(backend);
    addTearDown(controller.dispose);
    return controller;
  }

  test('canceling isolated login actually starts the default server', () async {
    final backend = _ProfileBackend(
      initialSettings: const ClientSettings(
        activeAccountId: 'pending',
        accounts: [pending],
      ),
    );
    final controller = create(backend);
    await controller.initialize();

    await controller.cancelLogin();

    expect(controller.activeAccount.id, 'default');
    expect(backend.startedProfile, 'default');
    expect(backend.startServerCalls, 1);
  });

  test(
    'a pending cancel cannot remove the currently selected profile',
    () async {
      const other = AccountProfile(
        id: 'other',
        appDataDir: 'antigravity',
        isolated: true,
        email: 'b@example.com',
      );
      final backend = _ProfileBackend(
        initialSettings: const ClientSettings(
          activeAccountId: 'pending',
          accounts: [pending, other],
        ),
      );
      final controller = create(backend);
      await controller.initialize();
      controller.cancelResponse = Completer<Map<String, dynamic>>();
      final cancel = controller.cancelLogin();

      await controller.switchAccount('other');
      controller.cancelResponse!.complete({});
      await cancel;

      expect(controller.activeAccount.id, 'other');
      expect(backend.startedProfile, 'other');
      expect(controller.settings.accounts, contains(other));
    },
  );

  Map<String, dynamic> project(String id, String path) => {
    'id': id,
    'name': 'demo',
    'projectResources': {
      'resources': [
        {'folderUri': path},
      ],
    },
    'updatedAt': id == 'old' ? '2026-01-03T10:00:00Z' : '2026-01-02T10:00:00Z',
  };

  test(
    'creating a project matches ID and workspace when basenames collide',
    () async {
      final controller = create(_ProfileBackend());
      controller.projectRows = [
        project('old', 'file:///a/demo'),
        project('existing', 'file:///b/demo'),
        project('new', 'file:///b/demo'),
      ];
      await controller.initialize();

      await controller.createProjectFromFolder('file:///b/demo');

      expect(controller.draftProject?.id, 'new');
      expect(controller.settings.activeWorkspaceUri, 'file:///b/demo');
    },
  );

  test(
    'empty successful snapshots clear projects while failures preserve them',
    () async {
      final controller = create(_ProfileBackend());
      controller.projectRows = [project('old', 'file:///a/demo')];
      await controller.initialize();
      await controller.refreshConversations();
      expect(controller.visibleProjects.single.id, 'old');

      controller.failProjects = true;
      await controller.refreshConversations();
      expect(controller.visibleProjects.single.id, 'old');

      controller.failProjects = false;
      controller.projectRows.clear();
      await controller.refreshConversations();
      expect(controller.visibleProjects, isEmpty);
    },
  );
}
