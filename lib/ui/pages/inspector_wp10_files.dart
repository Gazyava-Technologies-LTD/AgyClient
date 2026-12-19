part of 'inspector_panel.dart';

class _InspectorFilesTab extends StatelessWidget {
  const _InspectorFilesTab(this.ctrl, this.state);

  final AgyController ctrl;
  final _InspectorPanelState state;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      ctrl.workspaceChanges,
      ctrl.conversationChanges,
      ctrl.settingsChanges,
    ]),
    builder: (context, _) => _buildContent(context),
  );

  Widget _buildContent(BuildContext context) {
    final searchScope = state._currentFileSearchScope(ctrl);
    final searchRequest = state._workspaceSearchRequest;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _searchBar(context),
          if (state._workspaceGrepMode &&
              (state._grepSearching || state._grepHits.isNotEmpty)) ...[
            const SizedBox(height: 6),
            _grepResults(context, searchRequest, searchScope),
          ],
          ..._directoryToolbar(context, searchScope),
          const SizedBox(height: 6),
          _directoryEntries(context, searchRequest, searchScope),
          if (ctrl.openedFileUri != null) ...[
            const SizedBox(height: 10),
            _editorPane(context),
          ],
        ],
      ),
    );
  }

  Widget _searchBar(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        Expanded(
          child: Material(
            color: scheme.surfaceContainer,
            borderRadius: BorderRadius.circular(999),
            child: TextField(
              controller: state._searchCtrl,
              onChanged: (_) => state._update(state._resetWorkspaceSearch),
              onSubmitted: (q) => state._runWorkspaceSearch(ctrl, q),
              style: Theme.of(context).textTheme.bodySmall,
              textAlignVertical: TextAlignVertical.center,
              decoration: InputDecoration(
                hintText: state._workspaceGrepMode
                    ? 'Grep text across workspace…'
                    : 'Search workspace files…',
                prefixIcon: Icon(
                  state._workspaceGrepMode
                      ? Icons.manage_search_rounded
                      : Icons.search_rounded,
                  size: 17,
                ),
                border: InputBorder.none,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        IconButton.filledTonal(
          tooltip: state._workspaceGrepMode
              ? 'Full-text grep mode (click for filename search)'
              : 'Filename search (click for full-text grep)',
          isSelected: state._workspaceGrepMode,
          onPressed: () => state._update(() {
            state._workspaceGrepMode = !state._workspaceGrepMode;
            state._resetWorkspaceSearch();
          }),
          icon: const Icon(Icons.text_snippet_outlined, size: 18),
          selectedIcon: const Icon(Icons.manage_search_rounded, size: 18),
        ),
        const SizedBox(width: 6),
        IconButton.filledTonal(
          tooltip: 'Open folder',
          onPressed: state._pickFolder,
          icon: const Icon(Icons.folder_open_rounded, size: 18),
        ),
      ],
    );
  }

  Widget _grepResults(
    BuildContext context,
    int searchRequest,
    (AgyController, int, String?, String?) searchScope,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 150),
      child: Material(
        color: scheme.surface,
        borderRadius: ExpressiveShape.radius(ExpressiveShape.medium),
        clipBehavior: Clip.antiAlias,
        child: state._grepSearching
            ? const Center(
                child: Padding(
                  padding: EdgeInsets.all(12),
                  child: SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              )
            : ListView.builder(
                shrinkWrap: true,
                itemCount: state._grepHits.length,
                itemBuilder: (context, idx) {
                  final hit = state._grepHits[idx];
                  return ListTile(
                    dense: true,
                    visualDensity: VisualDensity.compact,
                    leading: Icon(
                      hit.isDefinition
                          ? Icons.data_object_rounded
                          : Icons.subdirectory_arrow_right_rounded,
                      size: 14,
                      color: hit.isDefinition
                          ? scheme.primary
                          : scheme.onSurfaceVariant,
                    ),
                    title: Text(
                      '${hit.relativePath}:${hit.lineNumber}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        fontFamily: kCodeFontFamily,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: Text(
                      hit.lineText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        fontFamily: kCodeFontFamily,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    onTap: () {
                      if (state._isCurrentWorkspaceSearch(
                        searchRequest,
                        searchScope,
                      )) {
                        ctrl.openFile(
                          '${pathToFileUri(hit.filePath)}#L${hit.lineNumber}',
                        );
                      }
                    },
                  );
                },
              ),
      ),
    );
  }

  List<Widget> _directoryToolbar(
    BuildContext context,
    (AgyController, int, String?, String?) searchScope,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final currentPath = ctrl.currentDirUri != null
        ? fileUriToPath(ctrl.currentDirUri!)
        : '';
    final parentDir = currentPath.isNotEmpty ? p.dirname(currentPath) : '';
    final canGoUp = parentDir.isNotEmpty && parentDir != currentPath;
    return [
      if (currentPath.isNotEmpty) ...[
        const SizedBox(height: 8),
        Row(
          children: [
            if (ctrl.canNavigateFileBack || ctrl.canNavigateFileForward) ...[
              IconButton(
                visualDensity: VisualDensity.compact,
                iconSize: 16,
                tooltip: 'Previous file',
                onPressed: ctrl.canNavigateFileBack
                    ? ctrl.navigateFileBack
                    : null,
                icon: const Icon(Icons.arrow_back_rounded),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                iconSize: 16,
                tooltip: 'Next file',
                onPressed: ctrl.canNavigateFileForward
                    ? ctrl.navigateFileForward
                    : null,
                icon: const Icon(Icons.arrow_forward_rounded),
              ),
            ],
            if (canGoUp)
              IconButton(
                visualDensity: VisualDensity.compact,
                iconSize: 16,
                tooltip: 'Parent folder',
                onPressed: () {
                  if (searchScope == state._currentFileSearchScope(ctrl)) {
                    ctrl.loadDirectory(pathToFileUri(parentDir));
                  }
                },
                icon: const Icon(Icons.arrow_upward_rounded),
              ),
            Expanded(
              child: Tooltip(
                message: currentPath,
                excludeFromSemantics: true,
                child: Text(
                  currentPath,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontFamily: kCodeFontFamily,
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    ];
  }

  Widget _directoryEntries(
    BuildContext context,
    int searchRequest,
    (AgyController, int, String?, String?) searchScope,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final searchWorkspaceUri = state._workspaceGrepMode
        ? null
        : state._filenameSearchWorkspaceUri;
    return Expanded(
      flex: ctrl.openedFileUri == null ? 1 : 4,
      child: Material(
        color: scheme.surface,
        borderRadius: ExpressiveShape.radius(ExpressiveShape.large),
        clipBehavior: Clip.antiAlias,
        child:
            searchWorkspaceUri != null &&
                searchWorkspaceUri == ctrl.settings.activeWorkspaceUri
            ? state._buildFilenameSearchResults(ctrl, searchWorkspaceUri)
            : ctrl.dirEntries.isEmpty
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    'Open a folder to browse files',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant),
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
                    onSecondaryTapDown: (d) => state._showFileContextMenu(
                      context,
                      ctrl,
                      e,
                      d.globalPosition,
                    ),
                    child: ListTile(
                      dense: true,
                      selected: selected,
                      selectedColor: scheme.onSecondaryContainer,
                      selectedTileColor: scheme.secondaryContainer,
                      shape: ExpressiveShape.border(ExpressiveShape.medium),
                      leading: Icon(
                        e.isDirectory
                            ? Icons.folder_rounded
                            : Icons.description_outlined,
                        size: 17,
                        color: selected
                            ? scheme.onSecondaryContainer
                            : e.isDirectory
                            ? scheme.primary
                            : scheme.onSurfaceVariant,
                      ),
                      title: Text(
                        e.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      onTap: () {
                        if (searchScope !=
                            state._currentFileSearchScope(ctrl)) {
                          return;
                        }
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
    );
  }

  Widget _editorPane(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Expanded(
      flex: 6,
      child: Material(
        color: scheme.surface,
        borderRadius: ExpressiveShape.radius(ExpressiveShape.large),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            if (state._openFileTabs.length > 1) _fileTabs(context),
            _editorToolbar(context),
            if (ctrl.openedFileConflict != null)
              TextButton.icon(
                onPressed: () => state._compareFileConflict(ctrl),
                icon: const Icon(Icons.warning_amber_rounded, size: 16),
                label: const Text('File changed on disk · Compare'),
              ),
            if (state._fileFindOpen) _findBar(context),
            Expanded(
              child: Row(
                children: [
                  Expanded(child: _fileContent(context)),
                  if (state._splitFileUri != null &&
                      state._splitFileUri != ctrl.openedFileUri) ...[
                    VerticalDivider(
                      width: 1,
                      color: scheme.outlineVariant.withValues(alpha: 0.35),
                    ),
                    Expanded(child: _splitFile(context)),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _fileTabs(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return ColoredBox(
      color: scheme.surfaceContainerLow,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Row(
          spacing: 4,
          children: [
            for (var i = 0; i < state._openFileTabs.length; i++)
              Builder(
                builder: (context) {
                  final tabUri = state._openFileTabs[i];
                  final fileName = p.basename(fileUriToPath(tabUri));
                  final active = tabUri == ctrl.openedFileUri;
                  final dirty = ctrl.isFileDirty(tabUri);
                  final foreground = active
                      ? scheme.onSecondaryContainer
                      : scheme.onSurfaceVariant;
                  return Semantics(
                    selected: active,
                    child: Material(
                      color: active
                          ? scheme.secondaryContainer
                          : scheme.surfaceContainer,
                      borderRadius: ExpressiveShape.radius(
                        ExpressiveShape.medium,
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Row(
                        children: [
                          Tooltip(
                            message: fileUriToPath(tabUri),
                            excludeFromSemantics: true,
                            child: InkWell(
                              onTap: () => ctrl.openFile(tabUri),
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 180,
                                  minHeight: 36,
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.only(left: 8),
                                  child: Align(
                                    widthFactor: 1,
                                    heightFactor: 1,
                                    alignment: AlignmentDirectional.centerStart,
                                    child: Text(
                                      dirty ? '$fileName •' : fileName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: textTheme.labelSmall?.copyWith(
                                        color: foreground,
                                        fontWeight:
                                            active ? FontWeight.w600 : null,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Close $fileName',
                            visualDensity: VisualDensity.compact,
                            constraints: const BoxConstraints.tightFor(
                              width: 36,
                              height: 36,
                            ),
                            iconSize: 14,
                            color: foreground,
                            onPressed: () {
                              if (ctrl.isFileDirty(tabUri)) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Save changes before closing this tab.',
                                    ),
                                  ),
                                );
                                return;
                              }
                              state._update(
                                () => state._openFileTabs.remove(tabUri),
                              );
                              if (active && state._openFileTabs.isNotEmpty) {
                                ctrl.openFile(state._openFileTabs.last);
                              }
                            },
                            icon: const Icon(Icons.close_rounded),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget _editorToolbar(BuildContext context) {
    final theme = Theme.of(context);
    final filePath = fileUriToPath(ctrl.openedFileUri!);
    final fileName = Tooltip(
      message: filePath,
      excludeFromSemantics: true,
      child: Text(
        p.basename(filePath),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.labelMedium?.copyWith(
          color: theme.colorScheme.onSurface,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
    final actions = _editorActions(context);
    return Container(
      color: theme.colorScheme.surfaceContainer,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 400 ||
              MediaQuery.textScalerOf(context).scale(14) >= 21) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [fileName, actions],
            );
          }
          return Row(
            spacing: 8,
            children: [
              Expanded(child: fileName),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: constraints.maxWidth - 112,
                ),
                child: actions,
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _editorActions(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Wrap(
      alignment: WrapAlignment.end,
      spacing: 2,
      runSpacing: 2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (ctrl.openedFileKind == FilePreviewKind.markdown ||
            ctrl.openedFileKind == FilePreviewKind.notebook) ...[
          TextButton(
            onPressed: () =>
                state._update(() => state._previewMode = !state._previewMode),
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            child: Text(
              state._previewMode
                  ? (ctrl.openedFileKind == FilePreviewKind.notebook
                        ? 'Raw JSON'
                        : 'Raw')
                  : 'Preview',
            ),
          ),
        ] else if (ctrl.openedFileKind == FilePreviewKind.text) ...[
          TextButton(
            onPressed: () =>
                state._update(() => state._editMode = !state._editMode),
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            child: Text(state._editMode ? 'View' : 'Edit'),
          ),
        ],
        Tooltip(
          message: 'Quote selection or file in chat',
          child: IconButton(
            visualDensity: VisualDensity.compact,
            iconSize: 16,
            onPressed: () {
              final filePath = fileUriToPath(ctrl.openedFileUri!);
              final sel = state._editorCtrl.selection;
              final selectedText =
                  (sel.isValid &&
                      !sel.isCollapsed &&
                      sel.start >= 0 &&
                      sel.end <= state._editorCtrl.text.length)
                  ? state._editorCtrl.text.substring(sel.start, sel.end).trim()
                  : '';
              final snippet = selectedText.isNotEmpty
                  ? '@$filePath\n```\n$selectedText\n```\n'
                  : '@$filePath ';
              ctrl.appendToChatDraft(snippet);
            },
            icon: const Icon(Icons.add_comment_outlined),
          ),
        ),
        Tooltip(
          message: 'Find & Replace in file',
          child: IconButton(
            visualDensity: VisualDensity.compact,
            iconSize: 16,
            onPressed: () {
              if (state._fileFindOpen) {
                state._update(() => state._fileFindOpen = false);
              } else {
                state._openFileFind();
              }
            },
            icon: Icon(
              Icons.find_replace_rounded,
              color: state._fileFindOpen ? scheme.primary : null,
            ),
          ),
        ),
        Tooltip(
          message: 'Go to Definition',
          child: IconButton(
            visualDensity: VisualDensity.compact,
            iconSize: 16,
            onPressed: () =>
                state._runSymbolLookup(context, ctrl, definitionsOnly: true),
            icon: const Icon(Icons.travel_explore_rounded),
          ),
        ),
        Tooltip(
          message: state._splitFileUri == null
              ? 'Pin file in split view'
              : 'Close split file view',
          child: IconButton(
            visualDensity: VisualDensity.compact,
            iconSize: 16,
            onPressed: () => state._update(() {
              if (state._splitFileUri == null) {
                state._splitFileUri = ctrl.openedFileUri;
                state._splitFileContent = state._editorCtrl.text;
              } else {
                state._splitFileUri = null;
                state._splitFileContent = '';
              }
            }),
            icon: Icon(
              Icons.vertical_split_outlined,
              color: state._splitFileUri != null ? scheme.primary : null,
            ),
          ),
        ),
        if (ctrl.openedFileDirty)
          FilledButton.tonal(
            onPressed: ctrl.savingOpenedFile ? null : ctrl.saveOpenedFile,
            style: FilledButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 10),
            ),
            child: const Text('Save'),
          ),
      ],
    );
  }

  Widget _findBar(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final searchPattern = state._editorCtrl.searchPattern;
    return Container(
      color: scheme.surfaceContainerLow,
      padding: const EdgeInsets.fromLTRB(10, 4, 8, 6),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: state._findCtrl,
                  focusNode: state._findFocusNode,
                  style: Theme.of(context).textTheme.bodySmall,
                  onChanged: (v) {
                    state._editorCtrl.searchQuery = v;
                    state._update(() {});
                  },
                  decoration: const InputDecoration(
                    hintText: 'Find in file…',
                    isDense: true,
                    border: InputBorder.none,
                  ),
                ),
              ),
              if (searchPattern != null)
                Text(
                  '${searchPattern.allMatches(state._editorCtrl.text).length} hits',
                  style: Theme.of(context).textTheme.labelSmall
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
              IconButton(
                tooltip: 'Close find and replace',
                visualDensity: VisualDensity.compact,
                iconSize: 16,
                onPressed: () {
                  state._findCtrl.clear();
                  state._editorCtrl.searchQuery = '';
                  state._update(() => state._fileFindOpen = false);
                },
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
          if (state._editMode) _replaceBar(context),
        ],
      ),
    );
  }

  Widget _replaceBar(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => Row(
      children: [
        Expanded(
          child: TextField(
            controller: state._replaceCtrl,
            style: Theme.of(context).textTheme.bodySmall,
            decoration: const InputDecoration(
              hintText: 'Replace with…',
              isDense: true,
              border: InputBorder.none,
            ),
          ),
        ),
        ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: (constraints.maxWidth - 64).clamp(0, double.infinity),
          ),
          child: Wrap(
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              TextButton(
                onPressed: () => state._replaceInFile(all: false),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                child: const Text('Replace'),
              ),
              TextButton(
                onPressed: () => state._replaceInFile(all: true),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                child: const Text('All'),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _fileContent(BuildContext context) {
    return switch (ctrl.openedFileKind) {
      FilePreviewKind.image => state._buildImagePreview(
        context,
        fileUriToPath(ctrl.openedFileUri!),
        ctrl.openedFileSizeBytes,
      ),
      FilePreviewKind.binary => state._buildBinaryFileCard(
        context,
        fileUriToPath(ctrl.openedFileUri!),
        ctrl.openedFileSizeBytes,
      ),
      FilePreviewKind.markdown || FilePreviewKind.notebook
          when state._previewMode =>
        state._buildRichFilePreview(
          context,
          ctrl.openedFileUri!,
          state._editorCtrl.text,
          ctrl.settings.codeFontSize,
        ),
      _ =>
        !state._editMode
            ? HighlightedCodeViewer(
                key: ValueKey(ctrl.openedFileUri),
                content: state._editorCtrl.text,
                filePath: fileUriToPath(ctrl.openedFileUri!),
                fontSize: ctrl.settings.codeFontSize - 0.5,
                highlightStartLine: ctrl.openedFileHighlightStart,
                highlightEndLine: ctrl.openedFileHighlightEnd,
                addedLineNumbers: state._addedLinesForUri(
                  ctrl,
                  ctrl.openedFileUri!,
                ),
                onStartLineComment: () {
                  state._fileCommentTarget = ctrl.captureChatDraft();
                },
                onAddLineComment: (lineNo, comment) {
                  final fsPath = fileUriToPath(ctrl.openedFileUri!);
                  final note = '@$fsPath#L$lineNo $comment';
                  final added = ctrl.appendToChatDraft(
                    note,
                    target: state._fileCommentTarget,
                  );
                  if (added && context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          'Added comment on line $lineNo to chat draft',
                        ),
                        duration: const Duration(seconds: 2),
                      ),
                    );
                  }
                },
              )
            : Focus(
                onKeyEvent: (node, event) {
                  if (event is! KeyDownEvent ||
                      state.widget.activeTab != InspectorTab.files) {
                    return KeyEventResult.ignored;
                  }
                  final keyboard = HardwareKeyboard.instance;
                  if ((keyboard.isControlPressed && !keyboard.isAltPressed) ||
                      keyboard.isMetaPressed) {
                    if (event.logicalKey == LogicalKeyboardKey.keyS) {
                      ctrl.saveOpenedFile();
                      return KeyEventResult.handled;
                    }
                    if (event.logicalKey == LogicalKeyboardKey.keyF) {
                      state._openFileFind();
                      return KeyEventResult.handled;
                    }
                    return KeyEventResult.ignored;
                  }
                  if (isImeComposing(state._editorCtrl.value)) {
                    return KeyEventResult.ignored;
                  }
                  if (event.logicalKey == LogicalKeyboardKey.tab) {
                    final before = state._editorCtrl.text;
                    if (keyboard.isShiftPressed) {
                      state._editorCtrl.outdent();
                    } else {
                      state._editorCtrl.insertTab();
                    }
                    if (state._editorCtrl.text != before) {
                      ctrl.updateOpenedFileContent(state._editorCtrl.text);
                    }
                    return KeyEventResult.handled;
                  }
                  if (event.logicalKey == LogicalKeyboardKey.enter ||
                      event.logicalKey == LogicalKeyboardKey.numpadEnter) {
                    final before = state._editorCtrl.text;
                    state._editorCtrl.insertNewlineWithAutoIndent();
                    if (state._editorCtrl.text != before) {
                      ctrl.updateOpenedFileContent(state._editorCtrl.text);
                    }
                    return KeyEventResult.handled;
                  }
                  final ch = event.character;
                  if (ch != null && state._editorCtrl.tryAutoClosePair(ch)) {
                    ctrl.updateOpenedFileContent(state._editorCtrl.text);
                    return KeyEventResult.handled;
                  }
                  return KeyEventResult.ignored;
                },
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: TextField(
                    controller: state._editorCtrl,
                    focusNode: state._editorFocusNode,
                    onChanged: ctrl.updateOpenedFileContent,
                    expands: true,
                    maxLines: null,
                    minLines: null,
                    textAlignVertical: TextAlignVertical.top,
                    style: TextStyle(
                      fontFamily: kCodeFontFamily,
                      fontSize: ctrl.settings.codeFontSize - 0.5,
                      height: 1.45,
                    ),
                    decoration: const InputDecoration(border: InputBorder.none),
                  ),
                ),
              ),
    };
  }

  Widget _splitFile(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          color: scheme.surfaceContainerLow,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  p.basename(fileUriToPath(state._splitFileUri!)),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall
                      ?.copyWith(fontFamily: kCodeFontFamily),
                ),
              ),
              InkWell(
                onTap: () => state._update(() {
                  state._splitFileUri = null;
                  state._splitFileContent = '';
                }),
                child: const Icon(Icons.close_rounded, size: 14),
              ),
            ],
          ),
        ),
        Expanded(
          child: HighlightedCodeViewer(
            content: state._splitFileContent,
            filePath: fileUriToPath(state._splitFileUri!),
            fontSize: ctrl.settings.codeFontSize - 0.5,
          ),
        ),
      ],
    );
  }
}

class _NotebookCell extends StatelessWidget {
  const _NotebookCell({
    required this.cell,
    required this.codeFontSize,
    required this.onOpenFile,
  });

  final Map<String, dynamic> cell;
  final double codeFontSize;
  final ValueChanged<String> onOpenFile;

  static final RegExp _ansiRe = RegExp(
    r'\x1B\[[0-?]*[ -/]*[@-~]|\x1B\][^\x07]*\x07',
  );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final type = cell['cell_type']?.toString() ?? 'code';
    final rawSrc = cell['source'];
    final src = rawSrc is List
        ? rawSrc.map((e) => e.toString()).join()
        : (rawSrc?.toString() ?? '');
    if (type == 'markdown') {
      return AgyMarkdownView(
        data: src,
        codeFontSize: codeFontSize,
        onOpenFile: onOpenFile,
      );
    }
    final execCount = cell['execution_count'];
    final outputs = cell['outputs'] as List<dynamic>? ?? const [];
    final outText = StringBuffer();
    final errText = StringBuffer();
    final outImages = <Uint8List>[];
    for (final o in outputs.whereType<Map<String, dynamic>>()) {
      if (o['output_type'] == 'error') {
        final ename = o['ename']?.toString() ?? 'Error';
        final evalue = o['evalue']?.toString() ?? '';
        errText.writeln('$ename: $evalue');
        final tb = o['traceback'] as List<dynamic>? ?? const [];
        for (final line in tb) {
          errText.writeln(line.toString().replaceAll(_ansiRe, ''));
        }
        continue;
      }
      final t = o['text'];
      if (t is List) {
        outText.write(t.map((e) => e.toString()).join());
      } else if (t is String) {
        outText.write(t);
      }
      final data = o['data'];
      if (data is Map) {
        final tp = data['text/plain'];
        if (tp != null) {
          outText.write(tp is List ? tp.join() : tp.toString());
        }
        final rawImg = data['image/png'] ?? data['image/jpeg'];
        if (rawImg != null) {
          final b64 = (rawImg is List ? rawImg.join() : rawImg.toString())
              .replaceAll(RegExp(r'\s+'), '');
          try {
            outImages.add(base64Decode(b64));
          } catch (e) {
            reportCaughtError('NOTEBOOK_IMAGE', e, null, 'DEBUG');
          }
        }
      }
    }
    return ExpressiveCard(
      color: scheme.surfaceContainerLow,
      corner: ExpressiveShape.medium,
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'In [${execCount ?? ' '}]',
            style: textTheme.labelSmall?.copyWith(
              color: scheme.primary,
              fontFamily: kCodeFontFamily,
            ),
          ),
          const SizedBox(height: 4),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SelectableText.rich(
              highlightCodeBlock(
                src.trimRight(),
                brightness: Theme.of(context).brightness,
                language: 'python',
                baseStyle: TextStyle(
                  fontFamily: kCodeFontFamily,
                  fontSize: codeFontSize - 0.5,
                  height: 1.4,
                ),
              ),
            ),
          ),
          if (outText.isNotEmpty ||
              errText.isNotEmpty ||
              outImages.isNotEmpty) ...[
            Divider(
              height: 16,
              color: scheme.outlineVariant.withValues(alpha: 0.35),
            ),
            if (outText.isNotEmpty)
              SelectableText(
                outText.toString().trimRight(),
                style: TextStyle(
                  fontFamily: kCodeFontFamily,
                  fontSize: codeFontSize - 1,
                  color: scheme.onSurfaceVariant,
                  height: 1.35,
                ),
              ),
            if (errText.isNotEmpty)
              SelectableText(
                errText.toString().trimRight(),
                style: TextStyle(
                  fontFamily: kCodeFontFamily,
                  fontSize: codeFontSize - 1,
                  color: scheme.error,
                  height: 1.35,
                ),
              ),
            for (final bytes in outImages)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.memory(bytes, fit: BoxFit.contain),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
