import 'dart:io';

import 'package:flutter/services.dart';
import 'package:kequi/kequi.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../core/agy_controller.dart';
import '../../core/models.dart';

/// Native (zero-WebView) Sidecar Panel for Antigravity 2.0 plugins:
/// 1. Android Device Hub: ADB devices, AVDs, live screen mirror with touch tap,
///    and hardware Back / Home / Recents buttons.
/// 2. Compose Preview: scans workspace Kotlin files for `@Preview` functions
///    and renders previews via `android preview render`.
class NativeSidecarsPanel extends StatefulWidget {
  const NativeSidecarsPanel({
    super.key,
    required this.controller,
  });

  final AgyController controller;

  @override
  State<NativeSidecarsPanel> createState() => _NativeSidecarsPanelState();
}

class _NativeSidecarsPanelState extends State<NativeSidecarsPanel> {
  int _mode = 0; // 0 = Android Device Hub, 1 = Compose Preview
  bool _loadingDevices = false;
  List<({String serial, String state, String model})> _adbDevices = const [];
  List<String> _avds = const [];
  String? _selectedSerial;
  Uint8List? _screenPng;
  String? _deviceError;

  bool _loadingPreviews = false;
  List<({String filePath, String fnName})> _composePreviews = const [];
  Uint8List? _previewPng;
  String? _previewStatus;

  @override
  void initState() {
    super.initState();
    _refreshAndroidDevices();
    _scanComposePreviews();
  }

  Future<void> _refreshAndroidDevices() async {
    if (_loadingDevices) return;
    setState(() {
      _loadingDevices = true;
      _deviceError = null;
    });
    final devices = <({String serial, String state, String model})>[];
    final avds = <String>[];
    try {
      final res = await Process.run('adb', ['devices', '-l']);
      if (res.exitCode == 0) {
        final lines = res.stdout.toString().split('\n');
        for (final line in lines.skip(1)) {
          final trimmed = line.trim();
          if (trimmed.isEmpty) continue;
          final parts = trimmed.split(RegExp(r'\s+'));
          if (parts.length >= 2) {
            final serial = parts[0];
            final state = parts[1];
            final modelMatch = RegExp(r'model:(\S+)').firstMatch(trimmed);
            devices.add((
              serial: serial,
              state: state,
              model: modelMatch?.group(1) ?? serial,
            ));
          }
        }
      } else {
        _deviceError = 'adb exited with code ${res.exitCode}';
      }
    } catch (_) {
      _deviceError = 'adb not found in PATH. Install Android SDK Platform-Tools.';
    }
    try {
      final res = await Process.run('emulator', ['-list-avds']);
      if (res.exitCode == 0) {
        for (final line in res.stdout.toString().split('\n')) {
          final name = line.trim();
          if (name.isNotEmpty) avds.add(name);
        }
      }
    } catch (_) {}

    if (!mounted) return;
    setState(() {
      _adbDevices = devices;
      _avds = avds;
      if (_selectedSerial == null && devices.isNotEmpty) {
        _selectedSerial = devices.first.serial;
      }
      _loadingDevices = false;
    });
    if (_selectedSerial != null) {
      await _captureAdbScreen();
    }
  }

  Future<void> _captureAdbScreen() async {
    final serial = _selectedSerial;
    if (serial == null) return;
    try {
      final res = await Process.run(
        'adb',
        ['-s', serial, 'exec-out', 'screencap', '-p'],
        stdoutEncoding: null,
      );
      if (res.exitCode == 0 && res.stdout is List<int> && mounted) {
        final bytes = Uint8List.fromList(res.stdout as List<int>);
        if (bytes.length > 64) {
          setState(() => _screenPng = bytes);
        }
      }
    } catch (_) {}
  }

  Future<void> _sendAdbKeyEvent(int keycode) async {
    final serial = _selectedSerial;
    if (serial == null) return;
    try {
      await Process.run('adb', ['-s', serial, 'shell', 'input', 'keyevent', '$keycode']);
      await Future<void>.delayed(const Duration(milliseconds: 350));
      await _captureAdbScreen();
    } catch (_) {}
  }

