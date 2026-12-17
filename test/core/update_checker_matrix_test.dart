import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:agy_client/core/update_checker.dart';

void main() {
  group('compareSemver matrix', () {
    final pairs = [
      ('2.41.1', '2.41.0', 1),
      ('2.41.0', '2.41.1', -1),
      ('2.41.1', '2.41.1', 0),
      ('v2.41.1', '2.41.1', 0),
      ('V2.42.0', 'v2.41.9', 1),
      ('2.10.0', '2.9.9', 1),
      ('2.9.9', '2.10.0', -1),
      ('2.41', '2.41.0', 0),
      ('2.41.0.1', '2.41.0', 1),
      ('3.0.0', '2.99.99', 1),
      ('2.41.1-beta1', '2.41.0', 1),
      ('', '1.0.0', -1),
      ('', '', 0),
    ];

    for (final (a, b, expectedSign) in pairs) {
      test('compareSemver("$a", "$b") sign == $expectedSign', () {
        final cmp = compareSemver(a, b);
        if (expectedSign == 0) {
          expect(cmp, 0);
        } else if (expectedSign > 0) {
          expect(cmp, greaterThan(0));
        } else {
          expect(cmp, lessThan(0));
        }
      });
    }
  });

  group('parseHubReleaseFromApi matrix', () {
    test('parses valid hub release and computes downloadUrl when executionId present', () {
      final status = parseHubReleaseFromApi(
        {
          'latest': {
            'hub': {'version': '2.41.1', 'date': '2026-12-15'},
          },
          'releases': [
            {'product': 'hub', 'version': '2.41.1', 'date': '2026-12-15'},
          ],
        },
        currentVersion: '2.39.0',
        executionIds: const {'2.41.1': 'exec-abc-123'},
      );
      expect(status.latestVersion, '2.41.1');
      expect(status.updateAvailable, isTrue);
      final rel = status.releaseByVersion('2.41.1');
      expect(rel, isNotNull);
      expect(rel!.canDirectInstall, isTrue);
      expect(
        hubPackageDownloadUrl(rel.version, rel.executionId),
        contains('2.41.1-exec-abc-123'),
      );
    });

    test('handles empty feed cleanly without throwing', () {
      final status = parseHubReleaseFromApi(const {});
      expect(status.latestVersion, '');
      expect(status.releases, isEmpty);
      expect(status.updateAvailable, isFalse);
    });

    test('canDirectInstall is false when executionId missing', () {
      final status = parseHubReleaseFromApi({
        'latest': {
          'hub': {'version': '2.40.0', 'date': '2026-12-11'},
        },
        'releases': [
          {'product': 'hub', 'version': '2.40.0', 'date': '2026-12-11'},
        ],
      });
      final rel = status.releaseByVersion('2.40.0');
      expect(rel, isNotNull);
      expect(rel!.canDirectInstall, isFalse);
      expect(rel.executionId, isEmpty);
    });
  });

  group('parseAppChangelogMarkdown and changelogBetweenVersions matrix', () {
    const sampleMd = '''
# Changelog

## Antigravity App

### [v2.41.1](/releases?tab=hub&version=2.41.1)

December 15, 2026

**Fixes:**
* Fixed log rewriting
* Fixed DB writes

### [v2.41.0](/releases?tab=hub&version=2.41.0)

December 14, 2026

**Improvements:**
* Faster startup

### [v2.39.0](/releases?tab=hub&version=2.39.0)

December 8, 2026

**Patches:**
* Patch 1
''';

    test('parses sections and ignores text before ## Antigravity App', () {
      final parsed = parseAppChangelogMarkdown(sampleMd);
      expect(parsed.keys, containsAll(['2.41.1', '2.41.0', '2.39.0']));
      expect(parsed['2.41.1']!.fixes.length, 2);
      expect(parsed['2.41.0']!.improvements, ['Faster startup']);
      expect(parsed['2.39.0']!.patches, ['Patch 1']);
    });

    test('changelogBetweenVersions handles upgrade, downgrade, and empty bounds', () {
      final parsed = parseAppChangelogMarkdown(sampleMd);
      final status = parseHubReleaseFromApi(
        {
          'latest': {
            'hub': {'version': '2.41.1', 'date': '2026-12-15'},
          },
          'releases': [
            {'product': 'hub', 'version': '2.41.1', 'date': '2026-12-15'},
            {'product': 'hub', 'version': '2.41.0', 'date': '2026-12-14'},
            {'product': 'hub', 'version': '2.39.0', 'date': '2026-12-08'},
          ],
        },
        changelogNotes: parsed,
      );
      final up = changelogBetweenVersions(status.releases, '2.39.0', '2.41.1');
      expect(up.map((r) => r.version).toList(), ['2.41.1', '2.41.0']);

      final down = changelogBetweenVersions(status.releases, '2.41.1', '2.39.0');
      expect(down.map((r) => r.version).toList(), ['2.41.1', '2.41.0']);

      final same = changelogBetweenVersions(status.releases, '2.41.1', '2.41.1');
      expect(same.map((r) => r.version).toList(), ['2.41.1']);
    });
  });

  group('detectInstalledAntigravityVersion and scanInstalledBackends', () {
    test('detects version from version.txt, package.json, and app.asar', () {
      final root = Directory.systemTemp.createTempSync('agy_ver_matrix_');
      addTearDown(() => root.deleteSync(recursive: true));

      // 1. version.txt
      final d1 = Directory(p.join(root.path, 'v1'))..createSync();
      File(p.join(d1.path, 'version.txt')).writeAsStringSync('2.41.1\n');
      final bin1 = File(p.join(d1.path, 'language_server.exe'))..writeAsBytesSync([0]);
      expect(detectInstalledAntigravityVersion(bin1.path), '2.41.1');

      // 2. resources/app/package.json
      final d2 = Directory(p.join(root.path, 'v2', 'resources', 'bin'))..createSync(recursive: true);
      final appPkgDir = Directory(p.join(root.path, 'v2', 'resources', 'app'))..createSync();
      File(p.join(appPkgDir.path, 'package.json')).writeAsStringSync('{"version":"2.40.1"}');
      final bin2 = File(p.join(d2.path, 'language_server.exe'))..writeAsBytesSync([0]);
      expect(detectInstalledAntigravityVersion(bin2.path), '2.40.1');

      // 3. resources/app.asar
      final d3 = Directory(p.join(root.path, 'v3', 'resources', 'bin'))..createSync(recursive: true);
      final pkgJson = utf8.encode('{"version":"2.39.0"}');
      final headerJson = utf8.encode(
        jsonEncode({
          'files': {
            'package.json': {'size': pkgJson.length, 'offset': '0'},
          },
        }),
      );
      final hdrLen = headerJson.length;
      final asar = BytesBuilder()
        ..add((ByteData(4)..setUint32(0, 4, Endian.little)).buffer.asUint8List())
        ..add((ByteData(4)..setUint32(0, hdrLen + 8, Endian.little)).buffer.asUint8List())
        ..add((ByteData(4)..setUint32(0, hdrLen + 4, Endian.little)).buffer.asUint8List())
        ..add((ByteData(4)..setUint32(0, hdrLen, Endian.little)).buffer.asUint8List())
        ..add(headerJson)
        ..add(pkgJson);
      File(p.join(root.path, 'v3', 'resources', 'app.asar')).writeAsBytesSync(asar.toBytes());
      final bin3 = File(p.join(d3.path, 'language_server.exe'))..writeAsBytesSync([0]);
      expect(detectInstalledAntigravityVersion(bin3.path), '2.39.0');

      // 4. missing / invalid
      expect(detectInstalledAntigravityVersion(null), '');
      expect(detectInstalledAntigravityVersion(p.join(root.path, 'nope.exe')), '');
    });

    test('scanInstalledBackends sorts descending, marks active, and respects custom root', () {
      final root = Directory.systemTemp.createTempSync('agy_scan_matrix_');
      addTearDown(() => root.deleteSync(recursive: true));
      final binName = languageServerBinaryName();

      for (final ver in ['2.38.0', '2.41.1', '2.40.0']) {
        final d = Directory(p.join(root.path, ver))..createSync(recursive: true);
        File(p.join(d.path, 'version.txt')).writeAsStringSync(ver);
        File(p.join(d.path, binName)).writeAsBytesSync([1, 2, 3]);
      }
      // Empty dir without binary must be ignored
      Directory(p.join(root.path, '2.99.0')).createSync();

      final active = p.join(root.path, '2.40.0', binName);
      final list = scanInstalledBackends(
        activeBinaryPath: active,
        managedRootOverride: root,
      );
      expect(list.map((b) => b.version).toList(), ['2.41.1', '2.40.0', '2.38.0']);
      expect(
        list.where((b) => b.binaryPath == active).map((b) => b.version).toList(),
        ['2.40.0'],
      );
      expect(list.every((b) => b.source == 'managed'), isTrue);
    });
  });
}
