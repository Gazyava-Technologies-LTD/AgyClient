import 'package:flutter_test/flutter_test.dart';
import 'package:agy_client/core/agy_controller.dart';
import 'package:agy_client/core/models.dart';
import 'package:agy_client/core/update_checker.dart';
import '../helpers/fake_backend.dart';

void main() {
  group('AgyController Region fix state machine', () {
    final matrix = [
      (
        state: 'unpatched',
        canRestore: false,
        setting: false,
        expectedEffective: false,
        allowDisable: true,
      ),
      (
        state: 'unpatched',
        canRestore: false,
        setting: true,
        expectedEffective: true,
        allowDisable: true,
      ),
      (
        state: 'patched',
        canRestore: true,
        setting: true,
        expectedEffective: true,
        allowDisable: true,
      ),
      (
        state: 'patched',
        canRestore: true,
        setting: false,
        expectedEffective: false,
        allowDisable: true,
      ),
      (
        state: 'patched',
        canRestore: false,
        setting: false,
        expectedEffective: true,
        allowDisable: false,
      ),
      (
        state: 'unknown',
        canRestore: false,
        setting: false,
        expectedEffective: false,
        allowDisable: true,
      ),
    ];

    for (final c in matrix) {
      test(
        'state=${c.state} canRestore=${c.canRestore} setting=${c.setting} -> effective=${c.expectedEffective}',
        () async {
          final fake = FakeNativeBackend(
            alphaState: c.state,
            canRestore: c.canRestore,
            initialSettings: ClientSettings(
              autoStartServer: false,
              alphaChannelOverride: c.setting,
            ),
          );
          final ctrl = AgyController(backend: fake);
          addTearDown(ctrl.dispose);
          await ctrl.initialize();

          expect(ctrl.alphaGateState, c.state);
          expect(ctrl.alphaGateCanRestore, c.canRestore);
          expect(ctrl.effectiveAlphaOverride, c.expectedEffective);

          if (!c.allowDisable) {
            ctrl.setAlphaChannelOverride(false);
            expect(ctrl.inAppNotice, isNotNull);
            expect(ctrl.effectiveAlphaOverride, isTrue);
          } else {
            ctrl.setAlphaChannelOverride(!c.setting);
            expect(ctrl.settings.alphaChannelOverride, !c.setting);
          }
        },
      );
    }
  });

  group('AgyController managedBackendsDir and drafts', () {
    test('effectiveBackendsFolderPath reflects custom dir and clearManagedBackendsDir', () async {
      final fake = FakeNativeBackend(
        initialSettings: const ClientSettings(autoStartServer: false),
      );
      final ctrl = AgyController(backend: fake);
      addTearDown(ctrl.dispose);
      await ctrl.initialize();

      expect(ctrl.managedBackendsOverrideDir, isNull);
      expect(ctrl.effectiveBackendsFolderPath, managedBackendsRootDir().path);

      ctrl.updateClientSettings(
        ctrl.settings.copyWith(managedBackendsDir: r'D:\CustomBackends'),
      );
      expect(ctrl.managedBackendsOverrideDir?.path, r'D:\CustomBackends');
      expect(ctrl.effectiveBackendsFolderPath, r'D:\CustomBackends');

      ctrl.updateClientSettings(
        ctrl.settings.copyWith(clearManagedBackendsDir: true),
      );
      expect(ctrl.managedBackendsOverrideDir, isNull);
      expect(ctrl.effectiveBackendsFolderPath, managedBackendsRootDir().path);
    });

    test('switchBackendBinary updates path and restarts running server', () async {
      final fake = FakeNativeBackend(
        serverState: 'running',
        initialSettings: const ClientSettings(autoStartServer: false),
      );
      final ctrl = AgyController(backend: fake);
      addTearDown(ctrl.dispose);
      await ctrl.initialize();

      await ctrl.switchBackendBinary(r'D:\Backends\2.41.1\language_server.exe');
      expect(ctrl.settings.languageServerPath, r'D:\Backends\2.41.1\language_server.exe');
      expect(fake.startServerCalls, 1);
      expect(fake.lastStartedBinaryPath, r'D:\Backends\2.41.1\language_server.exe');
    });

    test('draft texts and attachments are isolated per cascadeId', () async {
      final fake = FakeNativeBackend(
        initialSettings: const ClientSettings(autoStartServer: false),
      );
      final ctrl = AgyController(backend: fake);
      addTearDown(ctrl.dispose);
      await ctrl.initialize();

      ctrl.setDraftText('c1', 'Draft 1');
      ctrl.setDraftText('c2', 'Draft 2');
      ctrl.setDraftText(null, 'New chat draft');

      expect(ctrl.getDraftText('c1'), 'Draft 1');
      expect(ctrl.getDraftText('c2'), 'Draft 2');
      expect(ctrl.getDraftText(null), 'New chat draft');

      ctrl.clearDraft('c1');
      expect(ctrl.getDraftText('c1'), '');
      expect(ctrl.getDraftText('c2'), 'Draft 2');
    });

    test('accounts deduplicate isolated profiles by email and preserve default first', () async {
      final fake = FakeNativeBackend(
        initialSettings: const ClientSettings(
          autoStartServer: false,
          accounts: [
            AccountProfile(
              id: 'default',
              appDataDir: 'antigravity',
              email: 'main@example.com',
              isolated: false,
            ),
            AccountProfile(
              id: 'dup_main',
              appDataDir: 'antigravity',
              email: 'MAIN@example.com',
              isolated: true,
            ),
            AccountProfile(
              id: 'p2',
              appDataDir: 'antigravity',
              email: 'alt@example.com',
              isolated: true,
            ),
          ],
        ),
      );
      final ctrl = AgyController(backend: fake);
      addTearDown(ctrl.dispose);
      await ctrl.initialize();

      expect(ctrl.accounts.map((a) => a.id).toList(), ['default', 'p2']);
    });
  });
}
