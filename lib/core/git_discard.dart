import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;

// A hard link pins the original file identity even if its name is reused.
// Publishing a link is also atomic and always fails if the destination exists.
// dart:io's rename can silently replace the destination on desktop systems.
void _linkExclusive(File source, File destination) {
  final ok = using((arena) {
    if (Platform.isWindows) {
      final link = DynamicLibrary.open('kernel32.dll')
          .lookupFunction<
            Int32 Function(Pointer<Utf16>, Pointer<Utf16>, Pointer<Void>),
            int Function(Pointer<Utf16>, Pointer<Utf16>, Pointer<Void>)
          >('CreateHardLinkW');
      return link(
            destination.path.toNativeUtf16(allocator: arena),
            source.path.toNativeUtf16(allocator: arena),
            nullptr,
          ) !=
          0;
    }
    final link = DynamicLibrary.process()
        .lookupFunction<
          Int32 Function(Pointer<Utf8>, Pointer<Utf8>),
          int Function(Pointer<Utf8>, Pointer<Utf8>)
        >('link');
    return link(
          source.path.toNativeUtf8(allocator: arena),
          destination.path.toNativeUtf8(allocator: arena),
        ) ==
        0;
  });
  if (!ok) {
    throw FileSystemException(
      'Cannot create an exclusive hard link',
      destination.path,
    );
  }
}

FileSystemEntityType _type(String path) =>
    FileSystemEntity.typeSync(path, followLinks: false);

/// Git is only allowed to check out into a private, empty directory. Never
/// pass the working path to checkout or clean: both can remove whole trees.
Future<bool> discardGitFile({
  required String repo,
  required String relativePath,
  required bool Function() canCommit,
  required Future<bool> Function()? confirmDelete,
}) async {
  final parts = p.split(relativePath);
  if (relativePath.isEmpty ||
      p.isAbsolute(relativePath) ||
      parts.contains('..') ||
      p.normalize(relativePath) == '.' ||
      parts.any((part) => part.toLowerCase() == '.git')) {
    throw ArgumentError('Expected a file inside the active workspace');
  }
  final relative = p.normalize(relativePath);
  final spec = p.posix.joinAll(p.split(relative));
  final target = File(p.join(repo, relative));
  void checkPath() {
    if (!canCommit()) throw StateError('Workspace or editor changed');
    var parent = target.parent.path;
    while (!p.equals(parent, repo)) {
      if (!p.isWithin(repo, parent) ||
          _type(parent) != FileSystemEntityType.directory) {
        throw StateError('Expected a directory inside the workspace');
      }
      parent = p.dirname(parent);
    }
  }

  checkPath();
  final type = _type(target.path);
  final exists = type == FileSystemEntityType.file;
  if (!exists && type != FileSystemEntityType.notFound) {
    throw StateError('Only regular files can be discarded');
  }

  String output(ProcessResult result) {
    if (result.exitCode != 0) throw StateError(result.stderr.toString().trim());
    return result.stdout as String;
  }

  Future<String> git(List<String> args) async => output(
    await Process.run(
      'git',
      ['--literal-pathspecs', ...args],
      workingDirectory: repo,
      stdoutEncoding: utf8,
    ),
  );

  // Pin the file before yielding to the caller. Keep temporary names outside
  // the working tree, including while a user is considering deletion.
  final paths = const LineSplitter().convert(
    output(
      Process.runSync(
        'git',
        [
          'rev-parse',
          '--show-prefix',
          '--path-format=absolute',
          '--git-path',
          'index',
        ],
        workingDirectory: repo,
        stdoutEncoding: utf8,
      ),
    ),
  );
  if (paths.length != 2 || !p.isAbsolute(paths.last)) {
    throw StateError('Cannot locate Git index');
  }
  final lock = File('${paths.last}.lock');
  final scratch = lock.parent.createTempSync('agy-discard-');
  final pin = File(p.join(scratch.path, 'original'));
  final backup = File(p.join(scratch.path, 'moved'));
  final stage = Directory(p.join(scratch.path, 'stage'));
  final restored = File(p.join(stage.path, paths.first, relative));

  Future<String> indexEntry() async {
    final entry = await git(['ls-files', '--stage', '-z', '--', spec]);
    if (entry.isEmpty) {
      final other = await git([
        'ls-files',
        '--others',
        '--exclude-standard',
        '-z',
        '--',
        spec,
      ]);
      if (!exists || other != '$spec\x00') {
        throw StateError('Not a single untracked file');
      }
    } else {
      final match = RegExp(r'^100(?:644|755) [0-9a-f]+ 0\t').firstMatch(entry);
      if (match == null || entry.substring(match.end) != '$spec\x00') {
        throw StateError('Expected one regular file at index stage 0');
      }
    }
    return entry;
  }

  void checkIdentity(File file) {
    if (_type(file.path) != FileSystemEntityType.file ||
        !FileSystemEntity.identicalSync(file.path, pin.path)) {
      throw StateError('File was replaced during discard');
    }
  }

  try {
    if (exists) {
      _linkExclusive(target, pin);
      checkIdentity(target);
    }
    // A hard link tracks identity but also sees writes to the same inode.
    // Capture the bytes before the first await, even for tracked files.
    final hashArgs = ['hash-object', '--no-filters', '--', pin.path];
    final digest = exists
        ? output(Process.runSync('git', hashArgs, workingDirectory: repo))
        : null;
    final entry = await indexEntry();
    final delete = entry.isEmpty;
    if (delete) {
      if (confirmDelete == null || !await confirmDelete()) {
        throw StateError('Deletion cancelled');
      }
    }

    // Serialize the final index check with git add, checkout, etc. Never
    // remove another Git process's lock if exclusive creation failed.
    lock.createSync(exclusive: true);
    try {
      if (await indexEntry() != entry) throw StateError('Git index changed');
      if (!delete) {
        stage.createSync();
        final prefix = stage.path.replaceAll(Platform.pathSeparator, '/');
        await git(['checkout-index', '--prefix=$prefix/', '--', spec]);
        if (_type(restored.path) != FileSystemEntityType.file) {
          throw StateError('Git did not restore a regular file');
        }
      }
      if (exists && await git(hashArgs) != digest) {
        throw StateError('File contents changed during discard');
      }
      checkPath();
      if (exists) {
        checkIdentity(target);
        target.renameSync(backup.path);
      }
      try {
        if (exists) {
          checkIdentity(backup);
          if (await git(['hash-object', '--no-filters', '--', backup.path]) !=
              digest) {
            throw StateError('File contents changed during discard');
          }
          checkPath();
          checkIdentity(backup);
        }
        if (!delete) _linkExclusive(restored, target);
        if (delete && _type(target.path) != FileSystemEntityType.notFound) {
          throw StateError('A file still exists at the requested path');
        }
      } catch (error) {
        if (exists) {
          try {
            _linkExclusive(backup, target);
            backup.deleteSync();
          } catch (_) {
            throw StateError('$error. Original retained at ${backup.path}');
          }
        }
        rethrow;
      }
      if (exists) backup.deleteSync();
      return delete;
    } finally {
      lock.deleteSync();
    }
  } finally {
    // Never recursively delete a directory, even on failure. A backup left
    // after a concurrent write must remain recoverable.
    if (pin.existsSync()) pin.deleteSync();
    if (restored.existsSync()) restored.deleteSync();
    var dir = restored.parent;
    while (p.isWithin(scratch.path, dir.path)) {
      if (dir.existsSync()) dir.deleteSync();
      dir = dir.parent;
    }
    if (_type(backup.path) == FileSystemEntityType.notFound) {
      scratch.deleteSync();
    }
  }
}
