import 'dart:async';
import 'dart:io';

import 'package:agy_client/core/agy_controller.dart';
import 'package:agy_client/core/models.dart';
import 'package:agy_client/core/update_checker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../helpers/fake_backend.dart';

class _VersionBackend extends FakeNativeBackend {
  _VersionBackend(this.initialPath) : super(serverState: 'running');

  final String initialPath;

  @override
  ServerStatus getServerStatus() => ServerStatus(
    state: 'running',
    port: 7671,
    binaryPath: lastStartedBinaryPath ?? initialPath,
  );
}

class _Controller extends AgyController {
  _Controller(_VersionBackend backend) : super(backend: backend);

  @override
  Future<void> checkBackendUpdates({bool silent = false}) async {}
}

class _ArchiveClient implements HttpClient {
  _ArchiveClient(this.archive, this.headers);

  final List<int> archive;
  final HttpHeaders headers;

  @override
  set autoUncompress(bool value) {}

  @override
  set connectionTimeout(Duration? value) {}

  @override
  Future<HttpClientRequest> getUrl(Uri url) async =>
      _ArchiveRequest(archive, headers);

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ArchiveRequest implements HttpClientRequest {
  _ArchiveRequest(this.archive, this.headers);

  final List<int> archive;

  @override
  final HttpHeaders headers;

  @override
  Future<HttpClientResponse> close() async => _ArchiveResponse(archive);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ArchiveResponse extends Stream<List<int>> implements HttpClientResponse {
  _ArchiveResponse(this.archive);

  final List<int> archive;

  @override
  int get statusCode => HttpStatus.ok;

  @override
  int get contentLength => archive.length;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => Stream.value(archive).listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Headers implements HttpHeaders {
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'archives are validated before the backend version is published',
    () async {
      final directory = Directory.systemTemp.createTempSync(
        'agy-install-fixture-',
      );
      addTearDown(() => directory.deleteSync(recursive: true));
      final root = Directory(p.join(directory.path, 'backends'));
      final file = File(
        p.join(
          directory.path,
          'package',
          'resources',
          'bin',
          'language_server',
        ),
      )..createSync(recursive: true);
      final archive = File(p.join(directory.path, 'package.tar.gz'));
      const release = HubReleaseInfo(
        version: '2.1.0',
        executionId: 'exec-fixture',
      );

      Future<String> install() async {
        final result = await Process.run('tar', [
          '-czf',
          archive.path,
          '-C',
          directory.path,
          'package',
        ]);
        expect(result.exitCode, 0, reason: result.stderr.toString());
        final bytes = archive.readAsBytesSync();
        return HttpOverrides.runZoned(
          () =>
              installLanguageServerVersion(release, managedRootOverride: root),
          createHttpClient: (_) => _ArchiveClient(bytes, _Headers()),
        );
      }

      file.writeAsStringSync('invalid binary');
      await expectLater(install(), throwsFormatException);
      expect(
        Directory(p.join(root.path, release.version)).existsSync(),
        isFalse,
      );
      expect(scanInstalledBackends(managedRootOverride: root), isEmpty);

      File('/bin/true').copySync(file.path);
      final path = await install();
      expect(
        path,
        p.join(root.path, release.version, languageServerBinaryName()),
      );
      expect(
        scanInstalledBackends(managedRootOverride: root).single.version,
        release.version,
      );
      expect((await Process.run(path, const [])).exitCode, 0);
    },
    skip: !Platform.isLinux,
  );

  test(
    'a confirmed binary switch updates the detected version immediately',
    () async {
      final root = Directory.systemTemp.createTempSync('agy-backends-test-');
      addTearDown(() => root.deleteSync(recursive: true));
      String install(String version) {
        final dir = Directory(p.join(root.path, version))..createSync();
        File(p.join(dir.path, 'version.txt')).writeAsStringSync(version);
        return (File(
          p.join(dir.path, languageServerBinaryName()),
        )..writeAsStringSync('stub')).path;
      }

      final first = install('1.0.0');
      final second = install('2.0.0');
      final controller = _Controller(_VersionBackend(first));
      addTearDown(controller.dispose);
      await controller.initialize();

      expect(controller.backendUpdateStatus.currentVersion, '1.0.0');
      await controller.switchBackendBinary(second);
      expect(controller.activeBackendBinaryPath, second);
      expect(controller.backendUpdateStatus.currentVersion, '2.0.0');
    },
  );

  test('empty and unfinished managed versions are absent even when explicitly supplied', () {
    final root = Directory.systemTemp.createTempSync('agy-backends-test-');
    addTearDown(() => root.deleteSync(recursive: true));
    final emptyDir = Directory(p.join(root.path, '1.2.3'))..createSync();
    final empty = File(p.join(emptyDir.path, languageServerBinaryName()))
      ..createSync();
    File(p.join(emptyDir.path, 'version.txt')).writeAsStringSync('1.2.3');
    final unfinishedDir = Directory(p.join(root.path, '1.2.4'))..createSync();
    final unfinished = File(
      p.join(unfinishedDir.path, languageServerBinaryName()),
    )..writeAsStringSync('stub');
    final damagedDir = Directory(p.join(root.path, '1.2.5'))..createSync();
    File(p.join(damagedDir.path, languageServerBinaryName()))
        .writeAsStringSync('truncated');
    File(p.join(damagedDir.path, 'version.txt')).writeAsStringSync('1.2.5');
    File(p.join(damagedDir.path, '.install-size')).writeAsStringSync('100');

    expect(
      scanInstalledBackends(
        activeBinaryPath: empty.path,
        discoveredBinaryPath: unfinished.path,
        managedRootOverride: root,
      ),
      isEmpty,
    );
  });
}
