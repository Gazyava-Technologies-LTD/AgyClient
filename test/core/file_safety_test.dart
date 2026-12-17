import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agy_client/core/agy_controller.dart';
import 'package:agy_client/core/agy_ffi.dart';
import 'package:agy_client/core/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../helpers/fake_backend.dart';

class _Controller extends AgyController {
  _Controller(Directory root)
    : super(
        backend: FakeNativeBackend(
          serverState: 'running',
          initialSettings: ClientSettings(
            autoStartServer: false,
            activeWorkspaceUri: root.uri.toString(),
          ),
        ),
      );

  final writes = <String>[];
  final writing = Completer<void>();
  final responses = <String, Completer<Map<String, dynamic>>>{};
  List<Map<String, dynamic>> diffs = [];

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic> body = const {},
    String service = kLanguageServerService,
    Duration timeout = const Duration(seconds: 60),
  ]) async {
    switch (method) {
      case 'GetTrajectoryFileDiffs':
        final delayed = responses[body['conversationId']];
        if (delayed != null) return delayed.future;
        return {'diffs': diffs};
      case 'ReadFile':
        return {
          'content': base64Encode(
            File.fromUri(Uri.parse(body['uri'] as String)).readAsBytesSync(),
          ),
        };
      case 'WriteFile':
        writes.add(body['content'] as String);
        await writing.future;
        return {};
      default:
        return {};
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late _Controller ctrl;
  File file(String name) => File(p.join(root.path, name));
  Future<void> git(List<String> args) async {
    final res = await Process.run('git', args, workingDirectory: root.path);
    expect(res.exitCode, 0, reason: res.stderr.toString());
  }

  setUp(() async {
    root = Directory.systemTemp.createTempSync('agy-files-');
    ctrl = _Controller(root);
    await ctrl.initialize();
  });
  tearDown(() {
    ctrl.dispose();
    root.deleteSync(recursive: true);
  });

  group('Git', () {
    setUp(() async {
      await git(['init', '-q']);
      await git(['config', 'core.autocrlf', 'false']);
      for (final name in ['doc[1].txt', 'doc1.txt']) {
        file(name).writeAsStringSync('  original\n');
      }
      await git(['add', '.']);
      await git([
        '-c',
        'user.name=Test',
        '-c',
        'user.email=test@example.invalid',
        'commit',
        '-qm',
        'base',
      ]);
      file('doc[1].txt').writeAsStringSync('first');
      file('doc1.txt').writeAsStringSync('second');
    });

    test('discard is literal and HEAD retains whitespace', () async {
      expect(await ctrl.gitShowHeadFile('doc[1].txt'), '  original\n');
      final result = await ctrl.gitDiscardFile('doc[1].txt');
      expect(result.ok, isTrue, reason: result.output);
      expect(file('doc[1].txt').readAsStringSync(), '  original\n');
      expect(file('doc1.txt').readAsStringSync(), 'second');
    });

    test('checkout failures never trigger deletion', () async {
      file('.git/index.lock').createSync();
      expect(
        (await ctrl.gitDiscardFile(
          'doc1.txt',
          confirmDelete: () async => true,
        )).ok,
        isFalse,
      );
      expect(file('doc1.txt').readAsStringSync(), 'second');
    });

    test(
      'discard refuses a file replaced by a directory during confirmation',
      () async {
        final extra = file('note')..writeAsStringSync('new');
        final nested = file('note/nested');
        final result = await ctrl.gitDiscardFile(
          'note',
          confirmDelete: () async {
            extra.deleteSync();
            Directory(extra.path).createSync();
            nested.writeAsStringSync('keep');
            return true;
          },
        );
        expect(result.ok, isFalse);
        expect(nested.readAsStringSync(), 'keep');
      },
    );

    test('untracked files need explicit confirmation', () async {
      final extra = file('note.txt')..writeAsStringSync('new');
      expect((await ctrl.gitDiscardFile('note.txt')).ok, isFalse);
      expect(extra.existsSync(), isTrue);
      expect(
        (await ctrl.gitDiscardFile(
          'note.txt',
          confirmDelete: () async => true,
        )).ok,
        isTrue,
      );
      expect(extra.existsSync(), isFalse);
    });
  });

  test(
    'tabs keep edits and a delayed save cannot clear subsequent edits',
    () async {
      final a = file('a')..writeAsStringSync('A');
      final b = file('b')..writeAsStringSync('B');
      await ctrl.openFile(a.path);
      ctrl.updateOpenedFileContent('A1');
      final saving = ctrl.saveOpenedFile();
      ctrl.updateOpenedFileContent('A2');
      await ctrl.openFile(b.path);
      ctrl.updateOpenedFileContent('B1');
      ctrl.writing.complete();
      await saving;
      expect(ctrl.openedFileDirty, isTrue);
      expect(ctrl.openedFileContent, 'B1');
      await ctrl.openFile(a.path);
      expect(ctrl.openedFileContent, 'A2');
      expect(ctrl.openedFileDirty, isTrue);
      await ctrl.saveOpenedFile();
      expect(ctrl.writes, ['A1', 'A2']);
      expect(ctrl.openedFileDirty, isFalse);
      expect(ctrl.isFileDirty(b.uri.toString()), isTrue);
    },
  );

  test(
    'out-of-order responses cannot replace another conversation’s review',
    () async {
      for (final id in ['A', 'B']) {
        ctrl.responses[id] = Completer();
        await ctrl.selectConversation(id);
      }
      for (final id in ['B', 'A']) {
        ctrl.responses[id]!.complete({
          'diffs': [
            {'uri': id},
          ],
        });
        await Future<void>.delayed(Duration.zero);
      }
      expect(ctrl.activeDiffs.single.uri, 'B');
    },
  );

  Future<FileDiffItem> loadDiff(File f, {bool created = false}) async {
    ctrl.diffs = [
      {
        'uri': f.uri.toString(),
        'modifiedContent': 'agent',
        if (created) 'isNewFile': true,
      },
    ];
    await ctrl.selectConversation('A');
    await ctrl.refreshActiveDiffs();
    return ctrl.activeDiffs.single;
  }

  test('a valid hunk revert updates both the file and clean editor', () async {
    final f = file('doc')..writeAsStringSync('agent');
    final diff = await loadDiff(f);
    await ctrl.openFile(f.path);
    expect(await ctrl.revertFileDiff(diff, patched: 'patched'), isTrue);
    expect(f.readAsStringSync(), 'patched');
    expect(ctrl.openedFileContent, 'patched');
    expect(ctrl.openedFileDirty, isFalse);
  });

  test('revert distinguishes empty files from explicit creation', () async {
    final f = file('empty')..writeAsStringSync('agent');
    expect(await ctrl.revertFileDiff(await loadDiff(f)), isTrue);
    expect(f.readAsStringSync(), '');
    f.writeAsStringSync('agent');
    expect(await ctrl.revertFileDiff(await loadDiff(f, created: true)), isTrue);
    expect(f.existsSync(), isFalse);
  });

  test(
    'review rejects changed files, dirty buffers and stale snapshots',
    () async {
      final f = file('doc')..writeAsStringSync('agent');
      final stale = await loadDiff(f);
      await ctrl.selectConversation('B');
      expect(await ctrl.revertFileDiff(stale), isFalse);
      final diff = await loadDiff(f);
      f.writeAsStringSync('external');
      expect(await ctrl.revertFileDiff(diff, patched: 'patched'), isFalse);
      expect(f.readAsStringSync(), 'external');
      f.writeAsStringSync('agent');
      await ctrl.openFile(f.path);
      ctrl.updateOpenedFileContent('unsaved');
      expect(await ctrl.revertFileDiff(diff), isFalse);
      expect(f.readAsStringSync(), 'agent');
      expect(ctrl.openedFileContent, 'unsaved');
    },
  );
}
