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
    final workspace = ctrl.settings.activeWorkspaceUri;
    bool isCurrent() =>
        state.mounted &&
        identical(state.widget.controller, ctrl) &&
        generation == ctrl.workspaceGeneration &&
        workspace == ctrl.settings.activeWorkspaceUri;
    if (vcs.repoPath.isNotEmpty &&
        !state._gitMetaRequested &&
        !state._gitBusy) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (isCurrent() && !state._gitMetaRequested && !state._gitBusy) {
          state._gitMetaRequested = true;
          state._refreshGitMeta(ctrl);
        }
      });
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
      children: [
        _branchSelector(context, vcs, isCurrent),
        if (vcs.currentRef.isNotEmpty) ...[
          const SizedBox(height: 4),
          _remoteActions(context, isCurrent),
        ],
        const SizedBox(height: 8),
        ..._commitControls(context, isCurrent),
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
        Icon(
          Icons.account_tree_rounded,
          size: 16,
          color: scheme.onSurfaceVariant,
        ),
        Expanded(
          child: PopupMenuButton<String>(
            tooltip: 'Switch or manage branches',
            position: PopupMenuPosition.under,
            enabled: vcs.currentRef.isNotEmpty && !state._gitBusy,
            onSelected: (val) async {
              if (!context.mounted ||
                  !isCurrent() ||
                  state._gitBusy ||
                  ctrl.vcsState.currentRef.isEmpty) {
                return;
              }
              if (val == '__create__') {
                await state._showCreateBranchDialog(context, ctrl);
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
            child: Container(
              constraints: const BoxConstraints(minHeight: 32),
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
        ),
        if (vcs.currentRef.isNotEmpty)
          Tooltip(
            message: '${vcs.commitsAhead} ahead, ${vcs.commitsBehind} behind',
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: scheme.surfaceContainer,
                borderRadius: ExpressiveShape.radius(
                  ExpressiveShape.extraSmall,
                ),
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
    return [
      TextField(
        controller: state._commitCtrl,
        minLines: 1,
        maxLines: 2,
        textAlignVertical: TextAlignVertical.center,
        style: Theme.of(context).textTheme.bodySmall,
        decoration: agyFieldDecoration(context, hintText: 'Commit message…'),
      ),
      const SizedBox(height: 6),
      Row(
        children: [
          Expanded(
            child: FilledButton(
              onPressed: ctrl.serverStatus.isRunning && !state._gitBusy
                  ? () async {
                      if (!isCurrent() || state._gitBusy) return;
                      final message = state._commitCtrl.text;
                      state._update(() => state._gitBusy = true);
                      var ok = false;
                      String? err;
                      try {
                        ok = await ctrl.gitCommit(message);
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
                        if (state._commitCtrl.text == message) {
                          state._commitCtrl.clear();
                        }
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
          IconButton(
            tooltip: 'Generate commit message',
            onPressed: ctrl.serverStatus.isRunning && !state._gitBusy
                ? () async {
                    if (!isCurrent() || state._gitBusy) return;
                    final draft = state._commitCtrl.text;
                    state._update(() => state._gitBusy = true);
                    try {
                      final msg = await ctrl.generateCommitMessage();
                      if (isCurrent() &&
                          state._commitCtrl.text == draft &&
                          msg != null &&
                          msg.isNotEmpty) {
                        state._commitCtrl.text = msg;
                      }
                    } catch (e) {
                      reportCaughtError('GEN_COMMIT_MSG', e);
                    } finally {
                      if (state.mounted) {
                        state._update(() => state._gitBusy = false);
                      }
                    }
                  }
                : null,
            icon: const Icon(Icons.auto_awesome_rounded, size: 18),
          ),
        ],
      ),
    ];
  }

  Widget _inlineDiff(BuildContext context) => SizedBox(
    height: 240,
    child: Column(
      children: [
        _gitDivider(context),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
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
                    padding: const EdgeInsets.all(12),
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
  );

  List<Widget> _changedFiles(
    BuildContext context,
    VcsState vcs,
    bool Function() isCurrent,
  ) {
    return [
      if (vcs.stagedChanges.isNotEmpty)
        ..._stagedFiles(context, vcs, isCurrent),
      if (vcs.workingChanges.isNotEmpty) ...[
        ExpressiveSectionHeader('Changes (${vcs.workingChanges.length})'),
        _gitRows(context, [
          for (final change in vcs.workingChanges)
            _gitRow(
              onTap: () {
                if (isCurrent()) state._openGitInlineDiff(ctrl, vcs, change);
              },
              child: Row(
                children: [
                  Expanded(child: _changePath(context, change.path)),
                  IconButton(
                    iconSize: 15,
                    tooltip: 'Discard changes',
                    onPressed: state._gitBusy
                        ? null
                        : () => _discardFile(context, vcs, change, isCurrent),
                    style: IconButton.styleFrom(
                      foregroundColor: Theme.of(context).colorScheme.error,
                    ),
                    icon: const Icon(Icons.undo_rounded),
                  ),
                  IconButton(
                    iconSize: 16,
                    tooltip: 'Stage',
                    onPressed: state._gitBusy
                        ? null
                        : () => _changeStaging(
                            context,
                            vcs,
                            change,
                            isCurrent,
                            stage: true,
                          ),
                    icon: const Icon(Icons.add_rounded),
                  ),
                ],
              ),
            ),
        ]),
      ],
    ];
  }

  Future<void> _discardFile(
    BuildContext context,
    VcsState vcs,
    VcsChangeItem change,
    bool Function() isCurrent,
  ) async {
    if (!isCurrent() || !context.mounted || state._gitBusy) return;
    await state._runGitAction(
      context,
      ctrl,
      'Discard ${p.basename(change.path)}',
      () => ctrl.gitDiscardFile(
        change.path,
        snapshot: vcs,
        confirmDelete: () async {
          if (!isCurrent() || !context.mounted) return false;
          final confirmed = await showDialog<bool>(
            context: context,
            builder: (dialog) => AlertDialog(
              title: const Text('Delete untracked file?'),
              content: Text('Git cannot restore ${change.path}.'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialog, false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(dialog, true),
                  child: const Text('Delete'),
                ),
              ],
            ),
          );
          return confirmed == true && isCurrent();
        },
      ),
    );
  }

  List<Widget> _stagedFiles(
    BuildContext context,
    VcsState vcs,
    bool Function() isCurrent,
  ) => [
    ExpressiveSectionHeader('Staged (${vcs.stagedChanges.length})'),
    _gitRows(context, [
      for (final change in vcs.stagedChanges)
        _gitRow(
          onTap: () {
            if (isCurrent()) state._openGitInlineDiff(ctrl, vcs, change);
          },
          child: Row(
            children: [
              Expanded(child: _changePath(context, change.path)),
              IconButton(
                iconSize: 16,
                tooltip: 'Unstage',
                onPressed: state._gitBusy
                    ? null
                    : () => _changeStaging(
                        context,
                        vcs,
                        change,
                        isCurrent,
                        stage: false,
                      ),
                icon: const Icon(Icons.remove_rounded),
              ),
            ],
          ),
        ),
    ]),
  ];

  Future<void> _changeStaging(
    BuildContext context,
    VcsState vcs,
    VcsChangeItem change,
    bool Function() isCurrent, {
    required bool stage,
  }) async {
    if (!isCurrent() || state._gitBusy) return;
    state._update(() => state._gitBusy = true);
    String? error;
    try {
      final ok = stage
          ? await ctrl.gitStage(change.path, snapshot: vcs)
          : await ctrl.gitUnstage(change.path, snapshot: vcs);
      if (!ok) error = ctrl.lastError;
    } catch (e) {
      error = e.toString();
    } finally {
      if (state.mounted) state._update(() => state._gitBusy = false);
    }
    if (error == null || !isCurrent() || !context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('${stage ? 'Stage' : 'Unstage'} failed: $error'),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  Widget _gitDivider(BuildContext context) => Divider(
    height: 1,
    thickness: 1,
    color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.5),
  );

  Widget _gitRows(BuildContext context, List<Widget> rows) {
    final divider = _gitDivider(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var index = 0; index < rows.length; index++) ...[
          if (index > 0) divider,
          rows[index],
        ],
      ],
    );
  }

  Widget _gitRow({VoidCallback? onTap, required Widget child}) {
    return Material(
      type: MaterialType.transparency,
      borderRadius: BorderRadius.circular(6),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
          child: child,
        ),
      ),
    );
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
            style: theme.textTheme.bodySmall,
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
      _gitRows(context, [
        for (final cm in state._gitCommits)
          _gitRow(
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
                    style: textTheme.bodySmall,
                  ),
                ),
                const SizedBox(height: 2),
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
      ]),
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
              ExpressiveSectionHeader(
                'Worktrees (${state._worktrees.length})',
                trailing: TextButton.icon(
                  onPressed: state._gitBusy
                      ? null
                      : () {
                          if (isCurrent() && !state._gitBusy) {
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
              ),
              if (state._worktrees.isNotEmpty)
                _gitRows(context, [
                  for (final wt in state._worktrees)
                    _gitRow(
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
                                  style: Theme.of(context).textTheme.labelSmall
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
                ]),
            ],
          );
        },
      ),
    ];
  }
}
