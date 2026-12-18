import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:agy_client/core/agy_ffi.dart';
import 'package:agy_client/core/agy_controller.dart';
import 'package:agy_client/core/models.dart';
import 'package:agy_client/core/update_checker.dart';
import '../helpers/fake_backend.dart';

void main() {
  group('AgyCoreFfi library candidates', () {
    final exeDir = p.absolute('app');
    final cwd = p.absolute('checkout');
    const fileName = 'agy_core.dll';

    test('release uses only executable-relative paths', () {
      expect(
        AgyCoreFfi.libraryCandidates(
          exeDir: exeDir,
          cwd: cwd,
          fileName: fileName,
          isReleaseMode: true,
        ),
        [
          p.join(exeDir, fileName),
          p.join(exeDir, 'lib', fileName),
        ],
      );
    });

    test('debug and profile include development fallbacks in order', () {
      expect(
        AgyCoreFfi.libraryCandidates(
          exeDir: exeDir,
          cwd: cwd,
          fileName: fileName,
          isReleaseMode: false,
        ),
        [
          p.join(exeDir, fileName),
          p.join(exeDir, 'lib', fileName),
          p.join(cwd, 'rust', 'target', 'release', fileName),
          p.join(cwd, 'rust', 'target', 'debug', fileName),
          fileName,
        ],
      );
    });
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
