import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../core/agy_controller.dart';
import '../../core/models.dart';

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

    return Row(
      children: [
        // Left Explorer / VCS sidebar
        SizedBox(
          width: 288,
          child: Material(
            color: scheme.surfaceContainerLow,
            shape: Border(right: BorderSide(color: scheme.outlineVariant)),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: FilledButton.tonalIcon(
                          onPressed: _pickWorkspace,
                          icon: const Icon(Icons.folder_open_rounded, size: 18),
                          label: const Text('Open folder'),
                        ),
                      ),
                      const SizedBox(width: 6),
                      IconButton(
                        tooltip: 'Refresh directory',
                        onPressed: ctrl.currentDirUri != null
                            ? () => ctrl.loadDirectory(ctrl.currentDirUri!)
                            : null,
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                  child: SegmentedButton<int>(
                    segments: [
                      const ButtonSegment(
                        value: 0,
                        label: Text('Files'),
                        icon: Icon(Icons.folder_outlined, size: 16),
                      ),
                      ButtonSegment(
                        value: 1,
                        label: Text(
                          'Git (${ctrl.vcsState.workingChanges.length + ctrl.vcsState.stagedChanges.length})',
                        ),
                        icon: const Icon(Icons.commit_rounded, size: 16),
                      ),
                    ],
                    selected: {_sidebarTab},
                    onSelectionChanged: (s) =>
                        setState(() => _sidebarTab = s.first),
                  ),
                ),
                Expanded(
                  child: _sidebarTab == 0
                      ? _buildFilesSidebar(context, ctrl)
                      : _buildVcsSidebar(context, ctrl),
                ),
              ],
            ),
          ),
        ),

        Expanded(child: _WorkspaceEditor(ctrl, _editorCtrl)),
      ],
    );
  }

  Widget _buildFilesSidebar(BuildContext context, AgyController ctrl) {
    final scheme = Theme.of(context).colorScheme;
    final currentPath =
        ctrl.currentDirUri != null ? fileUriToPath(ctrl.currentDirUri!) : '';
    final parentDir = currentPath.isNotEmpty ? p.dirname(currentPath) : '';
    final canGoUp = parentDir.isNotEmpty && parentDir != currentPath;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: TextField(
            controller: _searchCtrl,
            onSubmitted: ctrl.searchFilesInWorkspace,
            decoration: InputDecoration(
              hintText: 'Search files…',
              prefixIcon: const Icon(Icons.search_rounded, size: 18),
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
            ),
          ),
        ),
        if (currentPath.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
            child: Row(
              children: [
                if (canGoUp)
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    iconSize: 18,
                    tooltip: 'Parent directory',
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
          ),
        if (ctrl.searchResults.isNotEmpty)
          Container(
            margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text(
                      'Search results (${ctrl.searchResults.length})',
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                    const Spacer(),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      iconSize: 14,
                      onPressed: () {
                        _searchCtrl.clear();
                        ctrl.searchFilesInWorkspace('');
                      },
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                for (final uri in ctrl.searchResults.take(8))
                  InkWell(
                    onTap: () => ctrl.openFile(uri),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Text(
                        fileUriToPath(uri),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              fontFamily: 'Consolas',
                            ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            itemCount: ctrl.dirEntries.length,
            itemBuilder: (context, index) {
              final e = ctrl.dirEntries[index];
              final selected = e.uri == ctrl.openedFileUri;
              return ListTile(
                dense: true,
                selected: selected,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                leading: Icon(
                  e.isDirectory
                      ? Icons.folder_rounded
                      : Icons.insert_drive_file_outlined,
                  size: 18,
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
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildVcsSidebar(BuildContext context, AgyController ctrl) {
    final scheme = Theme.of(context).colorScheme;
    final vcs = ctrl.vcsState;
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        if (vcs.currentRef.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              children: [
                Icon(Icons.account_tree_rounded, size: 16, color: scheme.primary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    vcs.currentRef,
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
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
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
            isDense: true,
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
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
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
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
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
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        Container(
          height: 52,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: scheme.surface,
            border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
          ),
          child: Row(
            children: [
              Icon(
                Icons.description_outlined,
                size: 18,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  ctrl.openedFileUri != null
                      ? fileUriToPath(ctrl.openedFileUri!)
                      : 'Select a file to view or edit',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(fontFamily: 'Consolas'),
                ),
              ),
              if (ctrl.openedFileDirty)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Text(
                    'Modified',
                    style: Theme.of(context).textTheme.labelSmall
                        ?.copyWith(color: scheme.primary),
                  ),
                ),
              FilledButton.icon(
                onPressed: ctrl.openedFileUri != null && ctrl.openedFileDirty
                    ? () => ctrl.saveOpenedFile()
                    : null,
                icon: const Icon(Icons.save_outlined, size: 16),
                label: const Text('Save'),
              ),
            ],
          ),
        ),
        Expanded(
          child: ctrl.openedFileUri == null
              ? Center(
                  child: Text(
                    ctrl.settings.activeWorkspaceUri == null
                        ? 'Open a workspace folder to browse files and Git status'
                        : 'Choose a file from the left tree',
                    style: Theme.of(context).textTheme.bodyMedium
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                )
              : Container(
                  color: scheme.surfaceContainerLowest,
                  padding: const EdgeInsets.all(16),
                  child: TextField(
                    controller: editorController,
                    onChanged: ctrl.updateOpenedFileContent,
                    expands: true,
                    maxLines: null,
                    minLines: null,
                    textAlignVertical: TextAlignVertical.top,
                    style: TextStyle(
                      fontFamily: 'Consolas',
                      fontSize: ctrl.settings.codeFontSize,
                      height: 1.45,
                    ),
                    decoration: const InputDecoration(border: InputBorder.none),
                  ),
                ),
        ),
      ],
    );
  }
}
