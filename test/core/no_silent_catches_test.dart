import 'dart:io';

import 'package:agy_client/core/diag_reporter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('lib/ contains no silent catch blocks or ignored catchError callbacks', () {
    final libDir = Directory('lib');
    expect(libDir.existsSync(), isTrue);

    final emptyCatchRe = RegExp(
      r'catch\s*\([^)]*\)\s*\{\s*(?://[^\n]*\n\s*)*\}',
    );
    final ignoredCatchErrorRe = RegExp(
      r'\.catchError\s*\(\s*\(\s*(?:Object\s+)?_(?:\s*,\s*[^)]*)?\)\s*(?:=>|\{\s*\})',
    );

    final violations = <String>[];
    for (final entity in libDir.listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final content = entity.readAsStringSync();
      for (final m in emptyCatchRe.allMatches(content)) {
        final snippet = m.group(0) ?? '';
        if (snippet.contains('ignore-silent-catch:')) continue;
        final line = '\n'.allMatches(content.substring(0, m.start)).length + 1;
        violations.add('${entity.path}:$line -> ${snippet.replaceAll('\n', ' ')}');
      }
      for (final m in ignoredCatchErrorRe.allMatches(content)) {
        final line = '\n'.allMatches(content.substring(0, m.start)).length + 1;
        violations.add('${entity.path}:$line -> ${m.group(0)}');
      }
    }

    expect(
      violations,
      isEmpty,
      reason: 'Found silent catches in lib/:\n${violations.join('\n')}',
    );
  });

  test('reportCaughtError forwards to registered sink and deduplicates bursts', () {
    final recorded = <(String, String, String)>[];
    void sink(String level, String tag, String msg) {
      recorded.add((level, tag, msg));
    }

    registerDiagLogSink(sink);
    addTearDown(() => unregisterDiagLogSink(sink));

    reportCaughtError('TEST_SCOPE', StateError('boom-1'));
    reportCaughtError('TEST_SCOPE', StateError('boom-1'));
    reportCaughtError('TEST_SCOPE', StateError('boom-2'), null, 'DEBUG');

    expect(recorded, hasLength(2));
    expect(recorded[0].$1, 'WARN');
    expect(recorded[0].$2, 'TEST_SCOPE');
    expect(recorded[0].$3, contains('boom-1'));
    expect(recorded[1].$1, 'DEBUG');
    expect(recorded[1].$3, contains('boom-2'));
  });
}
