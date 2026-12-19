import 'package:file_picker/file_picker.dart';
import 'package:kequi/kequi.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../core/agy_controller.dart';
import '../../core/models.dart';
import '../theme.dart' show kCodeFontFamily;

class WorkspacePage extends StatefulWidget {
  const WorkspacePage({super.key, required this.controller});

  final AgyController controller;

  @override
  State<WorkspacePage> createState() => _WorkspacePageState();
}

class _WorkspacePageState extends State<WorkspacePage> {
  final TextEditingController _editorCtrl = TextEditingController();
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _commitMsgCtrl = TextEditingController();
  String? _lastSyncedFileUri;
  int _sidebarTab = 0; // 0 = Files, 1 = Git/VCS

  @override
  void dispose() {
    _editorCtrl.dispose();
    _searchCtrl.dispose();
    _commitMsgCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickWorkspace() async {
    final uri = await FilePicker.pickDirectory(
      dialogTitle: 'Select workspace folder',
    );
    if (uri != null) {
      await widget.controller.openWorkspace(uri.toString());
    }
  }

  void _syncEditorIfNeeded(AgyController ctrl) {
    if (_lastSyncedFileUri != ctrl.openedFileUri) {
      _lastSyncedFileUri = ctrl.openedFileUri;
      _editorCtrl.text = ctrl.openedFileContent;
    }
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    return ListenableBuilder(
      listenable: Listenable.merge([ctrl.workspaceChanges, ctrl.serverChanges]),
      builder: (context, _) => _buildWorkspace(context, ctrl),
    );
  }

  Widget _buildWorkspace(BuildContext context, AgyController ctrl) {
    final scheme = Theme.of(context).colorScheme;
    _syncEditorIfNeeded(ctrl);

    return LayoutBuilder(
      builder: (context, constraints) {
        final stacked = constraints.maxWidth < 620;
        final actions = ColoredBox(
          color: scheme.surfaceContainerLow,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            child: _sidebarActions(ctrl),
          ),
        );
        final sidebar = Material(
          color: scheme.surfaceContainerLow,
          shape: RoundedRectangleBorder(
            borderRadius: ExpressiveShape.radius(ExpressiveShape.extraLarge),
          ),
          clipBehavior: Clip.antiAlias,
          child: CustomScrollView(
            slivers: [
              if (!stacked && constraints.maxHeight >= 320)
                PinnedHeaderSliver(child: actions)
              else
                SliverToBoxAdapter(child: actions),
              if (_sidebarTab == 0)
                ..._buildFilesSidebar(context, ctrl)
              else
                _buildVcsSidebar(context, ctrl),
            ],
          ),
        );
        final editor = _WorkspaceEditor(ctrl, _editorCtrl);
        const gap = ExpressiveSpacing.small;
        return Padding(
          padding: const EdgeInsets.all(gap),
          child: Flex(
            direction: stacked ? Axis.vertical : Axis.horizontal,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                flex: stacked ? 1 : 0,
                child: SizedBox(width: stacked ? null : 288, child: sidebar),
              ),
              const SizedBox(width: gap, height: gap),
              Expanded(child: editor),
            ],
          ),
        );
      },
    );
  }

  Widget _sidebarActions(AgyController ctrl) {
    final changeCount =
        ctrl.vcsState.workingChanges.length +
        ctrl.vcsState.stagedChanges.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: FilledButton.tonalIcon(
                onPressed: _pickWorkspace,
                icon: const Icon(Icons.folder_open_rounded, size: 18),
                label: const Text(
                  'Open folder',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            const SizedBox(width: ExpressiveSpacing.extraSmall),
            IconButton(
              tooltip: 'Refresh directory',
              onPressed: ctrl.currentDirUri != null
                  ? () => ctrl.loadDirectory(ctrl.currentDirUri!)
                  : null,
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        const SizedBox(height: ExpressiveSpacing.small),
        SegmentedButton<int>(
          segments: [
            const ButtonSegment(
              value: 0,
              label: Text('Files'),
              icon: Icon(Icons.folder_outlined, size: 16),
            ),
            ButtonSegment(
              value: 1,
              label: Text('Git ($changeCount)'),
              icon: const Icon(Icons.commit_rounded, size: 16),
            ),
          ],
          expandedInsets: EdgeInsets.zero,
          showSelectedIcon: false,
          selected: {_sidebarTab},
          onSelectionChanged: (selection) =>
              setState(() => _sidebarTab = selection.first),
        ),
      ],
    );
  }

  List<Widget> _buildFilesSidebar(BuildContext context, AgyController ctrl) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final currentPath = ctrl.currentDirUri != null
        ? fileUriToPath(ctrl.currentDirUri!)
        : '';
    final parentDir = currentPath.isNotEmpty ? p.dirname(currentPath) : '';
    final canGoUp = parentDir.isNotEmpty && parentDir != currentPath;

    return [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
        sliver: SliverToBoxAdapter(
          child: TextField(
            controller: _searchCtrl,
            onSubmitted: ctrl.searchFilesInWorkspace,
            textAlignVertical: TextAlignVertical.center,
            decoration: InputDecoration(
              hintText: 'Search files…',
              prefixIcon: const Icon(Icons.search_rounded, size: 18),
              filled: true,
              fillColor: scheme.surfaceContainer,
            ),
          ),
        ),
      ),
      if (currentPath.isNotEmpty)
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
          sliver: SliverToBoxAdapter(
            child: Row(
              children: [
                if (canGoUp)
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    iconSize: 18,
                    tooltip: 'Parent directory',
                    onPressed: () =>
                        ctrl.loadDirectory(pathToFileUri(parentDir)),
                    icon: const Icon(Icons.arrow_upward_rounded),
                  ),
                Expanded(
                  child: Tooltip(
                    message: currentPath,
                    child: Text(
                      currentPath,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      if (ctrl.searchResults.isNotEmpty)
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          sliver: SliverToBoxAdapter(
            child: Material(
              color: scheme.surfaceContainerHigh,
              borderRadius: ExpressiveShape.radius(ExpressiveShape.large),
              clipBehavior: Clip.antiAlias,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsetsDirectional.only(start: 12),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Search results (${ctrl.searchResults.length})',
                            style: theme.textTheme.labelMedium,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Clear search results',
                          visualDensity: VisualDensity.compact,
                          iconSize: 18,
                          onPressed: () {
                            _searchCtrl.clear();
                            ctrl.searchFilesInWorkspace('');
                          },
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ],
                    ),
                  ),
                  for (final uri in ctrl.searchResults.take(8))
                    ListTile(
                      dense: true,
                      title: Tooltip(
                        message: fileUriToPath(uri),
                        child: Text(
                          fileUriToPath(uri),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                      onTap: () => ctrl.openFile(uri),
                    ),
                ],
              ),
            ),
          ),
        ),
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
        sliver: SliverList.builder(
          itemCount: ctrl.dirEntries.length,
          itemBuilder: (context, index) {
            final entry = ctrl.dirEntries[index];
            final selected = entry.uri == ctrl.openedFileUri;
            return ListTile(
              dense: true,
              selected: selected,
              selectedTileColor: scheme.secondaryContainer,
              selectedColor: scheme.onSecondaryContainer,
              shape: RoundedRectangleBorder(
                borderRadius: ExpressiveShape.radius(ExpressiveShape.medium),
              ),
              leading: Icon(
                entry.isDirectory
                    ? Icons.folder_rounded
                    : Icons.insert_drive_file_outlined,
                size: ExpressiveIconSize.small,
              ),
              title: Tooltip(
                message: entry.name,
                child: Text(
                  entry.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              onTap: () {
                if (entry.isDirectory) {
                  ctrl.loadDirectory(entry.uri);
                } else {
                  ctrl.openFile(entry.uri);
                }
              },
            );
          },
        ),
      ),
    ];
  }

  Widget _buildVcsSidebar(BuildContext context, AgyController ctrl) {
    final scheme = Theme.of(context).colorScheme;
    final vcs = ctrl.vcsState;
    return SliverPadding(
      padding: const EdgeInsets.all(12),
      sliver: SliverList.list(
        children: [
          if (vcs.currentRef.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                children: [
                  Icon(
                    Icons.account_tree_rounded,
                    size: 16,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      vcs.currentRef,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelLarge
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                  Text(
                    '↑${vcs.commitsAhead} ↓${vcs.commitsBehind}',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          TextField(
            controller: _commitMsgCtrl,
            maxLines: 2,
            decoration: InputDecoration(
              hintText: 'Commit message…',
              filled: true,
              fillColor: scheme.surfaceContainer,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  onPressed: ctrl.serverStatus.isRunning
                      ? () async {
                          await ctrl.gitCommit(_commitMsgCtrl.text);
                          _commitMsgCtrl.clear();
                        }
                      : null,
                  child: const Text('Commit'),
                ),
              ),
              const SizedBox(width: 6),
              IconButton(
                tooltip: 'Generate commit message',
                onPressed: ctrl.serverStatus.isRunning
                    ? () async {
                        final msg = await ctrl.generateCommitMessage();
                        if (msg != null && msg.isNotEmpty) {
                          _commitMsgCtrl.text = msg;
                        }
                      }
                    : null,
                icon: const Icon(Icons.auto_awesome_rounded, size: 18),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            'Staged (${vcs.stagedChanges.length})',
            style: Theme.of(context).textTheme.labelMedium
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
          for (final c in vcs.stagedChanges)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(
                c.path,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              trailing: IconButton(
                iconSize: 16,
                tooltip: 'Unstage',
                onPressed: () => ctrl.gitUnstage(c.path),
                icon: const Icon(Icons.remove_rounded),
              ),
            ),
          const SizedBox(height: 10),
          Text(
            'Changes (${vcs.workingChanges.length})',
            style: Theme.of(context).textTheme.labelMedium
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
          for (final c in vcs.workingChanges)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(
                c.path,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              trailing: IconButton(
                iconSize: 16,
                tooltip: 'Stage',
                onPressed: () => ctrl.gitStage(c.path),
                icon: const Icon(Icons.add_rounded),
              ),
            ),
        ],
      ),
    );
  }
}

class _WorkspaceEditor extends StatelessWidget {
  const _WorkspaceEditor(this.ctrl, this.editorController);

  final AgyController ctrl;
  final TextEditingController editorController;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([ctrl.workspaceChanges, ctrl.settingsChanges]),
    builder: (context, _) => _buildEditor(context),
  );

  Widget _buildEditor(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final fileUri = ctrl.openedFileUri;
    return Material(
      color: scheme.surface,
      borderRadius: ExpressiveShape.radius(ExpressiveShape.extraLarge),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          _editorToolbar(context, fileUri),
          Expanded(
            child: fileUri == null
                ? Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(ExpressiveSpacing.large),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const ExpressiveIconBadge(
                            icon: Icons.description_outlined,
                            accent: ExpressiveAccent.secondary,
                            size: 48,
                          ),
                          const SizedBox(height: ExpressiveSpacing.medium),
                          Text(
                            ctrl.settings.activeWorkspaceUri == null
                                ? 'Open a workspace folder to browse files and Git status'
                                : 'Choose a file in the explorer',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                : ColoredBox(
                    color: scheme.surfaceContainerLowest,
                    child: Padding(
                      padding: const EdgeInsets.all(ExpressiveSpacing.large),
                      child: TextField(
                        controller: editorController,
                        onChanged: ctrl.updateOpenedFileContent,
                        expands: true,
                        maxLines: null,
                        minLines: null,
                        textAlignVertical: TextAlignVertical.top,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontFamily: kCodeFontFamily,
                          fontSize: ctrl.settings.codeFontSize,
                          height: 1.45,
                        ),
                        decoration: const InputDecoration(
                          border: InputBorder.none,
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _editorToolbar(BuildContext context, String? fileUri) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final filePath = fileUri == null ? null : fileUriToPath(fileUri);
    return ColoredBox(
      color: scheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final labelSize = MediaQuery.textScalerOf(context).scale(14);
            final compact = constraints.maxWidth < 150 + labelSize * 11;
            final title = Row(
              children: [
                Icon(
                  Icons.description_outlined,
                  size: ExpressiveIconSize.small,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(width: ExpressiveSpacing.small),
                Expanded(
                  child: Tooltip(
                    message: filePath ?? '',
                    child: Text(
                      filePath == null
                          ? 'Select a file to view or edit'
                          : p.basename(filePath),
                      maxLines: compact ? 2 : 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall,
                    ),
                  ),
                ),
              ],
            );
            final save = FilledButton.tonalIcon(
              onPressed: fileUri != null && ctrl.openedFileDirty
                  ? ctrl.saveOpenedFile
                  : null,
              icon: const Icon(Icons.save_outlined, size: 16),
              label: const Text('Save'),
            );
            final modified = ctrl.openedFileDirty
                ? Text(
                    'Modified',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: scheme.primary,
                    ),
                  )
                : null;
            if (compact) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  title,
                  const SizedBox(height: ExpressiveSpacing.extraSmall),
                  Wrap(
                    alignment: WrapAlignment.end,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: ExpressiveSpacing.small,
                    children: [?modified, save],
                  ),
                ],
              );
            }
            return Row(
              children: [
                Expanded(child: title),
                const SizedBox(width: ExpressiveSpacing.small),
                if (modified != null) ...[
                  modified,
                  const SizedBox(width: ExpressiveSpacing.small),
                ],
                save,
              ],
            );
          },
        ),
      ),
    );
  }
}
