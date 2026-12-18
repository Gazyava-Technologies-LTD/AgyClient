part of 'inspector_panel.dart';

class _InspectorReviewTab extends StatelessWidget {
  const _InspectorReviewTab(this.ctrl, this.state);

  final AgyController ctrl;
  final _InspectorPanelState state;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      ctrl.conversationChanges,
      ctrl.workspaceChanges,
      ctrl.settingsChanges,
    ]),
    builder: (context, _) => _buildContent(context),
  );

  Widget _buildContent(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final allDiffs = ctrl.activeDiffs;
    final snapshotsByUri = {for (final d in allDiffs) d.uri: _snapshotOf(d)};
    state._acceptedDiffsByUri.removeWhere((uri, snapshot) {
      if (snapshotsByUri[uri] == snapshot) return false;
      state._collapsedDiffUris.remove(uri);
      return true;
    });

    if (allDiffs.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'No file diffs in the active conversation yet.',
            textAlign: TextAlign.center,
            style: textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    }

    final turns = state._collectReviewTurns(ctrl);
    final selectedTurn = state._selectedTurnStepIndex == null
        ? null
        : turns
              .where((t) => t.stepIndex == state._selectedTurnStepIndex)
              .firstOrNull;
    final visibleDiffs = selectedTurn == null
        ? allDiffs
        : allDiffs.where((d) {
            final norm = fileUriToPath(d.uri)
                .replaceAll('\\', '/')
                .toLowerCase();
            return selectedTurn.fileUris.contains(norm);
          }).toList();
    final diffs = visibleDiffs.isNotEmpty ? visibleDiffs : allDiffs;

    final activeUri = diffs.any((d) => d.uri == state._selectedDiffUri)
        ? state._selectedDiffUri!
        : diffs.first.uri;
    final allCollapsed = diffs.every(
      (d) => state._collapsedDiffUris.contains(d.uri),
    );

    final reviewFiles = diffs.map((d) {
      final fsPath = fileUriToPath(d.uri);
      final relDir = state._relativeDirFor(d.uri, ctrl);
      final isImg =
          AgyController.classifyFilePreviewKind(fsPath) ==
          FilePreviewKind.image;
      if (isImg) {
        // The text diff RPC has no exact binary snapshots from the agent edit.
        Uint8List? diskBytes;
        try {
          final f = File(fsPath);
          if (f.existsSync()) diskBytes = f.readAsBytesSync();
        } catch (e) {
          reportCaughtError('REVIEW_IMAGE', e, null, 'DEBUG');
        }
        return ReviewDiffFile(
          uri: d.uri,
          filePath: fsPath,
          fileName: d.displayName,
          displayDir: relDir,
          diff: const ComputedDiff(rawRows: [], addedCount: 0, removedCount: 0),
          collapsed: state._collapsedDiffUris.contains(d.uri),
          accepted: state._acceptedDiffsByUri.containsKey(d.uri),
          customCardBuilder: (_) => VisualImageDiffCard(
            filePath: fsPath,
            fileName: d.displayName,
            displayDir: relDir,
            afterBytes: diskBytes,
            beforeUnavailable: true,
            afterLabel: 'On disk',
            onOpenFile: () {
              ctrl.openFile(d.uri);
              state.widget.onTabChanged(InspectorTab.files);
            },
          ),
        );
      }
      final asyncDiff = state._cachedDiffOrScheduleAsync(d);
      return ReviewDiffFile(
        uri: d.uri,
        filePath: fsPath,
        fileName: d.displayName,
        displayDir: relDir,
        diff:
            asyncDiff ??
            const ComputedDiff(rawRows: [], addedCount: 0, removedCount: 0),
        loading: asyncDiff == null,
        collapsed: state._collapsedDiffUris.contains(d.uri),
        accepted: state._acceptedDiffsByUri.containsKey(d.uri),
      );
    }).toList();

    var reviewTotalAdded = 0;
    var reviewTotalRemoved = 0;
    for (final rf in reviewFiles) {
      reviewTotalAdded += rf.diff.addedCount;
      reviewTotalRemoved += rf.diff.removedCount;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _toolbar(
          context,
          turns,
          selectedTurn?.label,
          allDiffs.length,
          reviewTotalAdded,
          reviewTotalRemoved,
          diffs,
          allCollapsed,
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final showSidebar =
                  state._showReviewSidebar && constraints.maxWidth >= 520;
              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: _diffList(
                      context,
                      reviewFiles,
                      diffs,
                      snapshotsByUri,
                      showSidebar,
                    ),
                  ),
                  if (showSidebar) _agentEdits(context, diffs, activeUri),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _toolbar(
    BuildContext context,
    List<({int stepIndex, String label, Set<String> fileUris})> turns,
    String? turnLabel,
    int fileCount,
    int reviewTotalAdded,
    int reviewTotalRemoved,
    List<FileDiffItem> diffs,
    bool allCollapsed,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 2, 10, 8),
      child: Wrap(
        spacing: 4,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          _turnSelector(context, turns, turnLabel, fileCount),
          if (reviewTotalAdded > 0 || reviewTotalRemoved > 0) ...[
            const SizedBox(width: 8),
            Text(
              '+$reviewTotalAdded',
              style: textTheme.labelSmall?.copyWith(
                fontFamily: 'Consolas',
                fontWeight: FontWeight.w600,
                color: const Color(0xFF4CAF50),
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(width: 4),
            Text(
              '-$reviewTotalRemoved',
              style: textTheme.labelSmall?.copyWith(
                fontFamily: 'Consolas',
                fontWeight: FontWeight.w600,
                color: scheme.error,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
          const SizedBox(width: 8),
          _commitButton(context),
          const SizedBox(width: 4),
          IconButton(
            tooltip: state._expandAllDiffHunks
                ? 'Collapse unchanged lines'
                : 'Expand all lines',
            visualDensity: VisualDensity.compact,
            iconSize: 16,
            onPressed: () => state._update(
              () => state._expandAllDiffHunks = !state._expandAllDiffHunks,
            ),
            icon: Icon(
              state._expandAllDiffHunks
                  ? Icons.unfold_less_rounded
                  : Icons.unfold_more_rounded,
              color: state._expandAllDiffHunks
                  ? scheme.primary
                  : scheme.onSurfaceVariant,
            ),
          ),
          IconButton(
            tooltip: allCollapsed ? 'Expand all files' : 'Collapse all files',
            visualDensity: VisualDensity.compact,
            iconSize: 16,
            onPressed: () => state._update(() {
              if (allCollapsed) {
                state._collapsedDiffUris.clear();
              } else {
                state._collapsedDiffUris.addAll(diffs.map((d) => d.uri));
              }
            }),
            icon: Icon(
              allCollapsed
                  ? Icons.expand_more_rounded
                  : Icons.expand_less_rounded,
              color: scheme.onSurfaceVariant,
            ),
          ),
          IconButton(
            tooltip: state._showReviewSidebar
                ? 'Hide Agent Edits sidebar'
                : 'Show Agent Edits sidebar',
            visualDensity: VisualDensity.compact,
            iconSize: 16,
            onPressed: () => state._update(
              () => state._showReviewSidebar = !state._showReviewSidebar,
            ),
            icon: Icon(
              Icons.view_sidebar_outlined,
              color: state._showReviewSidebar
                  ? scheme.primary
                  : scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _turnSelector(
    BuildContext context,
    List<({int stepIndex, String label, Set<String> fileUris})> turns,
    String? turnLabel,
    int fileCount,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 180),
      child: PopupMenuButton<int?>(
        tooltip: 'Filter changes by turn',
        padding: EdgeInsets.zero,
        onSelected: (val) =>
            state._update(() => state._selectedTurnStepIndex = val),
        itemBuilder: (_) => [
          PopupMenuItem<int?>(
            value: null,
            child: Text('Uncommitted ($fileCount files)'),
          ),
          for (final t in turns.reversed)
            PopupMenuItem<int?>(
              value: t.stepIndex,
              child: Text(
                t.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: scheme.surfaceContainer,
            borderRadius: ExpressiveShape.radius(ExpressiveShape.small),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  turnLabel ?? 'Uncommitted',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.labelSmall?.copyWith(
                    color: scheme.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 15,
                color: scheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _commitButton(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Material(
      color: scheme.primary,
      borderRadius: BorderRadius.circular(999),
      clipBehavior: Clip.antiAlias,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            onTap: () => state._showQuickCommitDialog(context, ctrl),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 5, 8, 5),
              child: Text(
                'Commit',
                style: textTheme.labelSmall?.copyWith(
                  color: scheme.onPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          Container(
            width: 1,
            height: 16,
            color: scheme.onPrimary.withValues(alpha: 0.25),
          ),
          PopupMenuButton<String>(
            tooltip: 'Commit & Git options',
            padding: EdgeInsets.zero,
            onSelected: (action) {
              if (action == 'commit') {
                state._showQuickCommitDialog(context, ctrl);
              } else if (action == 'git') {
                state.widget.onTabChanged(InspectorTab.git);
              } else if (action == 'refresh') {
                ctrl.refreshActiveDiffs();
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'commit', child: Text('Commit changes…')),
              PopupMenuItem(value: 'git', child: Text('Open Git panel')),
              PopupMenuItem(value: 'refresh', child: Text('Refresh diffs')),
            ],
            child: Padding(
              padding: const EdgeInsets.fromLTRB(5, 5, 7, 5),
              child: Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 14,
                color: scheme.onPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _diffList(
    BuildContext context,
    List<ReviewDiffFile> reviewFiles,
    List<FileDiffItem> diffs,
    Map<String, _ReviewDiffSnapshot> snapshotsByUri,
    bool showSidebar,
  ) {
    return RepaintBoundary(
      child: VirtualizedReviewDiffList(
        key: state._reviewListKey,
        scrollController: state._diffScrollCtrl,
        files: reviewFiles,
        fontSize: ctrl.settings.codeFontSize - 0.5,
        expandAllHunks: state._expandAllDiffHunks,
        padding: EdgeInsets.fromLTRB(10, 0, showSidebar ? 6 : 10, 14),
        onToggleFileCollapse: (uri) => state._update(() {
          if (state._collapsedDiffUris.contains(uri)) {
            state._collapsedDiffUris.remove(uri);
          } else {
            state._collapsedDiffUris.add(uri);
          }
        }),
        onAcceptFile: (uri) => state._update(() {
          final snapshot = snapshotsByUri[uri];
          if (snapshot == null) return;
          if (state._acceptedDiffsByUri.remove(uri) == null) {
            state._acceptedDiffsByUri[uri] = snapshot;
            state._collapsedDiffUris.add(uri);
          }
        }),
        onRevertFile: (uri) async {
          final target = diffs.where((d) => d.uri == uri).firstOrNull;
          if (target == null) return;
          final confirmed = await showDialog<bool>(
            context: context,
            builder: (dCtx) => AlertDialog(
              title: Text('Revert ${target.displayName}?'),
              content: const Text(
                'This restores the file on disk to its state before the agent edited it.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dCtx).pop(false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () => Navigator.of(dCtx).pop(true),
                  child: const Text('Revert'),
                ),
              ],
            ),
          );
          if (confirmed == true) {
            final ok = await ctrl.revertFileDiff(target);
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    ok
                        ? 'Reverted ${target.displayName}'
                        : ctrl.lastError ?? 'Revert failed',
                  ),
                  duration: const Duration(seconds: 2),
                ),
              );
            }
          }
        },
        onRevertHunk: (uri, hunkIdx) async {
          final target = diffs.where((d) => d.uri == uri).firstOrNull;
          if (target == null) return;
          final patched = revertReviewHunkContent(target, hunkIdx);
          final ok = await ctrl.revertFileDiff(target, patched: patched);
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  ok
                      ? 'Reverted hunk ${hunkIdx + 1} in ${target.displayName}'
                      : ctrl.lastError ?? 'Revert failed',
                ),
                duration: const Duration(seconds: 2),
              ),
            );
          }
        },
        onOpenFile: (uri) {
          ctrl.openFile(uri);
          state.widget.onTabChanged(InspectorTab.files);
        },
        onCopyPath: (fsPath) {
          Clipboard.setData(ClipboardData(text: fsPath));
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Path copied to clipboard'),
                duration: Duration(seconds: 2),
              ),
            );
          }
        },
        onStartLineComment: () {
          state._reviewCommentTarget = ctrl.captureChatDraft();
        },
        onAddLineComment: (uri, fsPath, lineNo, comment) {
          final note = '@$fsPath#L$lineNo $comment';
          final added = ctrl.appendToChatDraft(
            note,
            target: state._reviewCommentTarget,
          );
          final fileName = p.basename(fsPath);
          if (added && context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  'Added review comment on $fileName:$lineNo to chat draft',
                ),
                duration: const Duration(seconds: 2),
              ),
            );
          }
        },
      ),
    );
  }

  Widget _agentEdits(
    BuildContext context,
    List<FileDiffItem> diffs,
    String activeUri,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Container(
      width: 196,
      padding: const EdgeInsets.fromLTRB(4, 2, 10, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 2, 8, 6),
            child: Text(
              'Agent Edits',
              style: textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: diffs.length,
              itemBuilder: (context, i) {
                final d = diffs[i];
                final isSelected = d.uri == activeUri;
                final badge = fileTypeBadge(d.uri, scheme);
                final relDir = state._relativeDirFor(d.uri, ctrl);
                final shortDir = relDir.length > 16
                    ? '…${relDir.substring(relDir.length - 14)}'
                    : relDir;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Material(
                    color: isSelected
                        ? scheme.secondaryContainer.withValues(alpha: 0.7)
                        : Colors.transparent,
                    borderRadius: ExpressiveShape.radius(ExpressiveShape.small),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () {
                        state._update(() {
                          state._selectedDiffUri = d.uri;
                          state._collapsedDiffUris.remove(d.uri);
                        });
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          state._scrollToDiffFile(d.uri);
                        });
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 6,
                        ),
                        child: Row(
                          children: [
                            Icon(badge.icon, size: 13, color: badge.color),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Row(
                                children: [
                                  Flexible(
                                    flex: 2,
                                    child: Text(
                                      d.displayName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: textTheme.labelSmall?.copyWith(
                                        color: isSelected
                                            ? scheme.onSecondaryContainer
                                            : scheme.onSurface,
                                        fontWeight: isSelected
                                            ? FontWeight.w600
                                            : FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                  if (shortDir.isNotEmpty) ...[
                                    const SizedBox(width: 5),
                                    Flexible(
                                      child: Text(
                                        shortDir,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: textTheme.labelSmall?.copyWith(
                                          fontSize: 10.5,
                                          color: scheme.onSurfaceVariant
                                              .withValues(alpha: 0.7),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(width: 4),
                            Builder(
                              builder: (_) {
                                final isNew = d.isNewFile;
                                final isDel =
                                    d.modifiedContent.isEmpty &&
                                    d.originalContent.isNotEmpty;
                                final letter = isNew
                                    ? 'U'
                                    : (isDel ? 'D' : 'M');
                                final color = isNew
                                    ? const Color(0xFF4CAF50)
                                    : (isDel
                                          ? scheme.error
                                          : const Color(0xFFE6A23C));
                                return Text(
                                  letter,
                                  style: textTheme.labelSmall?.copyWith(
                                    fontFamily: 'Consolas',
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: color,
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
