import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:kequi/kequi.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../core/agy_controller.dart';
import '../../core/models.dart';

enum InspectorTab { files, diffs, git, terminal }

/// Floating borderless right-side inspector pane (Antigravity 2.0 style)
/// combining Files/Editor, Diffs, Git/VCS, and built-in PTY Terminal.
class InspectorPanel extends StatefulWidget {
  const InspectorPanel({
    super.key,
    required this.controller,
    required this.activeTab,
    required this.onTabChanged,
    required this.onClose,
  });

  final AgyController controller;
  final InspectorTab activeTab;
  final ValueChanged<InspectorTab> onTabChanged;
  final VoidCallback onClose;

  @override
  State<InspectorPanel> createState() => _InspectorPanelState();
}

class _InspectorPanelState extends State<InspectorPanel> {
  final TextEditingController _editorCtrl = TextEditingController();
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _commitCtrl = TextEditingController();
  final TextEditingController _termInputCtrl = TextEditingController();
  final ScrollController _termScrollCtrl = ScrollController();

  String? _lastSyncedFileUri;
  String? _selectedDiffUri;

  static final RegExp _ansiRe = RegExp(
    r'\x1B\[[0-?]*[ -/]*[@-~]|\x1B\][^\x07]*\x07',
  );

  @override
  void dispose() {
    _editorCtrl.dispose();
    _searchCtrl.dispose();
    _commitCtrl.dispose();
    _termInputCtrl.dispose();
    _termScrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickFolder() async {
    final uri = await FilePicker.pickDirectory(dialogTitle: 'Select workspace folder');
    if (uri != null) {
      await widget.controller.openWorkspace(uri.toString());
    }
  }

  Future<void> _showFileContextMenu(
    BuildContext context,
    AgyController ctrl,
    WorkspaceEntry entry,
    Offset globalPos,
  ) async {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (overlay == null) return;
    final position = RelativeRect.fromRect(
      Rect.fromLTWH(globalPos.dx, globalPos.dy, 1, 1),
      Offset.zero & overlay.size,
    );
    final fsPath = fileUriToPath(entry.uri);
    final action = await showMenu<String>(
      context: context,
      position: position,
      items: [
        PopupMenuItem(
          value: 'open',
          child: Row(
            children: [
              Icon(
                entry.isDirectory
                    ? Icons.folder_open_rounded
                    : Icons.description_outlined,
                size: 15,
              ),
              const SizedBox(width: 8),
              const Text('Open'),
            ],
          ),
        ),
        const PopupMenuItem(
          value: 'copy_path',
          child: Row(
            children: [
              Icon(Icons.copy_rounded, size: 15),
              SizedBox(width: 8),
              Text('Copy Path'),
            ],
          ),
        ),
        const PopupMenuItem(
          value: 'reveal',
          child: Row(
            children: [
              Icon(Icons.open_in_new_rounded, size: 15),
              SizedBox(width: 8),
              Text('Reveal in Explorer'),
            ],
          ),
        ),
      ],
    );
    if (action == 'open') {
      if (entry.isDirectory) {
        await ctrl.loadDirectory(entry.uri);
      } else {
        await ctrl.openFile(entry.uri);
      }
    } else if (action == 'copy_path') {
      await Clipboard.setData(ClipboardData(text: fsPath));
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Path copied to clipboard'),
            duration: Duration(seconds: 2),
          ),
        );
      }
    } else if (action == 'reveal') {
      try {
        if (Platform.isWindows) {
          await Process.start('explorer.exe', [
            if (entry.isDirectory) fsPath else '/select,$fsPath',
          ]);
        } else if (Platform.isMacOS) {
          await Process.start('open', [if (!entry.isDirectory) '-R', fsPath]);
        } else {
          await Process.start('xdg-open', [
            entry.isDirectory ? fsPath : p.dirname(fsPath),
          ]);
        }
      } catch (_) {}
    }
  }

  Future<void> _sendTerminalLine() async {
    final active = widget.controller.activeTerminal;
    if (active == null) return;
    final line = _termInputCtrl.text;
    _termInputCtrl.clear();
    await widget.controller.sendTerminalInput(active.terminalId, '$line\r\n');
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_termScrollCtrl.hasClients) {
        _termScrollCtrl.jumpTo(_termScrollCtrl.position.maxScrollExtent);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    final scheme = Theme.of(context).colorScheme;
    if (_lastSyncedFileUri != ctrl.openedFileUri) {
      _lastSyncedFileUri = ctrl.openedFileUri;
      _editorCtrl.text = ctrl.openedFileContent;
    }

    return Material(
      color: scheme.surfaceContainerLow,
      borderRadius: ExpressiveShape.radius(ExpressiveShape.extraLarge),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Top pill tab switcher (no divider line)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 8, 8),
            child: Row(
              children: [
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainer,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      children: [
                        _tabPill(context, InspectorTab.files, Icons.folder_outlined, 'Files'),
                        _tabPill(
                          context,
                          InspectorTab.diffs,
                          Icons.difference_outlined,
                          ctrl.activeDiffs.isEmpty ? 'Diffs' : 'Diffs (${ctrl.activeDiffs.length})',
                        ),
                        _tabPill(context, InspectorTab.git, Icons.commit_rounded, 'Git'),
                        _tabPill(context, InspectorTab.terminal, Icons.terminal_rounded, 'Term'),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                IconButton(
                  tooltip: 'Close panel',
                  visualDensity: VisualDensity.compact,
                  onPressed: widget.onClose,
                  icon: const Icon(Icons.close_rounded, size: 18),
                ),
              ],
            ),
          ),
          Expanded(
            child: switch (widget.activeTab) {
              InspectorTab.files => _buildFilesTab(context, ctrl),
              InspectorTab.diffs => _buildDiffsTab(context, ctrl),
              InspectorTab.git => _buildGitTab(context, ctrl),
              InspectorTab.terminal => _buildTerminalTab(context, ctrl),
            },
          ),
        ],
      ),
    );
  }

  Widget _tabPill(
    BuildContext context,
    InspectorTab tab,
    IconData icon,
    String label,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final selected = widget.activeTab == tab;
    return Expanded(
      child: Material(
        color: selected ? scheme.secondaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(999),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            widget.onTabChanged(tab);
            if (tab == InspectorTab.diffs) {
              widget.controller.refreshActiveDiffs();
            }
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  size: 14,
                  color: selected ? scheme.onSecondaryContainer : scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                          color: selected
                              ? scheme.onSecondaryContainer
                              : scheme.onSurfaceVariant,
                        ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFilesTab(BuildContext context, AgyController ctrl) {
    final scheme = Theme.of(context).colorScheme;
    final currentPath =
        ctrl.currentDirUri != null ? fileUriToPath(ctrl.currentDirUri!) : '';
    final parentDir = currentPath.isNotEmpty ? p.dirname(currentPath) : '';
    final canGoUp = parentDir.isNotEmpty && parentDir != currentPath;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Material(
                  color: scheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(999),
                  child: TextField(
                    controller: _searchCtrl,
                    onSubmitted: ctrl.searchFilesInWorkspace,
                    style: Theme.of(context).textTheme.bodySmall,
                    decoration: const InputDecoration(
                      hintText: 'Search workspace files…',
                      prefixIcon: Icon(Icons.search_rounded, size: 17),
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.tonal(
                onPressed: _pickFolder,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                ),
                child: const Icon(Icons.folder_open_rounded, size: 18),
              ),
            ],
          ),
          if (currentPath.isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                if (canGoUp)
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    iconSize: 16,
                    tooltip: 'Parent folder',
                    onPressed: () => ctrl.loadDirectory(pathToFileUri(parentDir)),
                    icon: const Icon(Icons.arrow_upward_rounded),
                  ),
                Expanded(
                  child: Text(
                    currentPath,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                          fontFamily: 'Consolas',
                        ),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 6),
          Expanded(
            flex: ctrl.openedFileUri == null ? 1 : 4,
            child: Material(
              color: scheme.surface,
              borderRadius: ExpressiveShape.radius(ExpressiveShape.large),
              clipBehavior: Clip.antiAlias,
              child: ctrl.dirEntries.isEmpty
                  ? Center(
                      child: Text(
                        'Open a folder to browse files',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.all(6),
                      itemCount: ctrl.dirEntries.length,
                      itemBuilder: (context, i) {
                        final e = ctrl.dirEntries[i];
                        final selected = e.uri == ctrl.openedFileUri;
                        return GestureDetector(
                          onSecondaryTapDown: (d) =>
                              _showFileContextMenu(context, ctrl, e, d.globalPosition),
                          child: ListTile(
                            dense: true,
                            selected: selected,
                            selectedTileColor: scheme.secondaryContainer,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            leading: Icon(
                              e.isDirectory
                                  ? Icons.folder_rounded
                                  : Icons.description_outlined,
                              size: 17,
                              color: e.isDirectory ? scheme.primary : scheme.onSurfaceVariant,
                            ),
                            title: Text(
                              e.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            onTap: () {
                              if (e.isDirectory) {
                                ctrl.loadDirectory(e.uri);
                              } else {
                                ctrl.openFile(e.uri);
                              }
                            },
                          ),
                        );
                      },
                    ),
            ),
          ),
          if (ctrl.openedFileUri != null) ...[
            const SizedBox(height: 10),
            Expanded(
              flex: 6,
              child: Material(
                color: scheme.surface,
                borderRadius: ExpressiveShape.radius(ExpressiveShape.large),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    Container(
                      color: scheme.surfaceContainer,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              p.basename(fileUriToPath(ctrl.openedFileUri!)),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                                    fontFamily: 'Consolas',
                                    fontWeight: FontWeight.w600,
                                  ),
                            ),
                          ),
                          if (ctrl.openedFileDirty)
                            FilledButton.tonal(
                              onPressed: ctrl.saveOpenedFile,
                              style: FilledButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(horizontal: 10),
                              ),
                              child: const Text('Save'),
                            ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: TextField(
                          controller: _editorCtrl,
                          onChanged: ctrl.updateOpenedFileContent,
                          expands: true,
                          maxLines: null,
                          minLines: null,
                          textAlignVertical: TextAlignVertical.top,
                          style: TextStyle(
                            fontFamily: 'Consolas',
                            fontSize: ctrl.settings.codeFontSize - 0.5,
                            height: 1.45,
                          ),
                          decoration: const InputDecoration(border: InputBorder.none),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDiffsTab(BuildContext context, AgyController ctrl) {
    final scheme = Theme.of(context).colorScheme;
    final diffs = ctrl.activeDiffs;
    final selected = diffs.where((d) => d.uri == _selectedDiffUri).firstOrNull ??
        (diffs.isNotEmpty ? diffs.first : null);

    if (diffs.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'No file diffs in the active conversation yet.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
      child: Column(
        children: [
          SizedBox(
            height: 140,
            child: Material(
              color: scheme.surface,
              borderRadius: ExpressiveShape.radius(ExpressiveShape.large),
              clipBehavior: Clip.antiAlias,
              child: ListView.builder(
                padding: const EdgeInsets.all(6),
                itemCount: diffs.length,
                itemBuilder: (context, i) {
                  final d = diffs[i];
                  return ListTile(
                    dense: true,
                    selected: d.uri == selected?.uri,
                    selectedTileColor: scheme.secondaryContainer,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    leading: Icon(
                      d.isArtifactFile
                          ? Icons.article_outlined
                          : Icons.difference_outlined,
                      size: 16,
                    ),
                    title: Text(
                      d.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    onTap: () => setState(() => _selectedDiffUri = d.uri),
                  );
                },
              ),
            ),
          ),
          const SizedBox(height: 10),
          if (selected != null)
            Expanded(
              child: Material(
                color: scheme.surface,
                borderRadius: ExpressiveShape.radius(ExpressiveShape.large),
                clipBehavior: Clip.antiAlias,
                child: _UnifiedDiffList(
                  original: selected.originalContent,
                  modified: selected.modifiedContent,
                  fontSize: ctrl.settings.codeFontSize - 1,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildGitTab(BuildContext context, AgyController ctrl) {
    final scheme = Theme.of(context).colorScheme;
    final vcs = ctrl.vcsState;

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
      children: [
        ExpressiveCard(
          color: scheme.surface,
          corner: ExpressiveShape.large,
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.account_tree_rounded, size: 17, color: scheme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      vcs.currentRef.isNotEmpty ? vcs.currentRef : 'No Git repo detected',
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                  ),
                  if (vcs.currentRef.isNotEmpty)
                    Text(
                      '↑${vcs.commitsAhead} ↓${vcs.commitsBehind}',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Material(
                color: scheme.surfaceContainerLow,
                borderRadius: ExpressiveShape.radius(ExpressiveShape.medium),
                child: TextField(
                  controller: _commitCtrl,
                  maxLines: 2,
                  style: Theme.of(context).textTheme.bodySmall,
                  decoration: const InputDecoration(
                    hintText: 'Commit message…',
                    border: InputBorder.none,
                    contentPadding: EdgeInsets.all(10),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      onPressed: ctrl.serverStatus.isRunning
                          ? () async {
                              await ctrl.gitCommit(_commitCtrl.text);
                              _commitCtrl.clear();
                            }
                          : null,
                      child: const Text('Commit'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.tonal(
                    onPressed: ctrl.serverStatus.isRunning
                        ? () async {
                            final msg = await ctrl.generateCommitMessage();
                            if (msg != null && msg.isNotEmpty) {
                              _commitCtrl.text = msg;
                            }
                          }
                        : null,
                    child: const Icon(Icons.auto_awesome_rounded, size: 18),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (vcs.stagedChanges.isNotEmpty) ...[
          ExpressiveSectionHeader('Staged (${vcs.stagedChanges.length})'),
          ExpressiveGroup(
            outerCorner: ExpressiveShape.large,
            children: [
              for (final c in vcs.stagedChanges)
                ExpressiveGroupTile(
                  color: scheme.surface,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          c.path,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        iconSize: 16,
                        tooltip: 'Unstage',
                        onPressed: () => ctrl.gitUnstage(c.path),
                        icon: const Icon(Icons.remove_rounded),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
        if (vcs.workingChanges.isNotEmpty) ...[
          ExpressiveSectionHeader('Changes (${vcs.workingChanges.length})'),
          ExpressiveGroup(
            outerCorner: ExpressiveShape.large,
            children: [
              for (final c in vcs.workingChanges)
                ExpressiveGroupTile(
                  color: scheme.surface,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          c.path,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        iconSize: 16,
                        tooltip: 'Stage',
                        onPressed: () => ctrl.gitStage(c.path),
                        icon: const Icon(Icons.add_rounded),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildTerminalTab(BuildContext context, AgyController ctrl) {
    final scheme = Theme.of(context).colorScheme;
    final terms = ctrl.terminals;
    final active = ctrl.activeTerminal;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
      child: Column(
        children: [
          Row(
            children: [
              FilledButton.tonalIcon(
                onPressed: ctrl.serverStatus.isRunning ? ctrl.createTerminal : null,
                icon: const Icon(Icons.add_rounded, size: 16),
                label: const Text('New'),
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SizedBox(
                  height: 32,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: terms.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 6),
                    itemBuilder: (context, i) {
                      final t = terms[i];
                      return InputChip(
                        visualDensity: VisualDensity.compact,
                        selected: t.terminalId == active?.terminalId,
                        label: Text(t.title),
                        onSelected: (_) => ctrl.selectTerminal(t.terminalId),
                        onDeleted: () => ctrl.closeTerminal(t.terminalId),
                      );
                    },
                  ),
                ),
              ),
              if (active != null)
                IconButton(
                  tooltip: 'Send Ctrl+C',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => ctrl.sendTerminalInput(active.terminalId, '\x03'),
                  icon: const Icon(Icons.stop_circle_outlined, size: 18),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: Material(
              color: scheme.surfaceContainerLowest,
              borderRadius: ExpressiveShape.radius(ExpressiveShape.large),
              clipBehavior: Clip.antiAlias,
              child: active == null
                  ? Center(
                      child: Text(
                        'Tap New to open a PTY terminal',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                      ),
                    )
                  : Padding(
                      padding: const EdgeInsets.all(12),
                      child: SingleChildScrollView(
                        controller: _termScrollCtrl,
                        child: Align(
                          alignment: Alignment.topLeft,
                          child: SelectableText(
                            active.output.replaceAll(_ansiRe, ''),
                            style: TextStyle(
                              fontFamily: 'Consolas',
                              fontSize: ctrl.settings.codeFontSize - 0.5,
                              height: 1.4,
                              color: scheme.onSurface,
                            ),
                          ),
                        ),
                      ),
                    ),
            ),
          ),
          if (active != null) ...[
            const SizedBox(height: 8),
            Material(
              color: scheme.surface,
              borderRadius: BorderRadius.circular(999),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 2, 6, 2),
                child: Row(
                  children: [
                    Text(
                      '>',
                      style: TextStyle(
                        fontFamily: 'Consolas',
                        fontWeight: FontWeight.w700,
                        color: scheme.primary,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _termInputCtrl,
                        onSubmitted: (_) => _sendTerminalLine(),
                        style: TextStyle(
                          fontFamily: 'Consolas',
                          fontSize: ctrl.settings.codeFontSize - 0.5,
                        ),
                        decoration: const InputDecoration(
                          hintText: 'Run command…',
                          border: InputBorder.none,
                          isDense: true,
                        ),
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: _sendTerminalLine,
                      icon: const Icon(Icons.arrow_upward_rounded, size: 18),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _UnifiedDiffList extends StatelessWidget {
  const _UnifiedDiffList({
    required this.original,
    required this.modified,
    required this.fontSize,
  });

  final String original;
  final String modified;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final oldLines = original.split('\n');
    final newLines = modified.split('\n');
    final oldSet = oldLines.toSet();
    final newSet = newLines.toSet();

    final rows = <(String, String, Color?)>[];
    for (final l in oldLines) {
      if (!newSet.contains(l)) {
        rows.add(('-', l, scheme.errorContainer.withValues(alpha: 0.35)));
      }
    }
    for (final l in newLines) {
      if (!oldSet.contains(l)) {
        rows.add(('+', l, scheme.tertiaryContainer.withValues(alpha: 0.38)));
      } else {
        rows.add((' ', l, null));
      }
    }

    return ListView.builder(
      padding: const EdgeInsets.all(8),
      itemCount: rows.length,
      itemBuilder: (context, i) {
        final r = rows[i];
        return Container(
          color: r.$3,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
          child: Text(
            '${r.$1} ${r.$2}',
            style: TextStyle(
              fontFamily: 'Consolas',
              fontSize: fontSize,
              height: 1.35,
            ),
          ),
        );
      },
    );
  }
}
