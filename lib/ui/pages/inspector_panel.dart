import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/services.dart';
import 'package:kequi/kequi.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../core/agy_controller.dart';
import '../../core/models.dart';
import '../widgets/ansi_terminal_view.dart';
import '../widgets/chat_composer_shortcuts.dart';
import '../widgets/code_syntax.dart';
import '../widgets/dialog_lifecycle.dart';
import '../widgets/editor_tools.dart';
import '../widgets/markdown_view.dart';
import '../widgets/sidecar_panel.dart';
import '../widgets/swarm_panel.dart';

enum InspectorTab { overview, swarm, files, diffs, git, terminal, sidecars }

/// Floating borderless right-side inspector pane (Antigravity 2.0 style)
/// combining Files/Editor, Diffs, Git/VCS, and built-in PTY Terminal.
class InspectorPanel extends StatefulWidget {
  const InspectorPanel({
    super.key,
    required this.controller,
    required this.activeTab,
    required this.onTabChanged,
    required this.onClose,
    this.focusDiffUri,
    this.isExpandedWidth = false,
    this.onToggleExpandWidth,
    this.onOpenPlugins,
    this.onOpenSideQuestion,
    this.onNewSideQuestion,
    this.isTerminalVisible,
  });

  final AgyController controller;
  final InspectorTab activeTab;
  final ValueChanged<InspectorTab> onTabChanged;
  final VoidCallback onClose;
  final String? focusDiffUri;
  final bool isExpandedWidth;
  final VoidCallback? onToggleExpandWidth;
  final VoidCallback? onOpenPlugins;
  final ValueChanged<String>? onOpenSideQuestion;
  final VoidCallback? onNewSideQuestion;
  final bool Function()? isTerminalVisible;

  @override
  State<InspectorPanel> createState() => _InspectorPanelState();
}

typedef _ReviewDiffSnapshot = ({String original, String modified});

_ReviewDiffSnapshot _snapshotOf(FileDiffItem diff) => (
  original: diff.originalContent,
  modified: diff.modifiedContent,
);

class _ReviewDiffCacheEntry {
  _ReviewDiffCacheEntry(this.snapshot);

  final _ReviewDiffSnapshot snapshot;
  ComputedDiff? diff;
}

/// Computes the replacement content for reverting [hunkIdx] in [target],
/// returning `null` when reverting the sole hunk of a newly created file so
/// [AgyController.revertFileDiff] deletes the file rather than leaving a stub.
String? revertReviewHunkContent(FileDiffItem target, int hunkIdx) {
  final diff = computeUnifiedDiff(
    target.originalContent,
    target.modifiedContent,
  );
  final hunks = extractDiffHunks(diff);
  if (hunkIdx < 0 || hunkIdx >= hunks.length) {
    return target.modifiedContent;
  }
  if (target.isNewFile &&
      target.originalContent.isEmpty &&
      hunks.length == 1) {
    return null;
  }
  return revertSingleHunk(
    target.originalContent,
    target.modifiedContent,
    hunkIdx,
  );
}

class _InspectorPanelState extends State<InspectorPanel> {
  final CodeEditingController _editorCtrl = CodeEditingController();
  final FocusNode _editorFocusNode = FocusNode();
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _findCtrl = TextEditingController();
  final FocusNode _findFocusNode = FocusNode();
  final TextEditingController _replaceCtrl = TextEditingController();
  final TextEditingController _commitCtrl = TextEditingController();
  final ScrollController _diffScrollCtrl = SmoothScrollController();

  String? _lastSyncedFileUri;
  String? _selectedDiffUri;
  final List<String> _openFileTabs = [];
  bool _previewMode = true;
  bool _editMode = false;
  bool _fileFindOpen = false;
  bool _workspaceGrepMode = false;
  String? _filenameSearchWorkspaceUri;
  bool _filenameSearching = false;
  int _workspaceSearchRequest = 0;
  (AgyController, int, String?, String?)? _fileSearchScope;
  bool _grepSearching = false;
  List<WorkspaceGrepHit> _grepHits = const [];
  String? _splitFileUri;
  String _splitFileContent = '';
  bool _splitTerminalMode = false;
  String? _secondaryTerminalId;
  int _terminalViewRevision = 0;
  bool _showReviewSidebar = true;
  bool _expandAllDiffHunks = false;
  int? _selectedTurnStepIndex; // null = All Changes
  final Set<String> _collapsedDiffUris = {};
  final Map<String, _ReviewDiffSnapshot> _acceptedDiffsByUri = {};
  GlobalKey<VirtualizedReviewDiffListState> _reviewListKey = GlobalKey();
  (String?, String?)? _reviewScope;
  final Map<String, _ReviewDiffCacheEntry> _diffCache = {};
  ChatDraftTarget? _fileCommentTarget;
  ChatDraftTarget? _reviewCommentTarget;
  bool _bgTasksExpanded = false;
  bool _goalsExpanded = false;
  List<({String path, String branch})> _worktrees = const [];
  String? _worktreesRepoPath;
  bool _loadingWorktrees = false;
  int _worktreesRequest = 0;
  List<({String name, bool isCurrent})> _gitBranches = const [];
  List<({String hash, String subject, String author, String when})> _gitCommits = const [];
  bool _gitMetaRequested = false;
  int _gitMetaRequest = 0;
  String? _gitInlineDiffPath;
  String _gitInlineDiffOrig = '';
  String _gitInlineDiffMod = '';
  String? _gitInlineDiffMessage;
  int _gitInlineDiffRequest = 0;
  (AgyController, int, String?)? _gitScope;
  bool _gitBusy = false;

