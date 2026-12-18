import 'dart:io';
import 'dart:typed_data';

import 'package:agy_client/core/models.dart';
import 'package:agy_client/ui/pages/chat_page.dart';
import 'package:flutter_test/flutter_test.dart';

class _SpyFile implements File {
  _SpyFile({
    required this.path,
    required this.existsResult,
    required this.lengthResult,
    Uint8List? bytesResult,
  }) : _bytesResult = bytesResult ?? Uint8List(0);

  @override
  final String path;
  final bool existsResult;
  final int lengthResult;
  final Uint8List _bytesResult;

  int existsCalls = 0;
  int lengthCalls = 0;
  int readAsBytesCalls = 0;

  @override
  Future<bool> exists() async {
    existsCalls++;
    return existsResult;
  }

  @override
  Future<int> length() async {
    lengthCalls++;
    return lengthResult;
  }

  @override
  Future<Uint8List> readAsBytes() async {
    readAsBytesCalls++;
    if (lengthResult > kMaxAttachmentBytes) {
      throw StateError('readAsBytes must not be called for oversized files');
    }
    return _bytesResult;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('safeDecodeUri, isInternalAntigravityPath, and _shortFileName', () {
    test('handles raw percent sequences like /tmp/100%done/a.dart safely', () {
      const rawPath = '/tmp/100%done/a.dart';
      expect(safeDecodeUri(rawPath), rawPath);
      expect(isInternalAntigravityPath(rawPath), isFalse);
      expect(const FileDiffItem(uri: rawPath).displayName, 'a.dart');
      expect(WorkspaceEntry.fromJson({'uri': rawPath}).name, 'a.dart');

      final step = ChatStep.fromJson(0, {
        'type': 'CORTEX_STEP_TYPE_VIEW_FILE',
        'status': 'CORTEX_STEP_STATUS_DONE',
        'viewFile': {'absolutePathUri': rawPath},
      });
      expect(step.text, 'a.dart');
    });

    test('decodes valid percent sequences while preserving stray % and invalid UTF-8', () {
      expect(
        safeDecodeUri('file:///tmp/my%20dir/100%done/a%20b.dart'),
        'file:///tmp/my dir/100%done/a b.dart',
      );
      expect(safeDecodeUri('/tmp/100%dead/a.dart'), '/tmp/100%dead/a.dart');
      expect(safeDecodeUri('/tmp/100%'), '/tmp/100%');
      expect(
        isInternalAntigravityPath('/tmp/100%done/.gemini/antigravity/brain/plan.md'),
        isTrue,
      );
      expect(
        ConversationSummary.fromMapEntry('c1', {
          'workspaces': [
            {'uri': 'file:///tmp/100%done/repo%20name'},
          ],
        }).workspaceName,
        'repo name',
      );
      expect(
        fileUriToPath('file:///tmp/100%done/a.dart'),
        Platform.isWindows ? r'\tmp\100%done\a.dart' : '/tmp/100%done/a.dart',
      );
    });
  });

  group('ContextUsage.remainingTokens', () {
    test('guards zero and negative maxContextTokens without ArgumentError', () {
      expect(
        const ContextUsage(estimatedTokensUsed: 0, maxContextTokens: 0).remainingTokens,
        0,
      );
      expect(
        const ContextUsage(estimatedTokensUsed: 500, maxContextTokens: 0).remainingTokens,
        0,
      );
      expect(
        const ContextUsage(estimatedTokensUsed: 0, maxContextTokens: -1).remainingTokens,
        0,
      );
      expect(
        const ContextUsage(estimatedTokensUsed: 250, maxContextTokens: -100).remainingTokens,
        0,
      );
      expect(
        ContextUsage.fromJson({
          'estimatedTokensUsed': 100,
          'maxContextTokens': -50,
        }).remainingTokens,
        0,
      );
    });

    test('clamps positive context window bounds normally', () {
      expect(
        const ContextUsage(estimatedTokensUsed: 250, maxContextTokens: 1000).remainingTokens,
        750,
      );
      expect(
        const ContextUsage(estimatedTokensUsed: 1500, maxContextTokens: 1000).remainingTokens,
        0,
      );
      expect(
        const ContextUsage(estimatedTokensUsed: -50, maxContextTokens: 1000).remainingTokens,
        1000,
      );
    });
  });

  group('ChatStep.fromJson errorMessage resilience', () {
    test('handles string errorMessage["error"] without throwing _TypeError', () {
      final step = ChatStep.fromJson(0, {
        'type': 'CORTEX_STEP_TYPE_ERROR_MESSAGE',
        'status': 'CORTEX_STEP_STATUS_ERROR',
        'errorMessage': {'error': 'Rate limit exceeded'},
      });
      expect(step.kind, ChatStepKind.error);
      expect(step.title, 'Error');
      expect(step.text, 'Rate limit exceeded');
      expect(step.codeOrOutput, isEmpty);
    });

    test('handles empty, numeric, and top-level non-Map errorMessage payloads', () {
      final emptyStep = ChatStep.fromJson(1, {
        'type': 'CORTEX_STEP_TYPE_ERROR_MESSAGE',
        'errorMessage': {'error': ''},
      });
      expect(emptyStep.kind, ChatStepKind.error);
      expect(emptyStep.text, 'Error');

      final numStep = ChatStep.fromJson(2, {
        'type': 'CORTEX_STEP_TYPE_ERROR_MESSAGE',
        'errorMessage': {'error': 503},
      });
      expect(numStep.kind, ChatStepKind.error);
      expect(numStep.text, '503');

      final mixedStep = ChatStep.fromJson(3, {
        'type': 'CORTEX_STEP_TYPE_ERROR_MESSAGE',
        'errorMessage': 'Top-level error string',
        'error': {'userErrorMessage': 'Structured'},
      });
      expect(mixedStep.kind, ChatStepKind.error);
      expect(mixedStep.text, 'Top-level error string');
    });

    test('preserves structured Map errorMessage["error"] parsing', () {
      final step = ChatStep.fromJson(4, {
        'type': 'CORTEX_STEP_TYPE_ERROR_MESSAGE',
        'status': 'CORTEX_STEP_STATUS_ERROR',
        'errorMessage': {
          'error': {
            'userErrorMessage': 'Structured error',
            'errorId': 'E42',
          },
        },
      });
      expect(step.kind, ChatStepKind.error);
      expect(step.text, 'Structured error');
      expect(step.codeOrOutput, 'Error ID: E42');
    });
  });

  group('Pre-read oversized attachment rejection (>15 MiB)', () {
    test('checks file length before calling readAsBytes', () async {
      final oversized = _SpyFile(
        path: '/tmp/huge.bin',
        existsResult: true,
        lengthResult: kMaxAttachmentBytes + 1,
      );
      final atLimit = _SpyFile(
        path: '/tmp/exact.txt',
        existsResult: true,
        lengthResult: kMaxAttachmentBytes,
        bytesResult: Uint8List.fromList('ok'.codeUnits),
      );
      final small = _SpyFile(
        path: '/tmp/small.txt',
        existsResult: true,
        lengthResult: 5,
        bytesResult: Uint8List.fromList('hello'.codeUnits),
      );
      final missing = _SpyFile(
        path: '/tmp/missing.txt',
        existsResult: false,
        lengthResult: 5,
      );

      final files = {
        oversized.path: oversized,
        atLimit.path: atLimit,
        small.path: small,
        missing.path: missing,
      };

      final result = await readPendingAttachmentsFromPaths(
        [oversized.path, atLimit.path, small.path, missing.path],
        fileFactory: (path) => files[path]!,
      );

      expect(oversized.existsCalls, 1);
      expect(oversized.lengthCalls, 1);
      expect(oversized.readAsBytesCalls, 0);

      expect(missing.existsCalls, 1);
      expect(missing.lengthCalls, 0);
      expect(missing.readAsBytesCalls, 0);

      expect(atLimit.readAsBytesCalls, 1);
      expect(small.readAsBytesCalls, 1);

      expect(result, hasLength(2));
      expect(result[0].name, 'exact.txt');
      expect(result[1].name, 'small.txt');
      expect(result[1].mimeType, 'text/plain');
      expect(result[1].base64Data, 'aGVsbG8=');
    });

    test('rejects real >15 MiB files on disk while attaching valid files', () async {
      final dir = Directory.systemTemp.createTempSync('agy-attach-reg-');
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });

      final oversizedFile = File('${dir.path}/oversized.bin');
      final raf = oversizedFile.openSync(mode: FileMode.write);
      try {
        raf.truncateSync(kMaxAttachmentBytes + 1);
      } finally {
        raf.closeSync();
      }
      expect(oversizedFile.lengthSync(), kMaxAttachmentBytes + 1);

      final validFile = File('${dir.path}/note.md')..writeAsStringSync('# Hi');

      final result = await readPendingAttachmentsFromPaths([
        oversizedFile.path,
        validFile.path,
      ]);

      expect(result, hasLength(1));
      expect(result.single.name, 'note.md');
      expect(result.single.mimeType, 'text/markdown');
      expect(result.single.filePath, validFile.path);
    });
  });
}