  Future<void> _sendAdbTapFraction(double fx, double fy) async {
    final serial = _selectedSerial;
    if (serial == null) return;
    try {
      final sizeRes = await Process.run('adb', ['-s', serial, 'shell', 'wm', 'size']);
      final m = RegExp(r'(\d+)x(\d+)').firstMatch(sizeRes.stdout.toString());
      final w = m != null ? int.parse(m.group(1)!) : 1080;
      final h = m != null ? int.parse(m.group(2)!) : 2400;
      final x = (fx * w).round();
      final y = (fy * h).round();
      await Process.run('adb', ['-s', serial, 'shell', 'input', 'tap', '$x', '$y']);
      await Future<void>.delayed(const Duration(milliseconds: 350));
      await _captureAdbScreen();
    } catch (_) {}
  }

  Future<void> _launchAvd(String avdName) async {
    try {
      await Process.start('emulator', ['-avd', avdName], mode: ProcessStartMode.detached);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Starting AVD $avdName…'),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _deviceError = 'Could not start AVD: $e');
      }
    }
  }

  Future<void> _scanComposePreviews() async {
    final wsUri = widget.controller.settings.activeWorkspaceUri;
    if (wsUri == null || wsUri.isEmpty) return;
    setState(() => _loadingPreviews = true);
    final rootPath = fileUriToPath(wsUri);
    final found = <({String filePath, String fnName})>[];
    final previewRe = RegExp(
      r'@Preview[\s\S]{0,180}?fun\s+([A-Za-z_][A-Za-z0-9_]*)',
    );
    try {
      final dir = Directory(rootPath);
      if (await dir.exists()) {
        await for (final entity in dir.list(recursive: true, followLinks: false)) {
          if (found.length >= 40) break;
          if (entity is File && entity.path.toLowerCase().endsWith('.kt')) {
            if (entity.path.contains('${Platform.pathSeparator}build${Platform.pathSeparator}')) {
              continue;
            }
            try {
              final text = await entity.readAsString();
              if (!text.contains('@Preview')) continue;
              for (final m in previewRe.allMatches(text)) {
                found.add((filePath: entity.path, fnName: m.group(1)!));
              }
            } catch (_) {}
          }
        }
      }
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _composePreviews = found;
      _loadingPreviews = false;
    });
  }

  Future<void> _renderComposePreview(String filePath, String fnName) async {
    setState(() {
      _previewStatus = 'Rendering $fnName…';
      _previewPng = null;
    });
    final tmpOut = p.join(
      Directory.systemTemp.path,
      'agy_compose_${fnName}_${DateTime.now().millisecondsSinceEpoch}.png',
    );
    try {
      final wsPath = widget.controller.settings.activeWorkspaceUri != null
          ? fileUriToPath(widget.controller.settings.activeWorkspaceUri!)
          : p.dirname(filePath);
      final res = await Process.run(
        'android',
        ['preview', 'render', '--file', filePath, '--function', fnName, '--output', tmpOut],
        workingDirectory: wsPath,
      );
      final outFile = File(tmpOut);
      if (res.exitCode == 0 && await outFile.exists()) {
        final bytes = await outFile.readAsBytes();
        if (mounted) {
          setState(() {
            _previewPng = bytes;
            _previewStatus = 'Rendered $fnName';
          });
        }
        try {
          await outFile.delete();
        } catch (_) {}
      } else if (mounted) {
        setState(() {
          _previewStatus = res.stderr.toString().trim().isNotEmpty
              ? res.stderr.toString().trim()
              : 'android CLI exited with code ${res.exitCode}';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _previewStatus =
              'android CLI not found in PATH. Install android-cli to render Compose @Preview.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(
                value: 0,
                icon: Icon(Icons.phone_android_rounded, size: 15),
                label: Text('Device Hub'),
              ),
              ButtonSegment(
                value: 1,
                icon: Icon(Icons.preview_rounded, size: 15),
                label: Text('Compose Preview'),
              ),
            ],
            selected: {_mode},
            showSelectedIcon: false,
            style: SegmentedButton.styleFrom(
              visualDensity: VisualDensity.compact,
              textStyle: textTheme.labelSmall,
            ),
            onSelectionChanged: (s) => setState(() => _mode = s.first),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: _mode == 0
                ? _buildDeviceHub(context, scheme, textTheme)
                : _buildComposePreview(context, scheme, textTheme),
          ),
        ],
      ),
    );
  }

  Widget _buildDeviceHub(
    BuildContext context,
    ColorScheme scheme,
    TextTheme textTheme,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'ADB Devices (${_adbDevices.length}) · AVDs (${_avds.length})',
                style: textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            IconButton(
              tooltip: 'Refresh ADB & AVDs',
              visualDensity: VisualDensity.compact,
              iconSize: 16,
              onPressed: _loadingDevices ? null : _refreshAndroidDevices,
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        if (_deviceError != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              _deviceError!,
              style: textTheme.bodySmall?.copyWith(color: scheme.error),
            ),
          ),
        if (_adbDevices.isNotEmpty)
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final d in _adbDevices)
                ChoiceChip(
                  label: Text('${d.model} (${d.state})'),
                  selected: _selectedSerial == d.serial,
                  onSelected: (_) {
                    setState(() => _selectedSerial = d.serial);
                    _captureAdbScreen();
                  },
                ),
            ],
          ),
        if (_avds.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final avd in _avds)
                ActionChip(
                  avatar: const Icon(Icons.play_arrow_rounded, size: 15),
                  label: Text(avd),
                  onPressed: () => _launchAvd(avd),
                ),
            ],
          ),
        ],
        const SizedBox(height: 10),
        Expanded(
          child: Material(
            color: scheme.surface,
            borderRadius: ExpressiveShape.radius(ExpressiveShape.large),
            clipBehavior: Clip.antiAlias,
            child: _screenPng == null
                ? Center(
                    child: Text(
                      _adbDevices.isEmpty
                          ? 'No connected Android devices.'
                          : 'Tap Refresh to capture device screen.',
                      style: textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  )
                : Column(
                    children: [
                      Expanded(
                        child: LayoutBuilder(
                          builder: (context, c) => GestureDetector(
                            onTapUp: (d) {
                              if (c.maxWidth > 0 && c.maxHeight > 0) {
                                _sendAdbTapFraction(
                                  d.localPosition.dx / c.maxWidth,
                                  d.localPosition.dy / c.maxHeight,
                                );
                              }
                            },
                            child: Center(
                              child: Image.memory(
                                _screenPng!,
                                fit: BoxFit.contain,
                                gaplessPlayback: true,
                              ),
                            ),
                          ),
                        ),
                      ),
                      Container(
                        color: scheme.surfaceContainer,
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            IconButton(
                              tooltip: 'Back',
                              onPressed: () => _sendAdbKeyEvent(4),
                              icon: const Icon(Icons.arrow_back_rounded, size: 18),
                            ),
                            IconButton(
                              tooltip: 'Home',
                              onPressed: () => _sendAdbKeyEvent(3),
                              icon: const Icon(Icons.circle_outlined, size: 17),
                            ),
                            IconButton(
                              tooltip: 'Recents',
                              onPressed: () => _sendAdbKeyEvent(187),
                              icon: const Icon(Icons.crop_square_rounded, size: 17),
                            ),
                            IconButton(
                              tooltip: 'Capture screen',
                              onPressed: _captureAdbScreen,
                              icon: const Icon(Icons.camera_alt_outlined, size: 17),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ],
    );
  }

  Widget _buildComposePreview(
    BuildContext context,
    ColorScheme scheme,
    TextTheme textTheme,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '@Preview functions (${_composePreviews.length})',
                style: textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            IconButton(
              tooltip: 'Rescan @Preview',
              visualDensity: VisualDensity.compact,
              iconSize: 16,
              onPressed: _loadingPreviews ? null : _scanComposePreviews,
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        if (_composePreviews.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              'No Jetpack Compose @Preview functions found in the active workspace.',
              style: textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          )
        else
          SizedBox(
            height: 120,
            child: ListView.builder(
              itemCount: _composePreviews.length,
              itemBuilder: (_, i) {
                final item = _composePreviews[i];
                return ListTile(
                  dense: true,
                  leading: Icon(Icons.widgets_outlined, size: 15, color: scheme.primary),
                  title: Text(item.fnName, style: textTheme.bodySmall),
                  subtitle: Text(
                    p.basename(item.filePath),
                    style: textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                  onTap: () => _renderComposePreview(item.filePath, item.fnName),
                );
              },
            ),
          ),
        const SizedBox(height: 8),
        Expanded(
          child: Material(
            color: scheme.surface,
            borderRadius: ExpressiveShape.radius(ExpressiveShape.large),
            clipBehavior: Clip.antiAlias,
            child: _previewPng != null
                ? InteractiveViewer(
                    minScale: 0.5,
                    maxScale: 5.0,
                    child: Center(child: Image.memory(_previewPng!, fit: BoxFit.contain)),
                  )
                : Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        _previewStatus ?? 'Select a @Preview function to render.',
                        textAlign: TextAlign.center,
                        style: textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
          ),
        ),
      ],
    );
  }
}