  static final RegExp _ansiRe = RegExp(
    r'\x1B\[[0-?]*[ -/]*[@-~]|\x1B\][^\x07]*\x07',
  );

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
    _syncOpenedFileIntoEditor(notify: false);
    if (widget.activeTab == InspectorTab.terminal) _refreshTerminalTab();
    if (widget.focusDiffUri != null) {
      _selectedDiffUri = widget.focusDiffUri;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _scrollToDiffFile(widget.focusDiffUri!);
      });
    }
  }

  @override
  void didUpdateWidget(covariant InspectorPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller != oldWidget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
      _syncOpenedFileIntoEditor(notify: false);
    }
    if (widget.activeTab != oldWidget.activeTab && oldWidget.activeTab == InspectorTab.files) {
      _resetWorkspaceSearch();
    }
    if (widget.activeTab != oldWidget.activeTab ||
        widget.controller != oldWidget.controller) {
      _terminalViewRevision++;
      if (widget.activeTab == InspectorTab.terminal) _refreshTerminalTab();
    }
    if (widget.focusDiffUri != null &&
        widget.focusDiffUri != oldWidget.focusDiffUri) {
      _selectedDiffUri = widget.focusDiffUri;
      _collapsedDiffUris.remove(widget.focusDiffUri);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _scrollToDiffFile(widget.focusDiffUri!);
      });
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _editorCtrl.dispose();
    _editorFocusNode.dispose();
    _searchCtrl.dispose();
    _findCtrl.dispose();
    _findFocusNode.dispose();
    _replaceCtrl.dispose();
    _commitCtrl.dispose();
    _diffScrollCtrl.dispose();
    super.dispose();
  }

  void _onControllerChanged() {
    if (!mounted) return;
    _syncOpenedFileIntoEditor();
  }

  void _syncOpenedFileIntoEditor({bool notify = true}) {
    final ctrl = widget.controller;
    final uri = ctrl.openedFileUri;
    if (_lastSyncedFileUri == uri &&
        (ctrl.openedFileDirty || _editorCtrl.text == ctrl.openedFileContent)) {
      return;
    }
    if (uri == null) _openFileTabs.remove(_lastSyncedFileUri);
    _lastSyncedFileUri = uri;
    _editorCtrl.language = uri != null ? languageFromPath(fileUriToPath(uri)) : '';
    _editorCtrl.text = ctrl.openedFileContent;
    if (uri != null && uri.isNotEmpty && !_openFileTabs.contains(uri)) {
      _openFileTabs.add(uri);
      if (_openFileTabs.length > 12) {
        final clean = _openFileTabs.indexWhere(
          (tab) => tab != uri && !ctrl.isFileDirty(tab),
        );
        if (clean >= 0) _openFileTabs.removeAt(clean);
      }
    }
    if (notify && mounted) {
      setState(() {});
    }
  }

  void _scrollToDiffFile(String uri) {
    _reviewListKey.currentState?.scrollToFile(uri);
  }

  ComputedDiff? _cachedDiffOrScheduleAsync(FileDiffItem d) {
    final snapshot = _snapshotOf(d);
    final hit = _diffCache[d.uri];
    if (hit != null && hit.snapshot == snapshot) {
      return hit.diff;
    }
    final entry = _ReviewDiffCacheEntry(snapshot);
    _diffCache[d.uri] = entry;
    // Tiny files compute in < 0.2ms synchronously with zero frame drop.
    if (snapshot.original.length + snapshot.modified.length < 4096) {
      final computed = computeUnifiedDiff(snapshot.original, snapshot.modified);
      entry.diff = computed;
      return computed;
    }
    computeUnifiedDiffAsync(snapshot.original, snapshot.modified).then(
      (computed) {
        if (!mounted || !identical(_diffCache[d.uri], entry)) return;
        setState(() => entry.diff = computed);
      },
    );
    return null;
  }

  ComputedDiff _cachedDiffFor(FileDiffItem d) =>
      _cachedDiffOrScheduleAsync(d) ??
      const ComputedDiff(rawRows: [], addedCount: 0, removedCount: 0);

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
      final cmd = buildRevealInFileManagerCommand(
        fsPath,
        isDirectory: entry.isDirectory,
      );
      if (cmd == null) return;
      try {
        await Process.start(cmd.executable, cmd.arguments);
      } catch (_) {}
    }
  }

  void _refreshTerminalTab() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.activeTab == InspectorTab.terminal) {
        widget.controller.refreshTerminals();
      }
    });
  }

  void _closeInspector() {
    _terminalViewRevision++;
    widget.onClose();
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    final scheme = Theme.of(context).colorScheme;
    final gitScope = (ctrl, ctrl.workspaceGeneration, ctrl.settings.activeWorkspaceUri);
    if (_gitScope != gitScope) {
      _gitScope = gitScope;
      _gitInlineDiffRequest++;
      _gitInlineDiffPath = null;
      _gitCommits = const [];
      _gitBranches = const [];
      _gitMetaRequested = false;
      _gitMetaRequest++;
      _worktreesRequest++;
      _worktreesRepoPath = null;
      _worktrees = const [];
      _loadingWorktrees = false;
      _commitCtrl.clear();
    }
    final searchScope = _currentFileSearchScope(ctrl);
    if (_fileSearchScope != searchScope) {
      _fileSearchScope = searchScope;
      _resetWorkspaceSearch();
    }
    final reviewScope = (ctrl.activeCascadeId, ctrl.settings.activeWorkspaceUri);
    if (reviewScope != _reviewScope) {
      _reviewScope = reviewScope;
      _collapsedDiffUris.removeAll(_acceptedDiffsByUri.keys);
      _acceptedDiffsByUri.clear();
      _diffCache.clear();
      _reviewListKey = GlobalKey();
    }

    final (tabIcon, tabLabel) = switch (widget.activeTab) {
      InspectorTab.overview => (Icons.dashboard_outlined, 'Overview'),
      InspectorTab.swarm => (Icons.hub_outlined, 'Swarm'),
      InspectorTab.files => (Icons.folder_outlined, 'Files'),
      InspectorTab.diffs => (Icons.difference_outlined, 'Review'),
      InspectorTab.git => (Icons.commit_rounded, 'Git'),
      InspectorTab.terminal => (Icons.terminal_rounded, 'Terminal'),
      InspectorTab.sidecars => (Icons.devices_other_rounded, 'Sidecars'),
    };

    return Material(
      color: scheme.surfaceContainerLow,
      borderRadius: ExpressiveShape.radius(ExpressiveShape.extraLarge),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Clean Antigravity 2.0 pane header: `Open File | Review` when in Files/Review,
          // or single active tab pill otherwise (zero cramped multi-tab strip).
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 8, 6),
            child: Row(
              children: [
                if (widget.activeTab == InspectorTab.files ||
                    widget.activeTab == InspectorTab.diffs) ...[
                  Flexible(
                    child: _headerTabPill(
                      context,
                      icon: Icons.description_outlined,
                      label: ctrl.openedFileUri != null
                          ? p.basename(fileUriToPath(ctrl.openedFileUri!))
                          : 'Open File',
                      selected: widget.activeTab == InspectorTab.files,
                      onTap: () => widget.onTabChanged(InspectorTab.files),
                    ),
                  ),
                  const SizedBox(width: 6),
                  _headerTabPill(
                    context,
                    icon: Icons.difference_outlined,
                    label: 'Review',
                    selected: widget.activeTab == InspectorTab.diffs,
                    onTap: () {
                      ctrl.refreshActiveDiffs();
                      widget.onTabChanged(InspectorTab.diffs);
                    },
                  ),
                ] else
                  Material(
                    color: scheme.surfaceContainerHigh,
                    borderRadius: ExpressiveShape.radius(ExpressiveShape.medium),
                    clipBehavior: Clip.antiAlias,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(10, 5, 6, 5),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            tabIcon,
                            size: 14,
                            color: scheme.onSurface,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            tabLabel,
                            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                  color: scheme.onSurface,
                                ),
                          ),
                          const SizedBox(width: 6),
                          InkWell(
                            borderRadius: BorderRadius.circular(999),
                            onTap: _closeInspector,
                            child: Padding(
                              padding: const EdgeInsets.all(2),
                              child: Icon(
                                Icons.close_rounded,
                                size: 13,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                const Spacer(),
                if (widget.onToggleExpandWidth != null)
                  IconButton(
                    tooltip: widget.isExpandedWidth
                        ? 'Restore panel width'
                        : 'Expand panel',
                    visualDensity: VisualDensity.compact,
                    onPressed: widget.onToggleExpandWidth,
                    icon: Icon(
                      widget.isExpandedWidth
                          ? Icons.close_fullscreen_rounded
                          : Icons.open_in_full_rounded,
                      size: 16,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                IconButton(
                  tooltip: 'Close panel',
                  visualDensity: VisualDensity.compact,
                  onPressed: _closeInspector,
                  icon: Icon(
                    Icons.close_rounded,
                    size: 17,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: AnimatedSwitcher(
              duration: ExpressiveMotion.durationFast,
              switchInCurve: ExpressiveMotion.emphasizedDecelerate,
              switchOutCurve: ExpressiveMotion.emphasizedAccelerate,
              transitionBuilder: (child, anim) {
                final slide = Tween<Offset>(
                  begin: const Offset(0, 0.014),
                  end: Offset.zero,
                ).animate(anim);
                return FadeTransition(
                  opacity: anim,
                  child: SlideTransition(position: slide, child: child),
                );
              },
              child: KeyedSubtree(
                key: ValueKey(widget.activeTab),
                child: switch (widget.activeTab) {
                  InspectorTab.overview => _buildOverviewTab(context, ctrl),
                  InspectorTab.swarm => SwarmPanel(controller: ctrl),
                  InspectorTab.files => _buildFilesTab(context, ctrl),
                  InspectorTab.diffs => _buildDiffsTab(context, ctrl),
                  InspectorTab.git => _buildGitTab(context, ctrl),
                  InspectorTab.terminal => _buildTerminalTab(context, ctrl),
                  InspectorTab.sidecars => NativeSidecarsPanel(controller: ctrl),
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _headerTabPill(
    BuildContext context, {
    required IconData icon,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: selected ? scheme.surfaceContainerHigh : Colors.transparent,
      borderRadius: ExpressiveShape.radius(ExpressiveShape.medium),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 14,
                color: selected ? scheme.onSurface : scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 140),
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                          color: selected
                              ? scheme.onSurface
                              : scheme.onSurfaceVariant,
                        ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildOverviewTab(BuildContext context, AgyController ctrl) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final steps = ctrl.activeSteps;
    final artifacts = steps.where((s) => s.isArtifact && s.fileUri != null).toList();
    final ctx = ctrl.activeContextUsage;

    // Aggregate total +added / -removed from cached diffs (scheduling async compute without blocking UI).
    var totalAdded = 0;
    var totalRemoved = 0;
    for (final d in ctrl.activeDiffs) {
      final cached = _cachedDiffOrScheduleAsync(d);
      if (cached != null) {
        totalAdded += cached.addedCount;
        totalRemoved += cached.removedCount;
      }
    }

    // Collect Side Questions from session + any SIDE_QUESTION trajectories.
    final sideQuestions = <({String cascadeId, String title})>[];
    final seenSq = <String>{};
    for (final sq in ctrl.sideQuestions) {
      if (seenSq.add(sq.cascadeId)) sideQuestions.add(sq);
    }
    for (final c in ctrl.conversations) {
      if (c.trajectoryType.toUpperCase().contains('SIDE_QUESTION') &&
          seenSq.add(c.cascadeId)) {
        sideQuestions.add((cascadeId: c.cascadeId, title: c.title));
      }
    }

    // Collect Background Tasks (all runCommand steps with a toolSummary or running).
    final bgTasks = steps
        .where((s) =>
            s.kind == ChatStepKind.runCommand &&
            (s.isRunning || (s.title.isNotEmpty && s.title != 'Run Command')))
        .toList()
        .reversed
        .toList();

    // Collect /goal turns in this conversation.
    final goals = <({int stepIndex, String title, bool active})>[];
    for (var i = 0; i < steps.length; i++) {
      final s = steps[i];
      if (s.kind == ChatStepKind.userInput) {
        final raw = s.text.trim();
        if (raw.toLowerCase().startsWith('/goal')) {
          final body = raw
              .replaceFirst(RegExp(r'^/goal\s*', caseSensitive: false), '')
              .replaceAll(RegExp(r'\s+'), ' ')
              .trim();
          final hasLaterUser = steps
              .skip(i + 1)
              .any((later) => later.kind == ChatStepKind.userInput);
          final isActiveGoal = !hasLaterUser && ctrl.activeIsRunning;
          goals.add((
            stepIndex: s.index,
            title: body.isNotEmpty ? body : 'Goal',
            active: isActiveGoal,
          ));
        }
      }
    }

    Widget navRow({
      required IconData icon,
      required String label,
      Widget? trailing,
      required VoidCallback onTap,
    }) {
      return InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              Icon(icon, size: 16, color: scheme.onSurfaceVariant),
              const SizedBox(width: 10),
              Text(
                label,
                style: textTheme.bodySmall?.copyWith(
                  color: scheme.onSurface,
                  fontWeight: FontWeight.w500,
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: 8),
                trailing,
              ],
            ],
          ),
        ),
      );
    }

    Widget countPill(int count) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest.withValues(alpha: 0.7),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          '$count',
          style: textTheme.labelSmall?.copyWith(
            fontSize: 10.5,
            color: scheme.onSurfaceVariant,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
      children: [
        // 1. Context Window (preserved per user request)
        if (ctx != null && ctx.maxContextTokens > 0) ...[
          ExpressiveCard(
            color: scheme.surfaceContainer,
            corner: ExpressiveShape.medium,
            padding: const EdgeInsets.all(11),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text(
                      'Context Window',
                      style: textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '${(ctx.fraction * 100).round()}%',
                      style: textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                LinearProgressIndicator(
                  value: ctx.fraction,
                  borderRadius: BorderRadius.circular(4),
                  color: ctx.fraction > 0.85 ? scheme.error : scheme.primary,
                ),
                const SizedBox(height: 5),
                Text(
                  '${formatTokenCount(ctx.estimatedTokensUsed)} / '
                  '${formatTokenCount(ctx.maxContextTokens)} '
                  '(${formatTokenCount(ctx.remainingTokens)} left)',
                  style: textTheme.labelSmall?.copyWith(
                    fontSize: 10.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],

        // 2. Antigravity 2.0 Overview Primary Navigation Card
        ExpressiveCard(
          color: scheme.surfaceContainer,
          corner: ExpressiveShape.large,
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              navRow(
                icon: Icons.difference_outlined,
                label: 'Review',
                trailing: (totalAdded > 0 || totalRemoved > 0)
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '+$totalAdded',
                            style: textTheme.labelSmall?.copyWith(
                              fontFamily: 'Consolas',
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF4CAF50),
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                          const SizedBox(width: 5),
                          Text(
                            '-$totalRemoved',
                            style: textTheme.labelSmall?.copyWith(
                              fontFamily: 'Consolas',
                              fontWeight: FontWeight.w600,
                              color: scheme.error,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      )
                    : (ctrl.activeDiffs.isNotEmpty
                        ? countPill(ctrl.activeDiffs.length)
                        : null),
                onTap: () {
                  ctrl.refreshActiveDiffs();
                  widget.onTabChanged(InspectorTab.diffs);
                },
              ),
              navRow(
                icon: Icons.description_outlined,
                label: 'Files',
                onTap: () => widget.onTabChanged(InspectorTab.files),
              ),
              navRow(
                icon: Icons.terminal_rounded,
                label: 'Terminal',
                trailing: ctrl.terminals.isNotEmpty
                    ? countPill(ctrl.terminals.length)
                    : null,
                onTap: () => widget.onTabChanged(InspectorTab.terminal),
              ),
              if (widget.onOpenPlugins != null)
                navRow(
                  icon: Icons.extension_outlined,
                  label: 'Plugins',
                  onTap: widget.onOpenPlugins!,
                ),
            ],
          ),
        ),

        const SizedBox(height: 10),

        // 3. Side Questions (1:1 Antigravity 2.0)
        ExpressiveCard(
          color: scheme.surfaceContainer,
          corner: ExpressiveShape.large,
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text(
                    'Side Questions',
                    style: textTheme.labelMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(width: 6),
                  countPill(sideQuestions.length),
                  const Spacer(),
                  Tooltip(
                    message: 'New side question (/btw)',
                    child: InkWell(
                      borderRadius: BorderRadius.circular(6),
                      onTap: widget.onNewSideQuestion ??
                          () => ctrl.askSideQuestion(''),
                      child: Padding(
                        padding: const EdgeInsets.all(3),
                        child: Icon(
                          Icons.add_rounded,
                          size: 16,
                          color: scheme.primary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              if (sideQuestions.isNotEmpty) ...[
                const SizedBox(height: 4),
                for (final sq in sideQuestions)
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () {
                      if (widget.onOpenSideQuestion != null) {
                        widget.onOpenSideQuestion!(sq.cascadeId);
                      } else {
                        ctrl.openSplitConversation(
                          sq.cascadeId,
                          isSideQuestion: true,
                        );
                      }
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 6,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.chat_bubble_outline_rounded,
                            size: 14,
                            color: ctrl.splitCascadeId == sq.cascadeId
                                ? scheme.primary
                                : scheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              sq.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.bodySmall?.copyWith(
                                color: scheme.onSurface,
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
        ),

        const SizedBox(height: 10),

        // 4. Collapsible Background Tasks & Goals Card (1:1 Screenshots 4 & 5)
        ExpressiveCard(
          color: scheme.surfaceContainer,
          corner: ExpressiveShape.large,
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InkWell(
                onTap: () => setState(() => _bgTasksExpanded = !_bgTasksExpanded),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Row(
                    children: [
                      Text(
                        'Background Tasks',
                        style: textTheme.labelMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 6),
                      countPill(bgTasks.length),
                      const SizedBox(width: 4),
                      AnimatedRotation(
                        turns: _bgTasksExpanded ? 0.25 : 0.0,
                        duration: ExpressiveMotion.durationFast,
                        curve: ExpressiveMotion.emphasizedDecelerate,
                        child: Icon(
                          Icons.keyboard_arrow_right_rounded,
                          size: 16,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              AnimatedSize(
                duration: ExpressiveMotion.durationFast,
                curve: ExpressiveMotion.emphasizedDecelerate,
                alignment: Alignment.topCenter,
                child: !_bgTasksExpanded
                    ? const SizedBox.shrink()
                    : (bgTasks.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                            child: Text(
                              'No background tasks recorded yet.',
                              style: textTheme.labelSmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          )
                        : Padding(
                            padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
                            child: Column(
                              children: [
                                for (final task in bgTasks.take(15))
                                  InkWell(
                                    borderRadius: BorderRadius.circular(8),
                                    onTap: () {
                                      showDialog<void>(
                                        context: context,
                                        builder: (dCtx) => AlertDialog(
                                          title: Text(task.title),
                                          content: SizedBox(
                                            width: 520,
                                            height: 320,
                                            child: SingleChildScrollView(
                                              child: SelectableText(
                                                task.codeOrOutput.isNotEmpty
                                                    ? task.codeOrOutput
                                                    : task.text,
                                                style: const TextStyle(
                                                  fontFamily: 'Consolas',
                                                  fontSize: 12,
                                                ),
                                              ),
                                            ),
                                          ),
                                          actions: [
                                            TextButton(
                                              onPressed: () =>
                                                  Navigator.of(dCtx).pop(),
                                              child: const Text('Close'),
                                            ),
                                          ],
                                        ),
                                      );
                                    },
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 5,
                                      ),
                                      child: Row(
                                        children: [
                                          if (task.isRunning)
                                            SizedBox(
                                              width: 13,
                                              height: 13,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 1.8,
                                                color: scheme.primary,
                                              ),
                                            )
                                          else
                                            Icon(
                                              Icons.terminal_rounded,
                                              size: 14,
                                              color: task.exitCode != null &&
                                                      task.exitCode != 0
                                                  ? scheme.error
                                                  : scheme.onSurfaceVariant,
                                            ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              task.title != 'Run Command'
                                                  ? task.title
                                                  : task.text,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: textTheme.bodySmall?.copyWith(
                                                color: scheme.onSurface,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          )),
              ),
              Divider(
                height: 1,
                color: scheme.outlineVariant.withValues(alpha: 0.25),
              ),
              InkWell(
                onTap: () => setState(() => _goalsExpanded = !_goalsExpanded),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Row(
                    children: [
                      Text(
                        'Goals',
                        style: textTheme.labelMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 6),
                      countPill(goals.length),
                      const SizedBox(width: 4),
                      AnimatedRotation(
                        turns: _goalsExpanded ? 0.25 : 0.0,
                        duration: ExpressiveMotion.durationFast,
                        curve: ExpressiveMotion.emphasizedDecelerate,
                        child: Icon(
                          Icons.keyboard_arrow_right_rounded,
                          size: 16,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              AnimatedSize(
                duration: ExpressiveMotion.durationFast,
                curve: ExpressiveMotion.emphasizedDecelerate,
                alignment: Alignment.topCenter,
                child: !_goalsExpanded
                    ? const SizedBox.shrink()
                    : (goals.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                            child: Text(
                              'Start a goal with /goal to track it here.',
                              style: textTheme.labelSmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          )
                        : Padding(
                            padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
                            child: Column(
                              children: [
                                for (final g in goals.reversed)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 5,
                                    ),
                                    child: Row(
                                      children: [
                                        if (g.active)
                                          SizedBox(
                                            width: 13,
                                            height: 13,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 1.8,
                                              color: scheme.primary,
                                            ),
                                          )
                                        else
                                          Icon(
                                            Icons.check_circle_outline_rounded,
                                            size: 15,
                                            color: scheme.onSurfaceVariant,
                                          ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            g.title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: textTheme.bodySmall?.copyWith(
                                              color: g.active
                                                  ? scheme.onSurface
                                                  : scheme.onSurfaceVariant,
                                              fontWeight: g.active
                                                  ? FontWeight.w600
                                                  : FontWeight.w400,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                          )),
              ),
            ],
          ),
        ),

        if (artifacts.isNotEmpty) ...[
          const SizedBox(height: 10),
          ExpressiveCard(
            color: scheme.surfaceContainer,
            corner: ExpressiveShape.large,
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text(
                      'Artifacts',
                      style: textTheme.labelMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 6),
                    countPill(artifacts.length),
                  ],
                ),
                const SizedBox(height: 4),
                for (final art in artifacts)
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () {
                      ctrl.openFile(art.fileUri!);
                      widget.onTabChanged(InspectorTab.files);
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                      child: Row(
                        children: [
                          Icon(
                            Icons.auto_awesome_outlined,
                            size: 14,
                            color: scheme.primary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              art.text.isNotEmpty ? art.text : art.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.bodySmall,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  (AgyController, int, String?, String?) _currentFileSearchScope(AgyController ctrl) =>
      (ctrl, ctrl.workspaceGeneration, ctrl.settings.activeWorkspaceUri, ctrl.currentDirUri);

  void _resetWorkspaceSearch() {
    _workspaceSearchRequest++;
    _filenameSearchWorkspaceUri = null;
    _filenameSearching = false;
    _grepHits = const [];
    _grepSearching = false;
  }

  bool _isCurrentWorkspaceSearch(
    int request,
    (AgyController, int, String?, String?) scope,
  ) => mounted &&
      widget.activeTab == InspectorTab.files &&
      _workspaceSearchRequest == request &&
      _currentFileSearchScope(widget.controller) == scope;

  Future<void> _runWorkspaceSearch(AgyController ctrl, String query) async {
    final q = query.trim();
    final scope = _currentFileSearchScope(ctrl);
    setState(_resetWorkspaceSearch);
    final request = _workspaceSearchRequest;
    if (!_workspaceGrepMode) {
      setState(() {
        _filenameSearchWorkspaceUri = q.isEmpty
            ? null
            : ctrl.settings.activeWorkspaceUri;
        _filenameSearching = _filenameSearchWorkspaceUri != null;
      });
      await ctrl.searchFilesInWorkspace(q);
      if (!_isCurrentWorkspaceSearch(request, scope)) return;
      setState(() => _filenameSearching = false);
      return;
    }
    final wsUri = ctrl.settings.activeWorkspaceUri ?? ctrl.currentDirUri;
    if (wsUri == null || q.isEmpty) return;
    setState(() => _grepSearching = true);
    final hits = await grepWorkspaceFiles(
      fileUriToPath(wsUri), q,
      isCurrent: () => _isCurrentWorkspaceSearch(request, scope),
    );
    if (!_isCurrentWorkspaceSearch(request, scope) || _searchCtrl.text.trim() != q) return;
    setState(() {
      _grepHits = hits;
      _grepSearching = false;
    });
  }

  Future<void> _runSymbolLookup(
    BuildContext context,
    AgyController ctrl, {
    required bool definitionsOnly,
  }) async {
    final scope = _currentFileSearchScope(ctrl);
    setState(_resetWorkspaceSearch);
    final request = _workspaceSearchRequest;
    final sel = _editorCtrl.selection;
    var symbol = (sel.isValid &&
            !sel.isCollapsed &&
            sel.start >= 0 &&
            sel.end <= _editorCtrl.text.length)
        ? _editorCtrl.text.substring(sel.start, sel.end).trim()
        : '';
    if (symbol.isEmpty) {
      final symCtrl = TextEditingController();
      final res = await showManagedDialog<String>(
        context: context,
        builder: (dCtx) => AlertDialog(
          title: Text(definitionsOnly ? 'Go to Definition' : 'Find References'),
          content: TextField(
            controller: symCtrl,
            autofocus: true,
            onSubmitted: (v) => Navigator.of(dCtx).pop(v.trim()),
            decoration: const InputDecoration(hintText: 'Symbol name…'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dCtx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dCtx).pop(symCtrl.text.trim()),
              child: const Text('Search'),
            ),
          ],
        ),
      );
      symCtrl.dispose();
      symbol = res ?? '';
    }
    if (symbol.isEmpty || !_isCurrentWorkspaceSearch(request, scope)) return;
    final wsUri = ctrl.settings.activeWorkspaceUri ?? ctrl.currentDirUri;
    if (wsUri == null) return;
    setState(() {
      _workspaceGrepMode = true;
      _searchCtrl.text = symbol;
      _grepSearching = true;
    });
    final hits = await grepWorkspaceFiles(
      fileUriToPath(wsUri),
      symbol,
      definitionsOnly: definitionsOnly,
      isCurrent: () => _isCurrentWorkspaceSearch(request, scope),
    );
    if (!_isCurrentWorkspaceSearch(request, scope) || _searchCtrl.text != symbol) return;
    setState(() {
      _grepHits = hits;
      _grepSearching = false;
    });
    if (definitionsOnly && hits.length == 1) {
      await ctrl.openFile('${pathToFileUri(hits.first.filePath)}#L${hits.first.lineNumber}');
    }
  }

  void _replaceInFile({required bool all}) {
    final find = _editorCtrl.searchPattern;
    if (find == null) return;
    final rep = _replaceCtrl.text;
    final cur = _editorCtrl.text;
    final next = all ? cur.replaceAll(find, rep) : cur.replaceFirst(find, rep);
    if (next != cur) {
      _editorCtrl.text = next;
      widget.controller.updateOpenedFileContent(next);
      setState(() {});
    }
  }

  void _openFileFind() {
    setState(() => _fileFindOpen = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _fileFindOpen && widget.activeTab == InspectorTab.files) {
        _findFocusNode.requestFocus();
      }
    });
  }

  Future<void> _compareFileConflict(AgyController ctrl) async {
    final conflict = ctrl.openedFileConflict;
    final uri = ctrl.openedFileUri;
    if (conflict == null || uri == null) return;
    final disk = conflict.disk;
    final binary = disk != null && AgyController.isLikelyBinaryBytes(disk);
    final keepEdits = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('File changed on disk'),
        content: SizedBox(
          width: 540,
          height: 330,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                binary
                    ? 'The disk version is binary. Your edits are still open.'
                    : disk == null
                        ? 'The file was removed. Your edits are still open.'
                        : 'Removed lines are from disk. Added lines are from your editor.',
              ),
              const SizedBox(height: 8),
              if (!binary)
                Expanded(
                  child: UnifiedDiffViewer(
                    filePath: fileUriToPath(uri),
                    original: disk == null ? '' : utf8.decode(disk, allowMalformed: true),
                    modified: ctrl.openedFileContent,
                    fontSize: ctrl.settings.codeFontSize,
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Allow replacing disk version'),
          ),
        ],
      ),
    );
    if (mounted && keepEdits == true) {
      ctrl.keepOpenedFileEditsAfterComparison(uri, conflict);
    }
  }

  Widget _buildFilenameSearchResults(AgyController ctrl, String workspaceUri) {
    if (_filenameSearching) {
      return const Center(child: CircularProgressIndicator());
    }
    final results = ctrl.searchResults;
    if (results.isEmpty) {
      return const Center(child: Text('No matching files'));
    }
    final workspacePath = fileUriToPath(workspaceUri);
    return ListView.builder(
      padding: const EdgeInsets.all(6),
      itemCount: results.length,
      itemBuilder: (context, index) {
        final result = results[index];
        final resultPath = fileUriToPath(result);
        final path = p.isAbsolute(resultPath)
            ? resultPath
            : p.join(workspacePath, resultPath);
        final uri = pathToFileUri(path);
        return ListTile(
          dense: true,
          leading: const Icon(Icons.description_outlined, size: 17),
          title: Text(
            p.basename(path),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            p.relative(path, from: workspacePath),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          onTap: () => ctrl.openFile(uri),
        );
      },
    );
  }

  Widget _buildFilesTab(BuildContext context, AgyController ctrl) {
    final scheme = Theme.of(context).colorScheme;
    final currentPath =
        ctrl.currentDirUri != null ? fileUriToPath(ctrl.currentDirUri!) : '';
    final parentDir = currentPath.isNotEmpty ? p.dirname(currentPath) : '';
    final canGoUp = parentDir.isNotEmpty && parentDir != currentPath;
    final searchWorkspaceUri = _workspaceGrepMode
        ? null
        : _filenameSearchWorkspaceUri;
    final searchPattern = _editorCtrl.searchPattern;
    final searchScope = _currentFileSearchScope(ctrl);
    final searchRequest = _workspaceSearchRequest;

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
                    onChanged: (_) => setState(_resetWorkspaceSearch),
                    onSubmitted: (q) => _runWorkspaceSearch(ctrl, q),
                    style: Theme.of(context).textTheme.bodySmall,
                    decoration: InputDecoration(
                      hintText: _workspaceGrepMode
                          ? 'Grep text across workspace…'
                          : 'Search workspace files…',
                      prefixIcon: Icon(
                        _workspaceGrepMode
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
              Tooltip(
                message: _workspaceGrepMode
                    ? 'Full-text grep mode (click for filename search)'
                    : 'Filename search (click for full-text grep)',
                child: FilledButton.tonal(
                  onPressed: () => setState(() {
                    _workspaceGrepMode = !_workspaceGrepMode;
                    _resetWorkspaceSearch();
                  }),
                  style: FilledButton.styleFrom(
                    backgroundColor: _workspaceGrepMode
                        ? scheme.primaryContainer
                        : null,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                  ),
                  child: Icon(
                    Icons.text_snippet_outlined,
                    size: 17,
                    color: _workspaceGrepMode ? scheme.onPrimaryContainer : null,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              FilledButton.tonal(
                onPressed: _pickFolder,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                ),
                child: const Icon(Icons.folder_open_rounded, size: 17),
              ),
            ],
          ),
          if (_workspaceGrepMode && (_grepSearching || _grepHits.isNotEmpty)) ...[
            const SizedBox(height: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 150),
              child: Material(
                color: scheme.surface,
                borderRadius: ExpressiveShape.radius(ExpressiveShape.medium),
                clipBehavior: Clip.antiAlias,
                child: _grepSearching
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
                        itemCount: _grepHits.length,
                        itemBuilder: (context, idx) {
                          final hit = _grepHits[idx];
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
                                    fontFamily: 'Consolas',
                                    fontWeight: FontWeight.w600,
                                  ),
                            ),
                            subtitle: Text(
                              hit.lineText,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                    fontFamily: 'Consolas',
                                    color: scheme.onSurfaceVariant,
                                  ),
                            ),
                            onTap: () {
                              if (_isCurrentWorkspaceSearch(searchRequest, searchScope)) {
                                ctrl.openFile('${pathToFileUri(hit.filePath)}#L${hit.lineNumber}');
                              }
                            },
                          );
                        },
                      ),
              ),
            ),
          ],
          if (currentPath.isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                if (ctrl.canNavigateFileBack || ctrl.canNavigateFileForward) ...[
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    iconSize: 16,
                    tooltip: 'Previous file',
                    onPressed: ctrl.canNavigateFileBack ? ctrl.navigateFileBack : null,
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    iconSize: 16,
                    tooltip: 'Next file',
                    onPressed:
                        ctrl.canNavigateFileForward ? ctrl.navigateFileForward : null,
                    icon: const Icon(Icons.arrow_forward_rounded),
                  ),
                ],
                if (canGoUp)
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    iconSize: 16,
                    tooltip: 'Parent folder',
                    onPressed: () {
                      if (searchScope == _currentFileSearchScope(ctrl)) {
                        ctrl.loadDirectory(pathToFileUri(parentDir));
                      }
                    },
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
              child: searchWorkspaceUri != null &&
                      searchWorkspaceUri == ctrl.settings.activeWorkspaceUri
                  ? _buildFilenameSearchResults(ctrl, searchWorkspaceUri)
                  : ctrl.dirEntries.isEmpty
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
                              if (searchScope != _currentFileSearchScope(ctrl)) return;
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
                    if (_openFileTabs.length > 1)
                      Container(
                        height: 32,
                        color: scheme.surfaceContainerLow,
                        child: ListView.builder(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                          itemCount: _openFileTabs.length,
                          itemBuilder: (context, i) {
                            final tabUri = _openFileTabs[i];
                            final active = tabUri == ctrl.openedFileUri;
                            return Padding(
                              padding: const EdgeInsets.only(right: 4),
                              child: Material(
                                color: active
                                    ? scheme.surfaceContainerHigh
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(8),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(8),
                                  onTap: () => ctrl.openFile(tabUri),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 8),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          ctrl.isFileDirty(tabUri)
                                              ? '${p.basename(fileUriToPath(tabUri))} •'
                                              : p.basename(fileUriToPath(tabUri)),
                                          style: Theme.of(context)
                                              .textTheme
                                              .labelSmall
                                              ?.copyWith(
                                                fontFamily: 'Consolas',
                                                fontWeight: active
                                                    ? FontWeight.w600
                                                    : FontWeight.w400,
                                                color: active
                                                    ? scheme.onSurface
                                                    : scheme.onSurfaceVariant,
                                              ),
                                        ),
                                        const SizedBox(width: 4),
                                        InkWell(
                                          borderRadius: BorderRadius.circular(999),
                                          onTap: () {
                                            if (ctrl.isFileDirty(tabUri)) {
                                              ScaffoldMessenger.of(context).showSnackBar(
                                                const SnackBar(content: Text('Save changes before closing this tab.')),
                                              );
                                              return;
                                            }
                                            setState(() => _openFileTabs.removeAt(i));
                                            if (active && _openFileTabs.isNotEmpty) {
                                              ctrl.openFile(_openFileTabs.last);
                                            }
                                          },
                                          child: Icon(
                                            Icons.close_rounded,
                                            size: 12,
                                            color: scheme.onSurfaceVariant,
                                          ),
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
                          if (ctrl.openedFileKind == FilePreviewKind.markdown ||
                              ctrl.openedFileKind == FilePreviewKind.notebook) ...[
                            TextButton(
                              onPressed: () =>
                                  setState(() => _previewMode = !_previewMode),
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(horizontal: 8),
                              ),
                              child: Text(
                                _previewMode
                                    ? (ctrl.openedFileKind == FilePreviewKind.notebook
                                        ? 'Raw JSON'
                                        : 'Raw')
                                    : 'Preview',
                              ),
                            ),
                            const SizedBox(width: 4),
                          ] else if (ctrl.openedFileKind == FilePreviewKind.text) ...[
                            TextButton(
                              onPressed: () =>
                                  setState(() => _editMode = !_editMode),
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(horizontal: 8),
                              ),
                              child: Text(_editMode ? 'View' : 'Edit'),
                            ),
                            const SizedBox(width: 4),
                          ],
                          Tooltip(
                            message: 'Quote selection or file in chat',
                            child: IconButton(
                              visualDensity: VisualDensity.compact,
                              iconSize: 16,
                              onPressed: () {
                                final filePath = fileUriToPath(ctrl.openedFileUri!);
                                final sel = _editorCtrl.selection;
                                final selectedText = (sel.isValid &&
                                        !sel.isCollapsed &&
                                        sel.start >= 0 &&
                                        sel.end <= _editorCtrl.text.length)
                                    ? _editorCtrl.text
                                        .substring(sel.start, sel.end)
                                        .trim()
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
                                if (_fileFindOpen) {
                                  setState(() => _fileFindOpen = false);
                                } else {
                                  _openFileFind();
                                }
                              },
                              icon: Icon(
                                Icons.find_replace_rounded,
                                color: _fileFindOpen ? scheme.primary : null,
                              ),
                            ),
                          ),
                          Tooltip(
                            message: 'Go to Definition',
                            child: IconButton(
                              visualDensity: VisualDensity.compact,
                              iconSize: 16,
                              onPressed: () => _runSymbolLookup(
                                context,
                                ctrl,
                                definitionsOnly: true,
                              ),
                              icon: const Icon(Icons.travel_explore_rounded),
                            ),
                          ),
                          Tooltip(
                            message: _splitFileUri == null
                                ? 'Pin file in split view'
                                : 'Close split file view',
                            child: IconButton(
                              visualDensity: VisualDensity.compact,
                              iconSize: 16,
                              onPressed: () => setState(() {
                                if (_splitFileUri == null) {
                                  _splitFileUri = ctrl.openedFileUri;
                                  _splitFileContent = _editorCtrl.text;
                                } else {
                                  _splitFileUri = null;
                                  _splitFileContent = '';
                                }
                              }),
                              icon: Icon(
                                Icons.vertical_split_outlined,
                                color: _splitFileUri != null ? scheme.primary : null,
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
                      ),
                    ),
                    if (ctrl.openedFileConflict != null)
                      TextButton.icon(
                        onPressed: () => _compareFileConflict(ctrl),
                        icon: const Icon(Icons.warning_amber_rounded, size: 16),
                        label: const Text('File changed on disk · Compare'),
                      ),
                    if (_fileFindOpen)
                      Container(
                        color: scheme.surfaceContainerLow,
                        padding: const EdgeInsets.fromLTRB(10, 4, 8, 6),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _findCtrl,
                                    focusNode: _findFocusNode,
                                    style: Theme.of(context).textTheme.bodySmall,
                                    onChanged: (v) {
                                      _editorCtrl.searchQuery = v;
                                      setState(() {});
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
                                    '${searchPattern.allMatches(_editorCtrl.text).length} hits',
                                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                          color: scheme.onSurfaceVariant,
                                        ),
                                  ),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  iconSize: 14,
                                  onPressed: () {
                                    _findCtrl.clear();
                                    _editorCtrl.searchQuery = '';
                                    setState(() => _fileFindOpen = false);
                                  },
                                  icon: const Icon(Icons.close_rounded),
                                ),
                              ],
                            ),
                            if (_editMode)
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: _replaceCtrl,
                                      style: Theme.of(context).textTheme.bodySmall,
                                      decoration: const InputDecoration(
                                        hintText: 'Replace with…',
                                        isDense: true,
                                        border: InputBorder.none,
                                      ),
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: () => _replaceInFile(all: false),
                                    style: TextButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                    ),
                                    child: const Text('Replace'),
                                  ),
                                  TextButton(
                                    onPressed: () => _replaceInFile(all: true),
                                    style: TextButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                    ),
                                    child: const Text('All'),
                                  ),
                                ],
                              ),
                          ],
                        ),
                      ),
                    Expanded(
                      child: Row(
                        children: [
                          Expanded(
                            child: switch (ctrl.openedFileKind) {
                              FilePreviewKind.image => _buildImagePreview(
                                  context,
                                  fileUriToPath(ctrl.openedFileUri!),
                                  ctrl.openedFileSizeBytes,
                                ),
                              FilePreviewKind.binary => _buildBinaryFileCard(
                                  context,
                                  fileUriToPath(ctrl.openedFileUri!),
                                  ctrl.openedFileSizeBytes,
                                ),
                              FilePreviewKind.markdown ||
                              FilePreviewKind.notebook when _previewMode =>
                                _buildRichFilePreview(
                                  context,
                                  ctrl.openedFileUri!,
                                  _editorCtrl.text,
                                  ctrl.settings.codeFontSize,
                                ),
                              _ => !_editMode
                                  ? HighlightedCodeViewer(
                                      key: ValueKey(ctrl.openedFileUri),
                                      content: _editorCtrl.text,
                                      filePath: fileUriToPath(ctrl.openedFileUri!),
                                      fontSize: ctrl.settings.codeFontSize - 0.5,
                                      highlightStartLine: ctrl.openedFileHighlightStart,
                                      highlightEndLine: ctrl.openedFileHighlightEnd,
                                      addedLineNumbers: _addedLinesForUri(
                                        ctrl,
                                        ctrl.openedFileUri!,
                                      ),
                                      onStartLineComment: () {
                                        _fileCommentTarget = ctrl.captureChatDraft();
                                      },
                                      onAddLineComment: (lineNo, comment) {
                                        final fsPath =
                                            fileUriToPath(ctrl.openedFileUri!);
                                        final note = '@$fsPath#L$lineNo $comment';
                                        final added = ctrl.appendToChatDraft(
                                          note,
                                          target: _fileCommentTarget,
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
                                            widget.activeTab != InspectorTab.files) {
                                          return KeyEventResult.ignored;
                                        }
                                        final keyboard = HardwareKeyboard.instance;
                                        if ((keyboard.isControlPressed &&
                                                !keyboard.isAltPressed) ||
                                            keyboard.isMetaPressed) {
                                          if (event.logicalKey == LogicalKeyboardKey.keyS) {
                                            ctrl.saveOpenedFile();
                                            return KeyEventResult.handled;
                                          }
                                          if (event.logicalKey == LogicalKeyboardKey.keyF) {
                                            _openFileFind();
                                            return KeyEventResult.handled;
                                          }
                                          return KeyEventResult.ignored;
                                        }
                                        if (isImeComposing(_editorCtrl.value)) {
                                          return KeyEventResult.ignored;
                                        }
                                        if (event.logicalKey == LogicalKeyboardKey.tab) {
                                          final before = _editorCtrl.text;
                                          if (keyboard.isShiftPressed) {
                                            _editorCtrl.outdent();
                                          } else {
                                            _editorCtrl.insertTab();
                                          }
                                          if (_editorCtrl.text != before) {
                                            ctrl.updateOpenedFileContent(_editorCtrl.text);
                                          }
                                          return KeyEventResult.handled;
                                        }
                                        if (event.logicalKey == LogicalKeyboardKey.enter ||
                                            event.logicalKey ==
                                                LogicalKeyboardKey.numpadEnter) {
                                          final before = _editorCtrl.text;
                                          _editorCtrl.insertNewlineWithAutoIndent();
                                          if (_editorCtrl.text != before) {
                                            ctrl.updateOpenedFileContent(_editorCtrl.text);
                                          }
                                          return KeyEventResult.handled;
                                        }
                                        final ch = event.character;
                                        if (ch != null &&
                                            _editorCtrl.tryAutoClosePair(ch)) {
                                          ctrl.updateOpenedFileContent(_editorCtrl.text);
                                          return KeyEventResult.handled;
                                        }
                                        return KeyEventResult.ignored;
                                      },
                                      child: Padding(
                                        padding: const EdgeInsets.all(10),
                                        child: TextField(
                                          controller: _editorCtrl,
                                          focusNode: _editorFocusNode,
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
                                          decoration: const InputDecoration(
                                            border: InputBorder.none,
                                          ),
                                        ),
                                      ),
                                    ),
                            },
                          ),
                          if (_splitFileUri != null &&
                              _splitFileUri != ctrl.openedFileUri) ...[
                            VerticalDivider(
                              width: 1,
                              color: scheme.outlineVariant.withValues(alpha: 0.35),
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Container(
                                    color: scheme.surfaceContainerLow,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 4,
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            p.basename(fileUriToPath(_splitFileUri!)),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: Theme.of(context)
                                                .textTheme
                                                .labelSmall
                                                ?.copyWith(fontFamily: 'Consolas'),
                                          ),
                                        ),
                                        InkWell(
                                          onTap: () => setState(() {
                                            _splitFileUri = null;
                                            _splitFileContent = '';
                                          }),
                                          child: const Icon(Icons.close_rounded, size: 14),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Expanded(
                                    child: HighlightedCodeViewer(
                                      content: _splitFileContent,
                                      filePath: fileUriToPath(_splitFileUri!),
                                      fontSize: ctrl.settings.codeFontSize - 0.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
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

  Future<void> _revealInFileManager(String fsPath) async {
    final cmd = buildRevealInFileManagerCommand(fsPath, isDirectory: false);
    if (cmd == null) return;
    try {
      await Process.start(cmd.executable, cmd.arguments);
    } catch (_) {}
  }

  Future<void> _openExternally(String fsPath) async {
    final cmd = buildExternalFileOpenCommand(fsPath);
    if (cmd == null) return;
    try {
      await Process.start(cmd.executable, cmd.arguments);
    } catch (_) {}
  }

  String _formatBytes(int? bytes) {
    if (bytes == null) return '';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  Widget _buildImagePreview(
    BuildContext context,
    String fsPath,
    int? sizeBytes,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final file = File(fsPath);
    final exists = file.existsSync();
    final sizeLabel = _formatBytes(sizeBytes);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: exists
              ? InteractiveViewer(
                  minScale: 0.25,
                  maxScale: 5.0,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Image.file(
                        file,
                        fit: BoxFit.contain,
                        errorBuilder: (_, _, _) => Text(
                          'Unable to decode image.',
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.error,
                          ),
                        ),
                      ),
                    ),
                  ),
                )
              : Center(
                  child: Text(
                    'File not found on disk.',
                    style: textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          color: scheme.surfaceContainerLow,
          child: Row(
            children: [
              Text(
                '${p.extension(fsPath).toUpperCase().replaceFirst('.', '')}'
                '${sizeLabel.isNotEmpty ? ' · $sizeLabel' : ''}',
                style: textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: () => _revealInFileManager(fsPath),
                icon: const Icon(Icons.folder_open_outlined, size: 15),
                label: const Text('Reveal'),
                style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
              ),
              const SizedBox(width: 4),
              FilledButton.tonalIcon(
                onPressed: () => _openExternally(fsPath),
                icon: const Icon(Icons.open_in_new_rounded, size: 15),
                label: const Text('Open'),
                style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildBinaryFileCard(
    BuildContext context,
    String fsPath,
    int? sizeBytes,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final ext = p.extension(fsPath).toLowerCase();
    final icon = switch (ext) {
      '.pdf' => Icons.picture_as_pdf_outlined,
      '.zip' || '.7z' || '.rar' || '.tar' || '.gz' => Icons.folder_zip_outlined,
      '.mp4' || '.mkv' || '.avi' || '.mov' || '.webm' => Icons.video_file_outlined,
      '.mp3' || '.wav' || '.flac' || '.ogg' => Icons.audio_file_outlined,
      _ => Icons.insert_drive_file_outlined,
    };
    final sizeLabel = _formatBytes(sizeBytes);

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ExpressiveCard(
          color: scheme.surfaceContainerLow,
          corner: ExpressiveShape.large,
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 42, color: scheme.primary),
              const SizedBox(height: 12),
              Text(
                p.basename(fsPath),
                textAlign: TextAlign.center,
                style: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 4),
              Text(
                '${ext.isNotEmpty ? ext.substring(1).toUpperCase() : 'Binary'} file'
                '${sizeLabel.isNotEmpty ? ' · $sizeLabel' : ''}',
                style: textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'This file cannot be displayed in the text editor.',
                textAlign: TextAlign.center,
                style: textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => _revealInFileManager(fsPath),
                    icon: const Icon(Icons.folder_open_outlined, size: 16),
                    label: const Text('Reveal in File Manager'),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: () => _openExternally(fsPath),
                    icon: const Icon(Icons.open_in_new_rounded, size: 16),
                    label: const Text('Open Externally'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Set<int> _addedLinesForUri(AgyController ctrl, String uri) {
    final norm = fileUriToPath(uri).replaceAll('\\', '/').toLowerCase();
    final match = ctrl.activeDiffs
        .where((d) =>
            fileUriToPath(d.uri).replaceAll('\\', '/').toLowerCase() == norm)
        .firstOrNull;
    if (match == null) return const {};
    final diff = _cachedDiffFor(match);
    final out = <int>{};
    for (final r in diff.rawRows) {
      if (r.kind == DiffRowKind.added && r.newLine != null) {
        out.add(r.newLine!);
      }
    }
    return out;
  }

  Widget _buildRichFilePreview(
    BuildContext context,
    String uri,
    String content,
    double codeFontSize,
  ) {
    final lower = uri.toLowerCase();
    if (lower.endsWith('.ipynb')) {
      return _buildNotebookPreview(context, content, codeFontSize);
    }
    final isArtifactDoc = lower.contains('/brain/') ||
        lower.contains('\\brain\\') ||
        lower.endsWith('implementation_plan.md') ||
        lower.endsWith('walkthrough.md');
    final scheme = Theme.of(context).colorScheme;
    final mdScroll = SingleChildScrollView(
      padding: const EdgeInsets.all(14),
      child: AgyMarkdownView(
        data: content,
        codeFontSize: codeFontSize,
        onOpenFile: widget.controller.openFile,
        onAddToChat: (quote) {
          final fsPath = fileUriToPath(uri);
          final note = '@$fsPath\n> ${quote.replaceAll('\n', '\n> ')}\n';
          final added = widget.controller.appendToChatDraft(note);
          if (added && context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Added selection comment to chat draft'),
                duration: Duration(seconds: 2),
              ),
            );
          }
        },
      ),
    );
    if (!isArtifactDoc) return mdScroll;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: mdScroll),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: scheme.surfaceContainer,
            border: Border(
              top: BorderSide(
                color: scheme.outlineVariant.withValues(alpha: 0.3),
              ),
            ),
          ),
          child: Row(
            children: [
              Icon(Icons.auto_awesome_outlined, size: 15, color: scheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Select any text to add review feedback, or proceed.',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: () => widget.controller.sendMessage('Proceed'),
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                ),
                child: const Text('Proceed'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildNotebookPreview(
    BuildContext context,
    String rawJson,
    double codeFontSize,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    try {
      final decoded = jsonDecode(rawJson);
      final cells = (decoded is Map<String, dynamic> ? decoded['cells'] : null)
              as List<dynamic>? ??
          const [];
      if (cells.isEmpty) {
        return Center(
          child: Text(
            'Empty notebook.',
            style: textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        );
      }
      return ListView.separated(
        padding: const EdgeInsets.all(12),
        itemCount: cells.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (context, idx) {
          final cell = cells[idx] is Map<String, dynamic>
              ? cells[idx] as Map<String, dynamic>
              : const <String, dynamic>{};
          final type = cell['cell_type']?.toString() ?? 'code';
          final rawSrc = cell['source'];
          final src = rawSrc is List
              ? rawSrc.map((e) => e.toString()).join()
              : (rawSrc?.toString() ?? '');
          if (type == 'markdown') {
            return AgyMarkdownView(
              data: src,
              codeFontSize: codeFontSize,
              onOpenFile: widget.controller.openFile,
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
                } catch (_) {}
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
                    fontFamily: 'Consolas',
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
                        fontFamily: 'Consolas',
                        fontSize: codeFontSize - 0.5,
                        height: 1.4,
                      ),
                    ),
                  ),
                ),
                if (outText.isNotEmpty || errText.isNotEmpty || outImages.isNotEmpty) ...[
                  Divider(
                    height: 16,
                    color: scheme.outlineVariant.withValues(alpha: 0.35),
                  ),
                  if (outText.isNotEmpty)
                    SelectableText(
                      outText.toString().trimRight(),
                      style: TextStyle(
                        fontFamily: 'Consolas',
                        fontSize: codeFontSize - 1,
                        color: scheme.onSurfaceVariant,
                        height: 1.35,
                      ),
                    ),
                  if (errText.isNotEmpty)
                    SelectableText(
                      errText.toString().trimRight(),
                      style: TextStyle(
                        fontFamily: 'Consolas',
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
        },
      );
    } catch (e) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            'Could not parse notebook JSON: $e',
            style: textTheme.bodySmall?.copyWith(color: scheme.error),
          ),
        ),
      );
    }
  }

  String _relativeDirFor(String uri, AgyController ctrl) {
    final fsPath = fileUriToPath(uri).replaceAll('\\', '/');
    final wsUri = ctrl.settings.activeWorkspaceUri;
    var rel = fsPath;
    if (wsUri != null && wsUri.isNotEmpty) {
      final wsPath = fileUriToPath(wsUri).replaceAll('\\', '/');
      final prefix = wsPath.endsWith('/') ? wsPath : '$wsPath/';
      if (rel.toLowerCase().startsWith(prefix.toLowerCase())) {
        rel = rel.substring(prefix.length);
      }
    }
    final parts = rel.split('/').where((s) => s.isNotEmpty).toList();
    if (parts.length <= 1) return '';
    return parts.sublist(0, parts.length - 1).join('/');
  }

  List<({int stepIndex, String label, Set<String> fileUris})> _collectReviewTurns(
    AgyController ctrl,
  ) {
    final steps = ctrl.activeSteps;
    final turns = <({int stepIndex, String label, Set<String> fileUris})>[];
    int? curStepIdx;
    String curLabel = '';
    Set<String> curFiles = {};

    void flush() {
      if (curStepIdx != null && curFiles.isNotEmpty) {
        turns.add((
          stepIndex: curStepIdx,
          label: curLabel,
          fileUris: curFiles,
        ));
      }
    }

    for (final s in steps) {
      if (s.kind == ChatStepKind.userInput) {
        flush();
        curStepIdx = s.index;
        final raw = s.text.replaceAll(RegExp(r'\s+'), ' ').trim();
        curLabel = raw.isEmpty
            ? 'Turn ${turns.length + 1}'
            : (raw.length > 52 ? '${raw.substring(0, 52)}…' : raw);
        curFiles = {};
      } else if (curStepIdx != null &&
          s.kind == ChatStepKind.codeAction &&
          s.fileUri != null &&
          s.fileUri!.isNotEmpty) {
        curFiles.add(fileUriToPath(s.fileUri!).replaceAll('\\', '/').toLowerCase());
      }
    }
    flush();
    return turns;
  }

  Future<void> _showQuickCommitDialog(BuildContext context, AgyController ctrl) async {
    final msgCtrl = TextEditingController(text: _commitCtrl.text);
    var generating = false;
    var committing = false;
    String? commitError;
    final generation = ctrl.workspaceGeneration;
    await showManagedDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (dialogCtx, setDialogState) {
          final scheme = Theme.of(dialogCtx).colorScheme;
          return AlertDialog(
            title: const Text('Commit Changes'),
            content: SizedBox(
              width: 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: msgCtrl,
                    autofocus: true,
                    maxLines: 3,
                    minLines: 2,
                    decoration: InputDecoration(
                      hintText: 'Enter commit message…',
                      filled: true,
                      fillColor: scheme.surfaceContainerHigh,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: generating || committing
                          ? null
                          : () async {
                              setDialogState(() => generating = true);
                              String? generated;
                              try {
                                generated = await ctrl.generateCommitMessage();
                              } catch (_) {
                              } finally {
                                if (dialogCtx.mounted) {
                                  setDialogState(() {
                                    generating = false;
                                    if (generated != null &&
                                        generated.isNotEmpty) {
                                      msgCtrl.text = generated;
                                    }
                                  });
                                }
                              }
                            },
                      icon: generating
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.auto_awesome_outlined, size: 16),
                      label: const Text('Generate message'),
                    ),
                  ),
                  if (commitError != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      commitError!,
                      style: Theme.of(dialogCtx)
                          .textTheme
                          .bodySmall
                          ?.copyWith(color: scheme.error),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: committing ? null : () => Navigator.of(dialogCtx).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: committing
                    ? null
                    : () async {
                        if (generation != ctrl.workspaceGeneration) {
                          Navigator.of(dialogCtx).pop();
                          return;
                        }
                        final text = msgCtrl.text.trim();
                        if (text.isEmpty) return;
                        setDialogState(() {
                          committing = true;
                          commitError = null;
                        });
                        var ok = false;
                        String? err;
                        try {
                          ok = await ctrl.gitCommit(text);
                          if (!ok) {
                            err = ctrl.lastError ?? 'Commit failed';
                          }
                        } catch (e) {
                          err = e.toString();
                        } finally {
                          if (dialogCtx.mounted) {
                            setDialogState(() {
                              committing = false;
                              commitError = ok ? null : err;
                            });
                          }
                        }
                        if (!ok || !mounted || !dialogCtx.mounted) return;
                        _commitCtrl.clear();
                        Navigator.of(dialogCtx).pop();
                        try {
                          await ctrl.refreshActiveDiffs();
                        } catch (_) {}
                      },
                child: committing
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Commit'),
              ),
            ],
          );
        },
      ),
    );
    msgCtrl.dispose();
  }

  Widget _buildDiffsTab(BuildContext context, AgyController ctrl) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final allDiffs = ctrl.activeDiffs;
    final snapshotsByUri = {for (final d in allDiffs) d.uri: _snapshotOf(d)};
    _acceptedDiffsByUri.removeWhere((uri, snapshot) {
      if (snapshotsByUri[uri] == snapshot) return false;
      _collapsedDiffUris.remove(uri);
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

    final turns = _collectReviewTurns(ctrl);
    final selectedTurn = _selectedTurnStepIndex == null
        ? null
        : turns.where((t) => t.stepIndex == _selectedTurnStepIndex).firstOrNull;
    final visibleDiffs = selectedTurn == null
        ? allDiffs
        : allDiffs.where((d) {
            final norm = fileUriToPath(d.uri).replaceAll('\\', '/').toLowerCase();
            return selectedTurn.fileUris.contains(norm);
          }).toList();
    final diffs = visibleDiffs.isNotEmpty ? visibleDiffs : allDiffs;

    final activeUri = diffs.any((d) => d.uri == _selectedDiffUri)
        ? _selectedDiffUri!
        : diffs.first.uri;
    final allCollapsed = diffs.every((d) => _collapsedDiffUris.contains(d.uri));

    final reviewFiles = diffs.map((d) {
      final fsPath = fileUriToPath(d.uri);
      final relDir = _relativeDirFor(d.uri, ctrl);
      final isImg =
          AgyController.classifyFilePreviewKind(fsPath) == FilePreviewKind.image;
      if (isImg) {
        // The text diff RPC has no exact binary snapshots from the agent edit.
        Uint8List? diskBytes;
        try {
          final f = File(fsPath);
          if (f.existsSync()) diskBytes = f.readAsBytesSync();
        } catch (_) {}
        return ReviewDiffFile(
          uri: d.uri,
          filePath: fsPath,
          fileName: d.displayName,
          displayDir: relDir,
          diff: const ComputedDiff(rawRows: [], addedCount: 0, removedCount: 0),
          collapsed: _collapsedDiffUris.contains(d.uri),
          accepted: _acceptedDiffsByUri.containsKey(d.uri),
          customCardBuilder: (_) => VisualImageDiffCard(
            filePath: fsPath,
            fileName: d.displayName,
            displayDir: relDir,
            afterBytes: diskBytes,
            beforeUnavailable: true,
            afterLabel: 'On disk',
            onOpenFile: () {
              ctrl.openFile(d.uri);
              widget.onTabChanged(InspectorTab.files);
            },
          ),
        );
      }
      final asyncDiff = _cachedDiffOrScheduleAsync(d);
      return ReviewDiffFile(
        uri: d.uri,
        filePath: fsPath,
        fileName: d.displayName,
        displayDir: relDir,
        diff: asyncDiff ??
            const ComputedDiff(rawRows: [], addedCount: 0, removedCount: 0),
        loading: asyncDiff == null,
        collapsed: _collapsedDiffUris.contains(d.uri),
        accepted: _acceptedDiffsByUri.containsKey(d.uri),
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
        // Antigravity 2.0 Review Sub-Toolbar: For Turn selector + total +X -Y + Commit split button
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 2, 10, 8),
          child: Wrap(
            spacing: 4,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 180),
                child: PopupMenuButton<int?>(
                  tooltip: 'Filter changes by turn',
                  padding: EdgeInsets.zero,
                  onSelected: (val) => setState(() => _selectedTurnStepIndex = val),
                  itemBuilder: (_) => [
                    PopupMenuItem<int?>(
                      value: null,
                      child: Text('Uncommitted (${allDiffs.length} files)'),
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
                            selectedTurn?.label ?? 'Uncommitted',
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
              ),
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
              // Primary Commit split button (kequi style)
              Material(
                color: scheme.primary,
                borderRadius: BorderRadius.circular(999),
                clipBehavior: Clip.antiAlias,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    InkWell(
                      onTap: () => _showQuickCommitDialog(context, ctrl),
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
                          _showQuickCommitDialog(context, ctrl);
                        } else if (action == 'git') {
                          widget.onTabChanged(InspectorTab.git);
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
              ),
              const SizedBox(width: 4),
              IconButton(
                tooltip: _expandAllDiffHunks ? 'Collapse unchanged lines' : 'Expand all lines',
                visualDensity: VisualDensity.compact,
                iconSize: 16,
                onPressed: () => setState(() => _expandAllDiffHunks = !_expandAllDiffHunks),
                icon: Icon(
                  _expandAllDiffHunks
                      ? Icons.unfold_less_rounded
                      : Icons.unfold_more_rounded,
                  color: _expandAllDiffHunks ? scheme.primary : scheme.onSurfaceVariant,
                ),
              ),
              IconButton(
                tooltip: allCollapsed ? 'Expand all files' : 'Collapse all files',
                visualDensity: VisualDensity.compact,
                iconSize: 16,
                onPressed: () => setState(() {
                  if (allCollapsed) {
                    _collapsedDiffUris.clear();
                  } else {
                    _collapsedDiffUris.addAll(diffs.map((d) => d.uri));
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
                tooltip: _showReviewSidebar ? 'Hide Agent Edits sidebar' : 'Show Agent Edits sidebar',
                visualDensity: VisualDensity.compact,
                iconSize: 16,
                onPressed: () => setState(() => _showReviewSidebar = !_showReviewSidebar),
                icon: Icon(
                  Icons.view_sidebar_outlined,
                  color: _showReviewSidebar ? scheme.primary : scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        // Main Review split: stacked multi-file diff on left + Agent Edits sidebar on right
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final showSidebar = _showReviewSidebar && constraints.maxWidth >= 520;
              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: RepaintBoundary(
                      child: VirtualizedReviewDiffList(
                        key: _reviewListKey,
                        scrollController: _diffScrollCtrl,
                        files: reviewFiles,
                        fontSize: ctrl.settings.codeFontSize - 0.5,
                        expandAllHunks: _expandAllDiffHunks,
                        padding: EdgeInsets.fromLTRB(
                          10,
                          0,
                          showSidebar ? 6 : 10,
                          14,
                        ),
                        onToggleFileCollapse: (uri) => setState(() {
                          if (_collapsedDiffUris.contains(uri)) {
                            _collapsedDiffUris.remove(uri);
                          } else {
                            _collapsedDiffUris.add(uri);
                          }
                        }),
                        onAcceptFile: (uri) => setState(() {
                          final snapshot = snapshotsByUri[uri];
                          if (snapshot == null) return;
                          if (_acceptedDiffsByUri.remove(uri) == null) {
                            _acceptedDiffsByUri[uri] = snapshot;
                            _collapsedDiffUris.add(uri);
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
                          widget.onTabChanged(InspectorTab.files);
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
                          _reviewCommentTarget = ctrl.captureChatDraft();
                        },
                        onAddLineComment: (uri, fsPath, lineNo, comment) {
                          final note = '@$fsPath#L$lineNo $comment';
                          final added = ctrl.appendToChatDraft(
                            note,
                            target: _reviewCommentTarget,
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
                    ),
                  ),
                  if (showSidebar)
                    Container(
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
                                final relDir = _relativeDirFor(d.uri, ctrl);
                                final shortDir = relDir.length > 16
                                    ? '…${relDir.substring(relDir.length - 14)}'
                                    : relDir;
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 2),
                                  child: Material(
                                    color: isSelected
                                        ? scheme.secondaryContainer.withValues(alpha: 0.7)
                                        : Colors.transparent,
                                    borderRadius: ExpressiveShape.radius(
                                      ExpressiveShape.small,
                                    ),
                                    clipBehavior: Clip.antiAlias,
                                    child: InkWell(
                                      onTap: () {
                                        setState(() {
                                          _selectedDiffUri = d.uri;
                                          _collapsedDiffUris.remove(d.uri);
                                        });
                                        WidgetsBinding.instance.addPostFrameCallback((_) {
                                          _scrollToDiffFile(d.uri);
                                        });
                                      },
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 6,
                                        ),
                                        child: Row(
                                          children: [
                                            Icon(
                                              badge.icon,
                                              size: 13,
                                              color: badge.color,
                                            ),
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
                                                final isDel = d.modifiedContent.isEmpty &&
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
                    ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Future<void> _loadGitWorktrees(String repoPath, {bool force = false}) async {
    if (repoPath.isEmpty || _loadingWorktrees) return;
    if (!force && _worktreesRepoPath == repoPath) return;
    final request = ++_worktreesRequest;
    _worktreesRepoPath = repoPath;
    _loadingWorktrees = true;
    try {
      final res = await Process.run(
        'git',
        ['worktree', 'list', '--porcelain'],
        workingDirectory: fileUriToPath(repoPath),
      );
      if (res.exitCode != 0 || !mounted || request != _worktreesRequest) return;
      final parsed = <({String path, String branch})>[];
      String? curPath;
      String curBranch = '';
      for (final raw in const LineSplitter().convert(res.stdout.toString())) {
        final line = raw.trim();
        if (line.startsWith('worktree ')) {
          if (curPath != null) {
            parsed.add((path: curPath, branch: curBranch));
          }
          curPath = line.substring('worktree '.length).trim();
          curBranch = '';
        } else if (line.startsWith('branch ')) {
          curBranch = line
              .substring('branch '.length)
              .replaceFirst('refs/heads/', '')
              .trim();
        } else if (line == 'detached') {
          curBranch = 'detached HEAD';
        }
      }
      if (curPath != null) {
        parsed.add((path: curPath, branch: curBranch));
      }
      if (mounted) {
        setState(() => _worktrees = parsed);
      }
    } catch (_) {
    } finally {
      if (request == _worktreesRequest) _loadingWorktrees = false;
    }
  }

  Future<void> _createWorktreeDialog(
    BuildContext context,
    AgyController ctrl,
    String repoPath,
  ) async {
    final branchCtrl = TextEditingController();
    final generation = ctrl.workspaceGeneration;
    final branch = await showManagedDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('New Git Worktree'),
        content: TextField(
          controller: branchCtrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'New branch name',
            hintText: 'feat/my-task',
          ),
          onSubmitted: (v) => Navigator.of(ctx).pop(v.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(branchCtrl.text.trim()),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    branchCtrl.dispose();
    if (!mounted || generation != ctrl.workspaceGeneration || branch == null || branch.isEmpty) {
      return;
    }
    final root = fileUriToPath(repoPath);
    final safeDir = branch.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final targetDir = p.join(
      p.dirname(root),
      '${p.basename(root)}-$safeDir',
    );
    try {
      final res = await Process.run(
        'git',
        ['worktree', 'add', '-b', branch, targetDir],
        workingDirectory: root,
      );
      if (res.exitCode == 0) {
        if (!mounted || generation != ctrl.workspaceGeneration) return;
        await _loadGitWorktrees(repoPath, force: true);
        if (mounted && generation == ctrl.workspaceGeneration) {
          await ctrl.openWorkspace(targetDir);
        }
      } else if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('git worktree failed: ${res.stderr}')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('git worktree failed: $e')),
        );
      }
    }
  }

  Future<void> _refreshGitMeta(AgyController ctrl) async {
    final generation = ctrl.workspaceGeneration;
    final request = ++_gitMetaRequest;
    final branches = await ctrl.gitListBranches();
    if (!mounted || ctrl != widget.controller || generation != ctrl.workspaceGeneration ||
        request != _gitMetaRequest) {
      return;
    }
    final commits = await ctrl.gitLog(limit: 12);
    if (!mounted || ctrl != widget.controller || generation != ctrl.workspaceGeneration ||
        request != _gitMetaRequest) {
      return;
    }
    setState(() {
      _gitBranches = branches;
      _gitCommits = commits;
    });
  }

  Future<void> _runGitAction(
    BuildContext context,
    AgyController ctrl,
    String label,
    Future<({bool ok, String output})> Function() fn,
  ) async {
    if (_gitBusy) return;
    final generation = ctrl.workspaceGeneration;
    setState(() => _gitBusy = true);
    ({bool ok, String output}) res;
    try {
      res = await fn();
    } catch (e) {
      res = (ok: false, output: e.toString());
    }
    if (!mounted) return;
    setState(() => _gitBusy = false);
    if (generation != ctrl.workspaceGeneration) return;
    await _refreshGitMeta(ctrl);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            res.ok
                ? '$label succeeded${res.output.isNotEmpty ? ': ${res.output.split('\n').first}' : ''}'
                : '$label failed: ${res.output}',
          ),
          duration: const Duration(seconds: 3),
        ),
      );
    }
  }

  Future<void> _openGitInlineDiff(
    AgyController ctrl,
    VcsState snapshot,
    VcsChangeItem change,
  ) async {
    final request = ++_gitInlineDiffRequest;
    final generation = ctrl.workspaceGeneration;
    ({List<int>? original, List<int>? modified})? contents;
    try {
      contents = await ctrl.gitChangeDiff(snapshot, change);
    } on FileSystemException {
      // The working file may have moved or been deleted after reading Git.
    }
    if (!mounted || request != _gitInlineDiffRequest ||
        generation != ctrl.workspaceGeneration || widget.controller != ctrl) {
      return;
    }
    final before = contents?.original;
    final after = contents?.modified;
    final binary = AgyController.classifyFilePreviewKind(change.path) == FilePreviewKind.image ||
        AgyController.classifyFilePreviewKind(change.path) == FilePreviewKind.binary ||
        (before != null && AgyController.isLikelyBinaryBytes(before)) ||
        (after != null && AgyController.isLikelyBinaryBytes(after));
    setState(() {
      _gitInlineDiffPath = change.path;
      _gitInlineDiffMessage = contents == null
          ? 'Could not load this Git diff.'
          : binary
              ? before == null
                  ? 'Binary file added'
                  : after == null
                      ? 'Binary file removed'
                      : listEquals(before, after)
                          ? 'Binary content unchanged'
                          : 'Binary file changed'
              : null;
      _gitInlineDiffOrig = before == null || binary ? '' : utf8.decode(before, allowMalformed: true);
      _gitInlineDiffMod = after == null || binary ? '' : utf8.decode(after, allowMalformed: true);
    });
  }

  Future<void> _showCreateBranchDialog(
    BuildContext context,
    AgyController ctrl,
  ) async {
    final nameCtrl = TextEditingController();
    final generation = ctrl.workspaceGeneration;
    final name = await showManagedDialog<String>(
      context: context,
      builder: (dCtx) => AlertDialog(
        title: const Text('Create Branch'),
        content: TextField(
          controller: nameCtrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'feature/my-branch'),
          onSubmitted: (v) => Navigator.of(dCtx).pop(v.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dCtx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dCtx).pop(nameCtrl.text.trim()),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    nameCtrl.dispose();
    if (name != null && name.isNotEmpty && context.mounted && generation == ctrl.workspaceGeneration) {
      await _runGitAction(context, ctrl, 'Create branch $name', () => ctrl.gitCreateBranch(name));
    }
  }

  Widget _buildGitTab(BuildContext context, AgyController ctrl) {
    final scheme = Theme.of(context).colorScheme;
    final vcs = ctrl.vcsState;
    final generation = ctrl.workspaceGeneration;
    bool isCurrent() => mounted && widget.controller == ctrl &&
        generation == ctrl.workspaceGeneration;
    if (vcs.repoPath.isNotEmpty && !_gitMetaRequested && !_gitBusy) {
      _gitMetaRequested = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (isCurrent()) _refreshGitMeta(ctrl);
      });
    }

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
                    child: PopupMenuButton<String>(
                      tooltip: 'Switch or manage branches',
                      onSelected: (val) async {
                        if (!isCurrent()) return;
                        if (val == '__create__') {
                          await _showCreateBranchDialog(context, ctrl);
                        } else if (val.startsWith('del:')) {
                          final b = val.substring(4);
                          await _runGitAction(
                            context,
                            ctrl,
                            'Delete branch $b',
                            () => ctrl.gitDeleteBranch(b),
                          );
                        } else {
                          await _runGitAction(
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
                              Text('New branch…'),
                            ],
                          ),
                        ),
                        const PopupMenuDivider(),
                        for (final b in _gitBranches)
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
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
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
                    Text(
                      '↑${vcs.commitsAhead} ↓${vcs.commitsBehind}',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                    ),
                ],
              ),
              if (vcs.currentRef.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    ActionChip(
                      visualDensity: VisualDensity.compact,
                      avatar: const Icon(Icons.sync_rounded, size: 14),
                      label: const Text('Fetch'),
                      onPressed: _gitBusy
                          ? null
                          : () {
                              if (isCurrent()) _runGitAction(context, ctrl, 'Fetch', ctrl.gitFetch);
                            },
                    ),
                    ActionChip(
                      visualDensity: VisualDensity.compact,
                      avatar: const Icon(Icons.download_rounded, size: 14),
                      label: const Text('Pull'),
                      onPressed: _gitBusy
                          ? null
                          : () {
                              if (isCurrent()) _runGitAction(context, ctrl, 'Pull', ctrl.gitPull);
                            },
                    ),
                    ActionChip(
                      visualDensity: VisualDensity.compact,
                      avatar: const Icon(Icons.upload_rounded, size: 14),
                      label: const Text('Push'),
                      onPressed: _gitBusy
                          ? null
                          : () {
                              if (isCurrent()) _runGitAction(context, ctrl, 'Push', ctrl.gitPush);
                            },
                    ),
                    ActionChip(
                      visualDensity: VisualDensity.compact,
                      avatar: const Icon(Icons.inventory_2_outlined, size: 14),
                      label: const Text('Stash'),
                      onPressed: _gitBusy
                          ? null
                          : () {
                              if (isCurrent()) _runGitAction(context, ctrl, 'Stash', ctrl.gitStashPush);
                            },
                    ),
                    ActionChip(
                      visualDensity: VisualDensity.compact,
                      avatar: const Icon(Icons.unarchive_outlined, size: 14),
                      label: const Text('Pop'),
                      onPressed: _gitBusy
                          ? null
                          : () {
                              if (isCurrent()) _runGitAction(context, ctrl, 'Stash pop', ctrl.gitStashPop);
                            },
                    ),
                  ],
                ),
              ],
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
                      onPressed: ctrl.serverStatus.isRunning && !_gitBusy
                          ? () async {
                              if (!isCurrent()) return;
                              setState(() => _gitBusy = true);
                              var ok = false;
                              String? err;
                              try {
                                ok = await ctrl.gitCommit(_commitCtrl.text);
                                if (!ok) {
                                  err = ctrl.lastError ?? 'Commit failed';
                                }
                              } catch (e) {
                                err = e.toString();
                              } finally {
                                if (mounted) {
                                  setState(() => _gitBusy = false);
                                }
                              }
                              if (!isCurrent()) return;
                              if (ok) {
                                _commitCtrl.clear();
                                await _refreshGitMeta(ctrl);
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
                  FilledButton.tonal(
                    onPressed: ctrl.serverStatus.isRunning && !_gitBusy
                        ? () async {
                            if (!isCurrent()) return;
                            try {
                              final msg = await ctrl.generateCommitMessage();
                              if (isCurrent() && msg != null && msg.isNotEmpty) {
                                _commitCtrl.text = msg;
                              }
                            } catch (_) {}
                          }
                        : null,
                    child: const Icon(Icons.auto_awesome_rounded, size: 18),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (_gitInlineDiffPath != null) ...[
          const SizedBox(height: 10),
          SizedBox(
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
                            'Diff: $_gitInlineDiffPath',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                  fontFamily: 'Consolas',
                                ),
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          iconSize: 15,
                          onPressed: () => setState(() {
                            _gitInlineDiffRequest++;
                            _gitInlineDiffPath = null;
                          }),
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: _gitInlineDiffMessage != null
                        ? Center(child: Text(_gitInlineDiffMessage!))
                        : UnifiedDiffViewer(
                            filePath: _gitInlineDiffPath!,
                            original: _gitInlineDiffOrig,
                            modified: _gitInlineDiffMod,
                            fontSize: ctrl.settings.codeFontSize - 0.5,
                          ),
                  ),
                ],
              ),
            ),
          ),
        ],
        if (vcs.stagedChanges.isNotEmpty) ...[
          ExpressiveSectionHeader('Staged (${vcs.stagedChanges.length})'),
          ExpressiveGroup(
            outerCorner: ExpressiveShape.large,
            children: [
              for (final c in vcs.stagedChanges)
                ExpressiveGroupTile(
                  color: scheme.surface,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  onTap: () => _openGitInlineDiff(ctrl, vcs, c),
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
                        onPressed: _gitBusy
                            ? null
                            : () async {
                                if (!isCurrent()) return;
                                var ok = false;
                                String? err;
                                try {
                                  ok = await ctrl.gitUnstage(
                                    c.path,
                                    snapshot: vcs,
                                  );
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
                  onTap: () => _openGitInlineDiff(ctrl, vcs, c),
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
                        iconSize: 15,
                        tooltip: 'Discard changes',
                        onPressed: () => _runGitAction(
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
                                  content: Text('Git cannot restore ${c.path}.'),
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
                              ) ?? false;
                            },
                          ),
                        ),
                        icon: Icon(Icons.undo_rounded, color: scheme.error),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        iconSize: 16,
                        tooltip: 'Stage',
                        onPressed: _gitBusy
                            ? null
                            : () async {
                                if (!isCurrent()) return;
                                var ok = false;
                                String? err;
                                try {
                                  ok = await ctrl.gitStage(
                                    c.path,
                                    snapshot: vcs,
                                  );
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
        if (_gitCommits.isNotEmpty) ...[
          ExpressiveSectionHeader('Recent Commits (${_gitCommits.length})'),
          ExpressiveGroup(
            outerCorner: ExpressiveShape.large,
            children: [
              for (final cm in _gitCommits)
                ExpressiveGroupTile(
                  color: scheme.surface,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  child: Row(
                    children: [
                      Text(
                        cm.hash,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              fontFamily: 'Consolas',
                              color: scheme.primary,
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          cm.subject,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        cm.when,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
        if (vcs.repoPath.isNotEmpty) ...[
          Builder(
            builder: (context) {
              if (_worktreesRepoPath != vcs.repoPath && !_loadingWorktrees) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (isCurrent()) _loadGitWorktrees(vcs.repoPath);
                });
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: ExpressiveSectionHeader(
                          'Worktrees (${_worktrees.length})',
                        ),
                      ),
                      TextButton.icon(
                        onPressed: () {
                          if (isCurrent()) _createWorktreeDialog(context, ctrl, vcs.repoPath);
                        },
                        icon: const Icon(Icons.add_rounded, size: 15),
                        label: const Text('New'),
                      ),
                    ],
                  ),
                  if (_worktrees.isNotEmpty)
                    ExpressiveGroup(
                      outerCorner: ExpressiveShape.large,
                      children: [
                        for (final wt in _worktrees)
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
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall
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
                                              fontFamily: 'Consolas',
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
        ],
      ],
    );
  }

  Widget _buildTerminalTab(BuildContext context, AgyController ctrl) {
    final scheme = Theme.of(context).colorScheme;
    final terms = ctrl.terminals;
    final active = ctrl.activeTerminal;
    final otherTerms = terms.where((t) => t.terminalId != active?.terminalId);
    final secondary = _splitTerminalMode
        ? otherTerms.where((t) => t.terminalId == _secondaryTerminalId).firstOrNull ??
            otherTerms.firstOrNull
        : null;
    final revision = _terminalViewRevision;
    final generation = ctrl.terminalGeneration;

    bool canSend(String id) =>
        mounted &&
        widget.activeTab == InspectorTab.terminal &&
        (widget.isTerminalVisible?.call() ?? true) &&
        identical(widget.controller, ctrl) &&
        _terminalViewRevision == revision &&
        ctrl.terminalGeneration == generation &&
        ctrl.activeTerminalId == active?.terminalId &&
        ctrl.canSendTerminalInput(id);

    void send(String id, String input) {
      if (canSend(id)) ctrl.sendTerminalInput(id, input);
    }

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
                        onSelected: (_) {
                          if (t.terminalId != active?.terminalId) {
                            _terminalViewRevision++;
                            _secondaryTerminalId = t.terminalId == secondary?.terminalId
                                ? active?.terminalId
                                : secondary?.terminalId;
                          }
                          ctrl.selectTerminal(t.terminalId);
                        },
                        onDeleted: () => ctrl.closeTerminal(t.terminalId),
                      );
                    },
                  ),
                ),
              ),
              if (terms.length >= 2)
                IconButton(
                  tooltip: _splitTerminalMode ? 'Single terminal' : 'Split terminals',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => setState(() {
                    _terminalViewRevision++;
                    _splitTerminalMode = !_splitTerminalMode;
                    if (_splitTerminalMode) {
                      _secondaryTerminalId = otherTerms.firstOrNull?.terminalId;
                    }
                  }),
                  icon: Icon(
                    Icons.vertical_split_outlined,
                    size: 17,
                    color: _splitTerminalMode ? scheme.primary : null,
                  ),
                ),
              if (active != null)
                IconButton(
                  tooltip: 'Send Ctrl+C',
                  visualDensity: VisualDensity.compact,
                  onPressed: canSend(active.terminalId)
                      ? () => send(active.terminalId, '\x03')
                      : null,
                  icon: const Icon(Icons.stop_circle_outlined, size: 18),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: active == null
                ? Material(
                    color: scheme.surfaceContainerLowest,
                    borderRadius: ExpressiveShape.radius(ExpressiveShape.large),
                    child: Center(
                      child: Text(
                        'Tap New to open an interactive ANSI PTY terminal',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                      ),
                    ),
                  )
                : Row(
                    children: [
                      Expanded(
                        child: AnsiTerminalView(
                          key: ValueKey((ctrl, generation, active.terminalId)),
                          output: active.output,
                          fontSize: ctrl.settings.codeFontSize - 0.5,
                          onSendInput: (seq) => send(active.terminalId, seq),
                        ),
                      ),
                      if (secondary != null) ...[
                        const SizedBox(width: 8),
                        Expanded(
                          child: AnsiTerminalView(
                            key: ValueKey((ctrl, generation, secondary.terminalId)),
                            output: secondary.output,
                            fontSize: ctrl.settings.codeFontSize - 0.5,
                            onSendInput: (seq) => send(secondary.terminalId, seq),
                          ),
                        ),
                      ],
                    ],
                  ),
          ),
          if (active != null) ...[
            const SizedBox(height: 8),
            _TerminalCommandField(
              key: ValueKey((ctrl, generation, active.terminalId)),
              controller: ctrl,
              terminalId: active.terminalId,
              canSend: () => canSend(active.terminalId),
            ),
          ],
        ],
      ),
    );
  }
}

class _TerminalCommandField extends StatefulWidget {
  const _TerminalCommandField({
    super.key,
    required this.controller,
    required this.terminalId,
    required this.canSend,
  });

  final AgyController controller;
  final String terminalId;
  final bool Function() canSend;

  @override
  State<_TerminalCommandField> createState() => _TerminalCommandFieldState();
}

class _TerminalCommandFieldState extends State<_TerminalCommandField> {
  late final _input = TextEditingController(
    text: widget.controller.terminalDraft(widget.terminalId),
  );

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _send() {
    final text = _input.text;
    if (text.isEmpty || !widget.canSend()) return;
    widget.controller.setTerminalDraft(widget.terminalId, '');
    _input.clear();
    widget.controller.sendTerminalInput(widget.terminalId, '$text\r\n');
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final enabled = widget.canSend();
    return Material(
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
                controller: _input,
                enabled: enabled,
                onChanged: (text) {
                  if (widget.canSend()) {
                    widget.controller.setTerminalDraft(widget.terminalId, text);
                  }
                },
                onSubmitted: (_) => _send(),
                style: TextStyle(
                  fontFamily: 'Consolas',
                  fontSize: widget.controller.settings.codeFontSize - 0.5,
                ),
                decoration: const InputDecoration(
                  hintText: 'Run command or click terminal above for direct TTY…',
                  border: InputBorder.none,
                  isDense: true,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Run command',
              visualDensity: VisualDensity.compact,
              onPressed: enabled ? _send : null,
              icon: const Icon(Icons.arrow_upward_rounded, size: 18),
            ),
          ],
        ),
      ),
    );
  }
}
