part of 'inspector_panel.dart';

class _InspectorGitTab extends StatelessWidget {
  const _InspectorGitTab(this.ctrl, this.state);

  final AgyController ctrl;
  final _InspectorPanelState state;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      ctrl.workspaceChanges,
      ctrl.serverChanges,
      ctrl.settingsChanges,
    ]),
    builder: (context, _) => _buildContent(context),
  );

  Widget _buildContent(BuildContext context) {
    final vcs = ctrl.vcsState;
    final generation = ctrl.workspaceGeneration;
    bool isCurrent() =>
        state.mounted &&
        state.widget.controller == ctrl &&
        generation == ctrl.workspaceGeneration;
    if (vcs.repoPath.isNotEmpty &&
        !state._gitMetaRequested &&
        !state._gitBusy) {
      state._gitMetaRequested = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (isCurrent()) state._refreshGitMeta(ctrl);
      });
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
      children: [
        ExpressiveCard(
          color: Theme.of(context).colorScheme.surface,
          corner: ExpressiveShape.large,
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _branchSelector(context, vcs, isCurrent),
              if (vcs.currentRef.isNotEmpty) ...[
                const SizedBox(height: 8),
                _remoteActions(context, isCurrent),
              ],
              const SizedBox(height: 10),
              ..._commitControls(context, isCurrent),
            ],
          ),
        ),
        if (state._gitInlineDiffPath != null) ...[
          const SizedBox(height: 10),
          _inlineDiff(context),
        ],
        ..._changedFiles(context, vcs, isCurrent),
        if (state._gitCommits.isNotEmpty) ..._recentCommits(context),
        if (vcs.repoPath.isNotEmpty)
          ..._worktreeSection(context, vcs, isCurrent),
      ],
    );
  }

  Widget _branchSelector(
    BuildContext context,
    VcsState vcs,
    bool Function() isCurrent,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      spacing: 8,
      children: [
        const ExpressiveIconBadge(
          icon: Icons.account_tree_rounded,
          size: 32,
          iconSize: 18,
        ),
        Expanded(
          child: PopupMenuButton<String>(
            tooltip: 'Switch or manage branches',
            position: PopupMenuPosition.under,
            onSelected: (val) async {
              if (!isCurrent()) return;
              if (val == '__create__') {
                await state._showCreateBranchDialog(context, ctrl);
              } else if (val.startsWith('del:')) {
                final b = val.substring(4);
                await state._runGitAction(
                  context,
                  ctrl,
                  'Delete branch $b',
                  () => ctrl.gitDeleteBranch(b),
                );
              } else {
                await state._runGitAction(
                  context,
                  ctrl,
                  'Checkout $val',
                  () => ctrl.gitCheckoutBranch(val),
                );
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(
                value: '__create__',
                child: Row(
                  children: [
                    Icon(Icons.add_rounded, size: 16),
                    SizedBox(width: 8),
                    Expanded(child: Text('New branch…')),
                  ],
                ),
              ),
              const PopupMenuDivider(),
              for (final b in state._gitBranches)
                PopupMenuItem(
                  value: b.name,
                  child: Row(
                    children: [
                      Icon(
                        b.isCurrent
                            ? Icons.check_rounded
                            : Icons.account_tree_outlined,
                        size: 15,
                      ),
                      const SizedBox(width: 8),
                      Expanded(child: Text(b.name)),
                    ],
                  ),
                ),
            ],
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    vcs.currentRef.isNotEmpty
                        ? vcs.currentRef
                        : 'No Git repo detected',
                    maxLines: vcs.currentRef.isEmpty ? 2 : 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                if (vcs.currentRef.isNotEmpty) ...[
                  const SizedBox(width: 4),
                  Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 16,
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ],
            ),
          ),
        ),
        if (vcs.currentRef.isNotEmpty)
          Tooltip(
            message: '${vcs.commitsAhead} ahead, ${vcs.commitsBehind} behind',
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: scheme.surfaceContainer,
                borderRadius: ExpressiveShape.radius(ExpressiveShape.full),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Text(
                  '↑${vcs.commitsAhead} ↓${vcs.commitsBehind}',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _remoteActions(BuildContext context, bool Function() isCurrent) {
    return ChipTheme(
      data: ChipTheme.of(context).copyWith(
        labelStyle: Theme.of(context).textTheme.labelMedium,
        labelPadding: const EdgeInsets.symmetric(horizontal: 4),
      ),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          ActionChip(
            visualDensity: VisualDensity.compact,
            avatar: const Icon(Icons.sync_rounded, size: 14),
            label: const Text('Fetch'),
            onPressed: state._gitBusy
                ? null
                : () {
                    if (isCurrent()) {
                      state._runGitAction(context, ctrl, 'Fetch', ctrl.gitFetch);
                    }
                  },
          ),
          ActionChip(
            visualDensity: VisualDensity.compact,
            avatar: const Icon(Icons.download_rounded, size: 14),
            label: const Text('Pull'),
            onPressed: state._gitBusy
                ? null
                : () {
                    if (isCurrent()) {
                      state._runGitAction(context, ctrl, 'Pull', ctrl.gitPull);
                    }
                  },
          ),
          ActionChip(
            visualDensity: VisualDensity.compact,
            avatar: const Icon(Icons.upload_rounded, size: 14),
            label: const Text('Push'),
            onPressed: state._gitBusy
                ? null
                : () {
                    if (isCurrent()) {
                      state._runGitAction(context, ctrl, 'Push', ctrl.gitPush);
                    }
                  },
          ),
          ActionChip(
            visualDensity: VisualDensity.compact,
            avatar: const Icon(Icons.inventory_2_outlined, size: 14),
            label: const Text('Stash'),
            onPressed: state._gitBusy
                ? null
                : () {
                    if (isCurrent()) {
                      state._runGitAction(
                        context,
                        ctrl,
                        'Stash',
                        ctrl.gitStashPush,
                      );
                    }
                  },
          ),
          ActionChip(
            visualDensity: VisualDensity.compact,
            avatar: const Icon(Icons.unarchive_outlined, size: 14),
            label: const Text('Pop'),
            onPressed: state._gitBusy
                ? null
                : () {
                    if (isCurrent()) {
                      state._runGitAction(
                        context,
                        ctrl,
                        'Stash pop',
                        ctrl.gitStashPop,
                      );
                    }
                  },
          ),
        ],
      ),
    );
  }

  List<Widget> _commitControls(
    BuildContext context,
    bool Function() isCurrent,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return [
      Material(
        color: scheme.surfaceContainerLow,
        borderRadius: ExpressiveShape.radius(ExpressiveShape.medium),
        child: TextField(
          controller: state._commitCtrl,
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
              onPressed: ctrl.serverStatus.isRunning && !state._gitBusy
                  ? () async {
                      if (!isCurrent()) return;
                      state._update(() => state._gitBusy = true);
                      var ok = false;
                      String? err;
                      try {
                        ok = await ctrl.gitCommit(state._commitCtrl.text);
                        if (!ok) {
                          err = ctrl.lastError ?? 'Commit failed';
                        }
                      } catch (e) {
                        err = e.toString();
                      } finally {
                        if (state.mounted) {
                          state._update(() => state._gitBusy = false);
                        }
                      }
                      if (!isCurrent()) return;
                      if (ok) {
                        state._commitCtrl.clear();
                        await state._refreshGitMeta(ctrl);
                      } else if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              'Commit failed: ${err ?? 'unknown error'}',
                            ),
                            duration: const Duration(seconds: 3),
                          ),
                        );
                      }
                    }
                  : null,
              child: const Text('Commit'),
            ),
          ),
          const SizedBox(width: 8),
          IconButton.filledTonal(
            tooltip: 'Generate commit message',
            style: IconButton.styleFrom(minimumSize: const Size.square(48)),
            onPressed: ctrl.serverStatus.isRunning && !state._gitBusy
                ? () async {
                    if (!isCurrent()) return;
                    try {
                      final msg = await ctrl.generateCommitMessage();
                      if (isCurrent() && msg != null && msg.isNotEmpty) {
                        state._commitCtrl.text = msg;
                      }
                    } catch (e) {
                      reportCaughtError('GEN_COMMIT_MSG', e);
                    }
                  }
                : null,
            icon: const Icon(Icons.auto_awesome_rounded, size: 18),
          ),
        ],
      ),
    ];
  }

  Widget _inlineDiff(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: 240,
      child: Material(
        color: scheme.surface,
        borderRadius: ExpressiveShape.radius(ExpressiveShape.large),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            Container(
              color: scheme.surfaceContainer,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Diff: ${state._gitInlineDiffPath}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelSmall
                          ?.copyWith(fontFamily: kCodeFontFamily),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close inline diff',
                    visualDensity: VisualDensity.compact,
                    iconSize: 16,
                    onPressed: () => state._update(() {
                      state._gitInlineDiffRequest++;
                      state._gitInlineDiffPath = null;
                    }),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            Expanded(
              child: state._gitInlineDiffMessage != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          state._gitInlineDiffMessage!,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    )
                  : UnifiedDiffViewer(
                      filePath: state._gitInlineDiffPath!,
                      original: state._gitInlineDiffOrig,
                      modified: state._gitInlineDiffMod,
                      fontSize: ctrl.settings.codeFontSize - 0.5,
                    ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _changedFiles(
    BuildContext context,
    VcsState vcs,
    bool Function() isCurrent,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return [
      if (vcs.stagedChanges.isNotEmpty)
        ..._stagedFiles(context, vcs, isCurrent),
      if (vcs.workingChanges.isNotEmpty) ...[
        ExpressiveSectionHeader('Changes (${vcs.workingChanges.length})'),
        ExpressiveGroup(
          outerCorner: ExpressiveShape.large,
          children: [
            for (final c in vcs.workingChanges)
              ExpressiveGroupTile(
                color: scheme.surface,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                onTap: () => state._openGitInlineDiff(ctrl, vcs, c),
                child: Row(
                  children: [
                    Expanded(child: _changePath(context, c.path)),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      iconSize: 15,
                      tooltip: 'Discard changes',
                      onPressed: () => state._runGitAction(
                        context,
                        ctrl,
                        'Discard ${p.basename(c.path)}',
                        () => ctrl.gitDiscardFile(
                          c.path,
                          snapshot: vcs,
                          confirmDelete: () async {
                            if (!context.mounted) return false;
                            return await showDialog<bool>(
                                  context: context,
                                  builder: (dialog) => AlertDialog(
                                    title: const Text('Delete untracked file?'),
                                    content: Text(
                                      'Git cannot restore ${c.path}.',
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.pop(dialog, false),
                                        child: const Text('Cancel'),
                                      ),
                                      FilledButton(
                                        onPressed: () =>
                                            Navigator.pop(dialog, true),
                                        child: const Text('Delete'),
                                      ),
                                    ],
                                  ),
                                ) ??
                                false;
                          },
                        ),
                      ),
                      icon: Icon(Icons.undo_rounded, color: scheme.error),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      iconSize: 16,
                      tooltip: 'Stage',
                      onPressed: state._gitBusy
                          ? null
                          : () async {
                              if (!isCurrent()) return;
                              var ok = false;
                              String? err;
                              try {
                                ok = await ctrl.gitStage(c.path, snapshot: vcs);
                                if (!ok) err = ctrl.lastError;
                              } catch (e) {
                                err = e.toString();
                              }
                              if (!isCurrent()) return;
                              if (!ok && err != null && context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text('Stage failed: $err'),
                                    duration: const Duration(seconds: 3),
                                  ),
                                );
                              }
                            },
                      icon: const Icon(Icons.add_rounded),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
    ];
  }

  List<Widget> _stagedFiles(
    BuildContext context,
    VcsState vcs,
    bool Function() isCurrent,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return [
      ExpressiveSectionHeader('Staged (${vcs.stagedChanges.length})'),
      ExpressiveGroup(
        outerCorner: ExpressiveShape.large,
        children: [
          for (final c in vcs.stagedChanges)
            ExpressiveGroupTile(
              color: scheme.surface,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              onTap: () => state._openGitInlineDiff(ctrl, vcs, c),
              child: Row(
                children: [
                  Expanded(child: _changePath(context, c.path)),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    iconSize: 16,
                    tooltip: 'Unstage',
                    onPressed: state._gitBusy
                        ? null
                        : () async {
                            if (!isCurrent()) return;
                            var ok = false;
                            String? err;
                            try {
                              ok = await ctrl.gitUnstage(c.path, snapshot: vcs);
                              if (!ok) err = ctrl.lastError;
                            } catch (e) {
                              err = e.toString();
                            }
                            if (!isCurrent()) return;
                            if (!ok && err != null && context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text('Unstage failed: $err'),
                                  duration: const Duration(seconds: 3),
                                ),
                              );
                            }
                          },
                    icon: const Icon(Icons.remove_rounded),
                  ),
                ],
              ),
            ),
        ],
      ),
    ];
  }

  Widget _changePath(BuildContext context, String path) {
    final theme = Theme.of(context);
    final directory = p.dirname(path);
    return Tooltip(
      message: path,
      excludeFromSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            p.basename(path),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium,
          ),
          if (directory != '.')
            Text(
              directory,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> _recentCommits(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    return [
      ExpressiveSectionHeader('Recent Commits (${state._gitCommits.length})'),
      ExpressiveGroup(
        outerCorner: ExpressiveShape.large,
        children: [
          for (final cm in state._gitCommits)
            ExpressiveGroupTile(
              color: scheme.surface,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Tooltip(
                    message: cm.subject,
                    excludeFromSemantics: true,
                    child: Text(
                      cm.subject,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.bodyMedium,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      Text(
                        cm.hash,
                        style: textTheme.labelSmall?.copyWith(
                          fontFamily: kCodeFontFamily,
                          color: scheme.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        cm.when,
                        style: textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
    ];
  }

  List<Widget> _worktreeSection(
    BuildContext context,
    VcsState vcs,
    bool Function() isCurrent,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return [
      Builder(
        builder: (context) {
          if (state._worktreesRepoPath != vcs.repoPath &&
              !state._loadingWorktrees) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (isCurrent()) state._loadGitWorktrees(vcs.repoPath);
            });
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: ExpressiveSectionHeader(
                      'Worktrees (${state._worktrees.length})',
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () {
                      if (isCurrent()) {
                        state._createWorktreeDialog(
                          context,
                          ctrl,
                          vcs.repoPath,
                        );
                      }
                    },
                    icon: const Icon(Icons.add_rounded, size: 15),
                    label: const Text('New'),
                  ),
                ],
              ),
              if (state._worktrees.isNotEmpty)
                ExpressiveGroup(
                  outerCorner: ExpressiveShape.large,
                  children: [
                    for (final wt in state._worktrees)
                      ExpressiveGroupTile(
                        color: scheme.surface,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        onTap: () {
                          if (isCurrent()) ctrl.openWorkspace(wt.path);
                        },
                        child: Row(
                          children: [
                            Icon(
                              Icons.account_tree_outlined,
                              size: 15,
                              color: scheme.primary,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    wt.branch.isNotEmpty
                                        ? wt.branch
                                        : p.basename(wt.path),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context).textTheme.bodySmall
                                        ?.copyWith(fontWeight: FontWeight.w600),
                                  ),
                                  Text(
                                    wt.path,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelSmall
                                        ?.copyWith(
                                          color: scheme.onSurfaceVariant,
                                          fontFamily: kCodeFontFamily,
                                        ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
            ],
          );
        },
      ),
    ];
  }
}
