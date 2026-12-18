import 'dart:io';

import 'package:flutter/services.dart';
import 'package:kequi/kequi.dart';
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

import '../core/agy_controller.dart';
import '../core/diag_reporter.dart';
import '../core/models.dart';
import 'pages/chat_page.dart';
import 'pages/extensions_page.dart';
import 'pages/inspector_panel.dart';
import 'pages/settings_page.dart';
import 'widgets/account_switcher_popover.dart';
import 'widgets/command_palette_dialog.dart';
import 'widgets/conversation_delete_dialog.dart';
import 'widgets/create_project_dialog.dart';
import 'widgets/dialog_lifecycle.dart';
import 'widgets/split_chat_pane.dart';

enum _ShellSection { chat, tools }

/// Antigravity 2.0 desktop layout reimagined in borderless Material 3 Expressive (`kequi`):
/// - Calm `surfaceContainerLowest` canvas
/// - Single collapsible left sidebar with New Conversation pill, section pills,
///   Projects & Conversations list, and bottom Account/Server pill
/// - Floating rounded main surface sheet (`borderRadius: 28px`, zero 1px borders)
/// - Optional floating rounded right Inspector sheet (Files / Diffs / Git / Terminal)
class AgyAppShell extends StatefulWidget {
  const AgyAppShell({
    super.key,
    required this.controller,
    this.onRootShellBuild,
  });

  final AgyController controller;

  @visibleForTesting
  final VoidCallback? onRootShellBuild;

  @override
  State<AgyAppShell> createState() => _AgyAppShellState();
}

class _AgyAppShellState extends State<AgyAppShell> {
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _sidebarSearchFocus = FocusNode();
  FocusNode? _focusBeforeSidebarSearch;
  _ShellSection _section = _ShellSection.chat;
  int _extensionsTab = 1; // 1 = Plugins, 3 = Automations
  bool _settingsOpen = false;
  bool _sidebarCollapsed = false;
  bool _searchOpen = false;
  bool _projectsSectionExpanded = true;
  bool _conversationsSectionExpanded = true;
  bool _sortProjectsAlpha = false;
  bool _hideEmptyProjects = false;
  bool _inspectorOpen = false;
  String? _inspectorPreferredSplitId;
  bool _auxPanelsShareSlot = false;
  InspectorTab _inspectorTab = InspectorTab.files;
  final ValueNotifier<double?> _inspectorWidthNotifier = ValueNotifier(null);
  final ValueNotifier<({bool hover, bool dragging})> _inspectorHandleNotifier =
      ValueNotifier((hover: false, dragging: false));
  bool _inspectorExpanded = false;
  double? _lastLayoutWidth;
  String? _focusDiffUri;
  String _searchQuery = '';
  String _sidebarFilter = 'all'; // all | pinned | active
  final Set<String> _expandedProjects = {};
  bool _initializedProjectExpansion = false;

  Future<void> _createNewProject(AgyController ctrl) async {
    final outcome = await showCreateProjectDialog(
      context: context,
      controller: ctrl,
      initialRemote: ctrl.isCloudMode,
    );
    if (!mounted || outcome == null) return;
    if (outcome.project != null) {
      setState(() {
        _section = _ShellSection.chat;
        _projectsSectionExpanded = true;
        _expandedProjects.add(outcome.project!.id);
      });
    } else if (outcome.skipped) {
      setState(() => _section = _ShellSection.chat);
      ctrl.startNewDraft(preserveDraft: true);
    }
  }

  KeyEventResult _handleShellKeyEvent(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.escape) {
      return KeyEventResult.ignored;
    }
    if (_searchOpen) {
      _toggleSidebarSearch();
    } else if (_section != _ShellSection.chat) {
      setState(() => _section = _ShellSection.chat);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  void _toggleSidebarSearch() {
    if (_searchOpen) {
      setState(() {
        _searchOpen = false;
        _searchQuery = '';
        _searchCtrl.clear();
      });
      final previous = _focusBeforeSidebarSearch;
      _focusBeforeSidebarSearch = null;
      if (previous != null &&
          previous.context != null &&
          previous.canRequestFocus) {
        previous.requestFocus();
      }
    } else {
      _focusBeforeSidebarSearch = FocusManager.instance.primaryFocus;
      setState(() => _searchOpen = true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _searchOpen) _sidebarSearchFocus.requestFocus();
      });
    }
  }

  Future<void> _openSettings({bool openAccount = false}) async {
    if (!mounted || _settingsOpen) return;
    setState(() => _settingsOpen = true);
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: Colors.black.withValues(alpha: 0.52),
      transitionDuration: ExpressiveMotion.durationFast,
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: ExpressiveMotion.emphasizedDecelerate,
          reverseCurve: ExpressiveMotion.emphasizedAccelerate,
        );
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.96, end: 1.0).animate(curved),
            child: child,
          ),
        );
      },
      pageBuilder: (context, animation, secondaryAnimation) {
        final scheme = Theme.of(context).colorScheme;
        void close() => Navigator.of(context).pop();
        return CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.comma, control: true):
                close,
          },
          child: Dialog(
            insetPadding: const EdgeInsets.all(24),
            constraints: const BoxConstraints(maxWidth: 1020, maxHeight: 740),
            backgroundColor: scheme.surfaceContainerLowest,
            elevation: 20,
            shadowColor: Colors.black.withValues(alpha: 0.55),
            shape: RoundedRectangleBorder(
              borderRadius: ExpressiveShape.radius(ExpressiveShape.extraLarge),
            ),
            clipBehavior: Clip.antiAlias,
            child: ListenableBuilder(
              listenable: Listenable.merge([
                widget.controller.settingsChanges,
                widget.controller.serverChanges,
                widget.controller.sidebarChanges,
                widget.controller.extensionsChanges,
              ]),
              builder: (context, _) => SettingsPage(
                controller: widget.controller,
                sidebarCollapsed: _sidebarCollapsed,
                initialOpenAccount: openAccount,
                onToggleSidebar: () =>
                    setState(() => _sidebarCollapsed = !_sidebarCollapsed),
                onBackToChat: close,
              ),
            ),
          ),
        );
      },
    );
    if (mounted) setState(() => _settingsOpen = false);
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _sidebarSearchFocus.dispose();
    _inspectorWidthNotifier.dispose();
    _inspectorHandleNotifier.dispose();
    super.dispose();
  }

  void _openCommandPalette(BuildContext context, AgyController ctrl) {
    showAgyCommandPalette(
      context: context,
      controller: ctrl,
      onNewConversation: () {
        setState(() {
          _section = _ShellSection.chat;
        });
        ctrl.startNewDraft(preserveDraft: true);
      },
      onOpenSettings: _openSettings,
      onOpenPlugins: () => setState(() {
        _section = _ShellSection.tools;
        _extensionsTab = 1;
      }),
      onOpenOverview: () {
        setState(() {
          _section = _ShellSection.chat;
          _inspectorOpen = true;
          _inspectorPreferredSplitId = ctrl.splitCascadeId;
          _inspectorTab = InspectorTab.overview;
        });
        ctrl.refreshActiveDiffs();
      },
      onToggleSidebar: () =>
          setState(() => _sidebarCollapsed = !_sidebarCollapsed),
      onSelectConversation: (id) {
        setState(() {
          _section = _ShellSection.chat;
        });
        ctrl.selectConversation(id);
      },
      onOpenFile: (uri) {
        ctrl.openFile(uri);
        setState(() {
          _section = _ShellSection.chat;
          _inspectorOpen = true;
          _inspectorPreferredSplitId = ctrl.splitCascadeId;
          _inspectorTab = InspectorTab.files;
        });
      },
      onSelectProject: (proj) {
        setState(() {
          _section = _ShellSection.chat;
          _expandedProjects.add(proj.id);
        });
        ctrl.startNewDraft(preserveDraft: true, project: proj);
      },
    );
  }

  void _openInspectorTab(InspectorTab tab) {
    final ctrl = widget.controller;
    final wasSelected =
        _section == _ShellSection.chat &&
        _inspectorOpen &&
        _inspectorTab == tab &&
        (!_auxPanelsShareSlot ||
            _inspectorPreferredSplitId == ctrl.splitCascadeId);
    setState(() {
      _section = _ShellSection.chat;
      _inspectorOpen = !wasSelected;
      _inspectorTab = tab;
      _inspectorPreferredSplitId = ctrl.splitCascadeId;
    });
    if (tab == InspectorTab.diffs && _inspectorOpen) {
      ctrl.refreshActiveDiffs();
    }
  }

  void _openReviewForFile(String uri) {
    setState(() {
      _section = _ShellSection.chat;
      _inspectorOpen = true;
      _inspectorPreferredSplitId = widget.controller.splitCascadeId;
      _inspectorTab = InspectorTab.diffs;
      _focusDiffUri = uri;
    });
    widget.controller.refreshActiveDiffs();
  }

  void _openSplitConversation(
    AgyController ctrl,
    String id, {
    bool isSideQuestion = false,
  }) {
    setState(() {
      _section = _ShellSection.chat;
      _inspectorPreferredSplitId = null;
    });
    ctrl.openSplitConversation(id, isSideQuestion: isSideQuestion);
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    return ListenableBuilder(
      listenable: ctrl.shellChanges,
      builder: (context, _) {
        widget.onRootShellBuild?.call();
        return _buildShell(context, ctrl);
      },
    );
  }

  Widget _buildShell(BuildContext context, AgyController ctrl) {
    final scheme = Theme.of(context).colorScheme;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyB, control: true): () =>
            setState(() => _sidebarCollapsed = !_sidebarCollapsed),
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): () =>
            _openCommandPalette(context, ctrl),
        const SingleActivator(LogicalKeyboardKey.keyN, control: true): () {
          setState(() {
            _section = _ShellSection.chat;
          });
          ctrl.startNewDraft(preserveDraft: true);
        },
        const SingleActivator(
          LogicalKeyboardKey.keyN,
          control: true,
          shift: true,
        ): () =>
            ctrl.openNewWindow(workspaceUri: ctrl.settings.activeWorkspaceUri),
        const SingleActivator(LogicalKeyboardKey.comma, control: true):
            _openSettings,
        const SingleActivator(LogicalKeyboardKey.keyJ, control: true): () =>
            _openInspectorTab(InspectorTab.terminal),
        const SingleActivator(
          LogicalKeyboardKey.keyO,
          control: true,
          shift: true,
        ): () =>
            _openInspectorTab(InspectorTab.overview),
        const SingleActivator(
          LogicalKeyboardKey.backslash,
          control: true,
        ): () =>
            _openInspectorTab(_inspectorTab),
      },
      child: Focus(
        autofocus: true,
        onKeyEvent: _handleShellKeyEvent,
        child: TickerMode(
          enabled: !ctrl.isInTray,
          child: Scaffold(
            backgroundColor: scheme.surfaceContainerLowest,
            body: Column(
              children: [
                if (Platform.isWindows) _buildDesktopTitleBar(context, ctrl),
                _ShellBanner(ctrl),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: LayoutBuilder(
                      builder: (context, constraints) =>
                          ValueListenableBuilder<double?>(
                            valueListenable: _inspectorWidthNotifier,
                            builder: (context, draggedWidth, _) =>
                                _buildWorkspace(
                                  context,
                                  ctrl,
                                  constraints.maxWidth,
                                  draggedWidth,
                                ),
                          ),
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

  Widget _buildWorkspace(
    BuildContext context,
    AgyController ctrl,
    double width,
    double? draggedWidth,
  ) {
    const sidebarWidth = 278.0;
    const chatMin = 270.0;
    const panelMin = 340.0;
    const splitGap = 10.0;
    const handleWidth = 12.0;
    final isChat = _section == _ShellSection.chat;
    final splitId = isChat ? ctrl.splitCascadeId : null;
    final hasInspector = isChat && _inspectorOpen;
    final minWorkspaceWidth = splitId != null || hasInspector
        ? chatMin + panelMin + handleWidth
        : chatMin;
    final hideSidebar =
        _sidebarCollapsed || width - sidebarWidth < minWorkspaceWidth;
    final available = width - (hideSidebar ? 0 : sidebarWidth);
    final showBoth =
        available >= chatMin + 2 * panelMin + splitGap + handleWidth;
    _auxPanelsShareSlot = splitId != null && hasInspector && !showBoth;
    final favorInspector = _inspectorPreferredSplitId == splitId;
    final showSplit =
        splitId != null && (!_auxPanelsShareSlot || !favorInspector);
    final showInspector =
        hasInspector && (!_auxPanelsShareSlot || favorInspector);

    final preferredSplitWidth = (width * 0.34).clamp(panelMin, 560.0);
    final inspectorMax =
        (available -
                chatMin -
                handleWidth -
                (showSplit ? panelMin + splitGap : 0))
            .clamp(0.0, available);
    final inspectorMin = panelMin.clamp(0.0, inspectorMax);
    final preferredInspectorWidth = _inspectorExpanded
        ? available * 0.72
        : draggedWidth ??
              (_inspectorTab == InspectorTab.diffs
                  ? (available -
                            (showSplit ? preferredSplitWidth + splitGap : 0)) *
                        0.54
                  : width >= 1300
                  ? 460.0
                  : 390.0);
    final inspectorWidth = showInspector
        ? preferredInspectorWidth.clamp(inspectorMin, inspectorMax)
        : 0.0;
    final splitMax =
        (available -
                chatMin -
                splitGap -
                (showInspector ? inspectorWidth + handleWidth : 0))
            .clamp(0.0, 560.0);
    final splitWidth = showSplit
        ? preferredSplitWidth.clamp(0.0, splitMax)
        : 0.0;

    Widget panelSwitcher({required bool inspectorSelected}) => _auxPanelsShareSlot
        ? _WorkspacePanelSwitcher(
            inspectorSelected: inspectorSelected,
            onSelect: (inspector) => setState(
              () => _inspectorPreferredSplitId = inspector ? splitId : null,
            ),
          )
        : const SizedBox.shrink();

    final windowResizing =
        _lastLayoutWidth != null && (_lastLayoutWidth! - width).abs() > 0.5;
    _lastLayoutWidth = width;
    final panelAnimDuration = windowResizing
        ? Duration.zero
        : ExpressiveMotion.durationDefault;
    final inspectorAnimDuration =
        (windowResizing || _inspectorHandleNotifier.value.dragging)
        ? Duration.zero
        : ExpressiveMotion.durationDefault;

    return Row(
      children: [
        AnimatedSize(
          duration: panelAnimDuration,
          curve: ExpressiveMotion.emphasizedDecelerate,
          alignment: Alignment.centerRight,
          clipBehavior: Clip.hardEdge,
          child: hideSidebar
              ? const SizedBox.shrink()
              : SizedBox(
                  width: sidebarWidth,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: _Sidebar(this, ctrl),
                  ),
                ),
        ),
        Expanded(
          key: const ValueKey('main-workspace'),
          child: _MainWorkspace(this, ctrl, showInspector: showInspector),
        ),
        AnimatedSize(
          duration: panelAnimDuration,
          curve: ExpressiveMotion.emphasizedDecelerate,
          alignment: Alignment.centerLeft,
          clipBehavior: Clip.hardEdge,
          child: showSplit
              ? Padding(
                  padding: const EdgeInsets.only(left: splitGap),
                  child: SizedBox(
                    width: splitWidth,
                    child: Column(
                      children: [
                        panelSwitcher(inspectorSelected: false),
                        Expanded(
                          child: RepaintBoundary(
                            child: ListenableBuilder(
                              listenable: ctrl.conversationChanges,
                              builder: (context, _) => SplitChatPane(
                                controller: ctrl,
                                onOpenFile: (uri) {
                                  ctrl.openFile(uri);
                                  if (!showInspector ||
                                      _inspectorTab != InspectorTab.files) {
                                    _openInspectorTab(InspectorTab.files);
                                  }
                                },
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : const SizedBox.shrink(),
        ),
        AnimatedSize(
          duration: inspectorAnimDuration,
          curve: ExpressiveMotion.emphasizedDecelerate,
          alignment: Alignment.centerLeft,
          clipBehavior: Clip.hardEdge,
          child: showInspector
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildInspectorResizeHandle(
                      context,
                      inspectorWidth,
                      inspectorMin,
                      inspectorMax,
                      handleWidth,
                    ),
                    _InspectorWorkspace(
                      this,
                      ctrl,
                      width: inspectorWidth,
                      switcher: panelSwitcher(inspectorSelected: true),
                    ),
                  ],
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }

  Widget _buildInspectorResizeHandle(
    BuildContext context,
    double effectiveW,
    double minW,
    double maxW,
    double width,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return MouseRegion(
      cursor: SystemMouseCursors.resizeColumn,
      onEnter: (_) {
        final cur = _inspectorHandleNotifier.value;
        if (!cur.hover) {
          _inspectorHandleNotifier.value = (
            hover: true,
            dragging: cur.dragging,
          );
        }
      },
      onExit: (_) {
        final cur = _inspectorHandleNotifier.value;
        if (cur.hover) {
          _inspectorHandleNotifier.value = (
            hover: false,
            dragging: cur.dragging,
          );
        }
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onDoubleTap: () {
          _inspectorWidthNotifier.value = null;
          if (_inspectorExpanded) {
            setState(() => _inspectorExpanded = false);
          }
        },
        onHorizontalDragStart: (_) {
          final cur = _inspectorHandleNotifier.value;
          _inspectorHandleNotifier.value = (hover: cur.hover, dragging: true);
          _inspectorWidthNotifier.value = effectiveW;
          if (_inspectorExpanded) {
            setState(() => _inspectorExpanded = false);
          }
        },
        onHorizontalDragUpdate: (details) {
          final base = _inspectorWidthNotifier.value ?? effectiveW;
          _inspectorWidthNotifier.value = (base - details.delta.dx).clamp(
            minW,
            maxW,
          );
        },
        onHorizontalDragEnd: (_) {
          final cur = _inspectorHandleNotifier.value;
          _inspectorHandleNotifier.value = (hover: cur.hover, dragging: false);
        },
        onHorizontalDragCancel: () {
          final cur = _inspectorHandleNotifier.value;
          _inspectorHandleNotifier.value = (hover: cur.hover, dragging: false);
        },
        child: SizedBox(
          width: width,
          child: Center(
            child: ValueListenableBuilder<({bool hover, bool dragging})>(
              valueListenable: _inspectorHandleNotifier,
              builder: (context, hs, _) => AnimatedContainer(
                duration: ExpressiveMotion.durationFast,
                width: hs.dragging ? 4 : (hs.hover ? 3 : 2),
                height: hs.dragging || hs.hover ? 56 : 34,
                decoration: BoxDecoration(
                  color: hs.dragging
                      ? scheme.primary
                      : (hs.hover
                            ? scheme.primary.withValues(alpha: 0.65)
                            : scheme.outlineVariant.withValues(alpha: 0.32)),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDesktopTitleBar(BuildContext context, AgyController ctrl) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    void startDrag() {
      try {
        WindowManager.instance.getCurrent()?.startDragging();
      } catch (e) {
        reportCaughtError('WINDOW_DRAG', e, null, 'DEBUG');
      }
    }

    void toggleMaximize() {
      try {
        final w = WindowManager.instance.getCurrent();
        if (w == null) return;
        if (w.isMaximized) {
          w.unmaximize();
        } else {
          w.maximize();
        }
      } catch (e) {
        reportCaughtError('WINDOW_MAXIMIZE', e, null, 'DEBUG');
      }
    }

    void minimize() {
      try {
        WindowManager.instance.getCurrent()?.minimize();
      } catch (e) {
        reportCaughtError('WINDOW_MINIMIZE', e, null, 'DEBUG');
      }
    }

    void closeWindow() {
      if (Platform.isWindows) {
        ctrl.hideToTray();
        return;
      }
      try {
        WindowManager.instance.getCurrent()?.close();
      } catch (e) {
        reportCaughtError('WINDOW_CLOSE', e, null, 'DEBUG');
      }
    }

    return SizedBox(
      height: 32,
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onPanStart: (_) => startDrag(),
              onDoubleTap: toggleMaximize,
              child: Padding(
                padding: const EdgeInsets.only(left: 14),
                child: Row(
                  children: [
                    Text(
                      'Repultion',
                      style: textTheme.labelMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.2,
                      ),
                    ),
                    const SizedBox(width: 12),
                    InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: () => _openCommandPalette(context, ctrl),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainerLow,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.search_rounded,
                              size: 13,
                              color: scheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              'Search  Ctrl+K',
                              style: textTheme.labelSmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          _windowCaptionBtn(
            context,
            icon: Icons.minimize_rounded,
            tooltip: 'Minimize',
            onTap: minimize,
          ),
          _windowCaptionBtn(
            context,
            icon: Icons.crop_square_rounded,
            tooltip: 'Maximize / Restore',
            onTap: toggleMaximize,
          ),
          _windowCaptionBtn(
            context,
            icon: Icons.close_rounded,
            tooltip: 'Close',
            isClose: true,
            onTap: closeWindow,
          ),
        ],
      ),
    );
  }

  Widget _windowCaptionBtn(
    BuildContext context, {
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
    bool isClose = false,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        hoverColor: isClose
            ? const Color(0xFFE81123).withValues(alpha: 0.85)
            : scheme.surfaceContainerHigh,
        child: SizedBox(
          width: 44,
          height: 32,
          child: Icon(
            icon,
            size: 15,
            color: scheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }

  void _updateShell(VoidCallback update) => setState(update);

  Future<void> _promptRename(
    BuildContext context,
    AgyController ctrl,
    ConversationSummary item,
  ) async {
    final textCtrl = TextEditingController(text: item.title);
    final result = await showManagedDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename conversation'),
        content: Material(
          color: Theme.of(ctx).colorScheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(14),
          child: TextField(
            controller: textCtrl,
            autofocus: true,
            decoration: const InputDecoration(
              hintText: 'Title',
              contentPadding: EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 12,
              ),
            ),
            onSubmitted: (v) => Navigator.of(ctx).pop(v.trim()),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(textCtrl.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    textCtrl.dispose();
    if (result != null && result.isNotEmpty) {
      await ctrl.updateConversationAnnotations(item.cascadeId, title: result);
    }
  }

  Future<void> _copyConversationMarkdown(
    BuildContext context,
    AgyController ctrl,
    String cascadeId,
  ) async {
    final md = await ctrl.exportConversationMarkdown(cascadeId);
    if (md != null && md.isNotEmpty) {
      await Clipboard.setData(ClipboardData(text: md));
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Conversation copied as Markdown'),
            duration: Duration(seconds: 2),
          ),
        );
      }
    }
  }

  Future<void> _revealInFileManager(String fsPath) async {
    if (fsPath.isEmpty) return;
    try {
      if (Platform.isWindows) {
        await Process.start('explorer.exe', [fsPath]);
      } else if (Platform.isMacOS) {
        await Process.start('open', [fsPath]);
      } else {
        await Process.start('xdg-open', [fsPath]);
      }
    } catch (e) {
      reportCaughtError('REVEAL_FILE', e);
    }
  }
}



class _ShellBanner extends StatelessWidget {
  const _ShellBanner(this.ctrl);

  final AgyController ctrl;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AnimatedSize(
      duration: ExpressiveMotion.durationFast,
      curve: ExpressiveMotion.emphasizedDecelerate,
      child: ctrl.applyingBackendUpdate && ctrl.backendInstallStage.isNotEmpty
          ? Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
              child: ExpressiveNotice(
                color: scheme.primary,
                icon: Icons.downloading_rounded,
                text: ctrl.backendInstallStage,
                action: SizedBox(
                  width: 120,
                  child: LinearProgressIndicator(
                    value: ctrl.backendInstallProgress,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
            )
          : ctrl.lastError != null
          ? Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
              child: ExpressiveNotice(
                color: scheme.error,
                icon: Icons.error_outline_rounded,
                text: ctrl.lastError!,
                action: TextButton(
                  onPressed: ctrl.clearError,
                  child: const Text('Dismiss'),
                ),
              ),
            )
          : ctrl.inAppNotice != null
          ? Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
              child: ExpressiveNotice(
                color: scheme.primary,
                icon: Icons.notifications_active_outlined,
                text: ctrl.inAppNotice!,
                action: TextButton(
                  onPressed: ctrl.clearInAppNotice,
                  child: const Text('Dismiss'),
                ),
              ),
            )
          : ctrl.showBackendUpdateBanner
          ? Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
              child: ExpressiveNotice(
                color: scheme.secondary,
                icon: Icons.system_update_alt_rounded,
                text: ctrl.backendUpdateStatus.latestVersion.isNotEmpty
                    ? (ctrl.backendUpdateStatus.currentVersion.isNotEmpty
                          ? 'Backend update available: ${ctrl.backendUpdateStatus.currentVersion} → ${ctrl.backendUpdateStatus.latestVersion}'
                          : 'Backend update available: ${ctrl.backendUpdateStatus.latestVersion}')
                    : 'A new Antigravity update is available.',
                action: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FilledButton.tonal(
                      onPressed: ctrl.applyingBackendUpdate
                          ? null
                          : ctrl.applyBackendUpdate,
                      child: Text(
                        ctrl.applyingBackendUpdate
                            ? (ctrl.backendInstallProgress != null
                                  ? '${(ctrl.backendInstallProgress! * 100).round()}%'
                                  : 'Updating…')
                            : 'Update LS',
                      ),
                    ),
                    const SizedBox(width: 4),
                    TextButton(
                      onPressed: ctrl.dismissBackendUpdateBanner,
                      child: const Text('Later'),
                    ),
                  ],
                ),
              ),
            )
          : const SizedBox.shrink(),
    );
  }
}

class _MainWorkspace extends StatelessWidget {
  const _MainWorkspace(this.shell, this.ctrl, {required this.showInspector});

  final _AgyAppShellState shell;
  final AgyController ctrl;
  final bool showInspector;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return RepaintBoundary(
      child: Material(
        color: scheme.surface,
        borderRadius: ExpressiveShape.radius(ExpressiveShape.extraLarge),
        clipBehavior: Clip.hardEdge,
        child: AnimatedSwitcher(
          duration: ExpressiveMotion.durationFast,
          switchInCurve: ExpressiveMotion.emphasizedDecelerate,
          switchOutCurve: ExpressiveMotion.emphasizedAccelerate,
          transitionBuilder: (child, anim) {
            final slide = Tween<Offset>(
              begin: const Offset(0, 0.015),
              end: Offset.zero,
            ).animate(anim);
            return FadeTransition(
              opacity: anim,
              child: SlideTransition(position: slide, child: child),
            );
          },
          child: switch (shell._section) {
            _ShellSection.chat => KeyedSubtree(
              key: const ValueKey('section-chat'),
              child: ListenableBuilder(
                listenable: Listenable.merge([
                  ctrl.conversationChanges,
                  ctrl.workspaceChanges,
                  ctrl.extensionsChanges,
                ]),
                builder: (context, _) => ChatPage(
                  controller: ctrl,
                  sidebarCollapsed: shell._sidebarCollapsed,
                  onToggleSidebar: () => shell._updateShell(
                    () => shell._sidebarCollapsed = !shell._sidebarCollapsed,
                  ),
                  inspectorOpen: showInspector,
                  inspectorTab: shell._inspectorTab,
                  onOpenInspectorTab: shell._openInspectorTab,
                  onOpenReviewFile: shell._openReviewForFile,
                  onOpenPlugins: () => shell._updateShell(() {
                    shell._section = _ShellSection.tools;
                    shell._extensionsTab = 1;
                  }),
                ),
              ),
            ),
            _ShellSection.tools => KeyedSubtree(
              key: const ValueKey('section-tools'),
              child: ListenableBuilder(
                listenable: ctrl.extensionsChanges,
                builder: (context, _) => ExtensionsPage(
                  controller: ctrl,
                  sidebarCollapsed: shell._sidebarCollapsed,
                  initialTab: shell._extensionsTab,
                  onToggleSidebar: () => shell._updateShell(
                    () => shell._sidebarCollapsed = !shell._sidebarCollapsed,
                  ),
                  onBackToChat: () => shell._updateShell(
                    () => shell._section = _ShellSection.chat,
                  ),
                ),
              ),
            ),
          },
        ),
      ),
    );
  }
}

class _WorkspacePanelSwitcher extends StatelessWidget {
  const _WorkspacePanelSwitcher({
    required this.inspectorSelected,
    required this.onSelect,
  });

  final bool inspectorSelected;
  final ValueChanged<bool> onSelect;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    Widget tab(String label, {required bool inspector}) {
      final selected = inspector == inspectorSelected;
      return Expanded(
        child: Semantics(
          selected: selected,
          child: TextButton(
            style: TextButton.styleFrom(
              backgroundColor: selected ? scheme.secondaryContainer : null,
              foregroundColor: selected
                  ? scheme.onSecondaryContainer
                  : scheme.onSurfaceVariant,
            ),
            onPressed: () {
              if (!selected) onSelect(inspector);
            },
            child: Text(label),
          ),
        ),
      );
    }

    return Row(
      children: [
        tab('Split view', inspector: false),
        tab('Inspector', inspector: true),
      ],
    );
  }
}

class _InspectorWorkspace extends StatelessWidget {
  const _InspectorWorkspace(
    this.shell,
    this.ctrl, {
    required this.width,
    required this.switcher,
  });

  final _AgyAppShellState shell;
  final AgyController ctrl;
  final double width;
  final Widget switcher;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    child: RepaintBoundary(
      child: Column(
        children: [
          switcher,
          Expanded(
            child: ListenableBuilder(
              listenable: Listenable.merge([
                ctrl.conversationChanges,
                ctrl.workspaceChanges,
                ctrl.terminalChanges,
              ]),
              builder: (context, _) => InspectorPanel(
                controller: ctrl,
                activeTab: shell._inspectorTab,
                isTerminalVisible: () =>
                    shell._section == _ShellSection.chat &&
                    shell._inspectorOpen &&
                    shell._inspectorTab == InspectorTab.terminal &&
                    !shell._settingsOpen &&
                    (!shell._auxPanelsShareSlot ||
                        shell._inspectorPreferredSplitId ==
                            ctrl.splitCascadeId),
                focusDiffUri: shell._focusDiffUri,
                isExpandedWidth: shell._inspectorExpanded,
                onToggleExpandWidth: () => shell._updateShell(
                  () => shell._inspectorExpanded = !shell._inspectorExpanded,
                ),
                onTabChanged: (tab) =>
                    shell._updateShell(() => shell._inspectorTab = tab),
                onOpenPlugins: () => shell._updateShell(() {
                  shell._section = _ShellSection.tools;
                  shell._extensionsTab = 1;
                }),
                onOpenSideQuestion: (cascadeId) => shell._openSplitConversation(
                  ctrl,
                  cascadeId,
                  isSideQuestion: true,
                ),
                onNewSideQuestion: () {
                  shell._updateShell(() {
                    shell._section = _ShellSection.chat;
                    shell._inspectorPreferredSplitId = null;
                  });
                  ctrl.askSideQuestion('');
                },
                onClose: () =>
                    shell._updateShell(() => shell._inspectorOpen = false),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _Sidebar extends StatelessWidget {
  const _Sidebar(this.shell, this.ctrl);

  final _AgyAppShellState shell;
  final AgyController ctrl;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      ctrl.sidebarChanges,
      ctrl.serverChanges,
      ctrl.settingsChanges,
    ]),
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SidebarToolbar(shell, ctrl),
        // Antigravity 2.0 top nav items: + New Conversation, Automations, Plugins
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(
            children: [
              _navRow(
                context,
                icon: Icons.add_rounded,
                label: 'New Conversation',
                selected:
                    shell._section == _ShellSection.chat &&
                    ctrl.activeCascadeId == null &&
                    ctrl.draftProject == null,
                onTap: () {
                  shell._updateShell(() => shell._section = _ShellSection.chat);
                  ctrl.startNewDraft(preserveDraft: true);
                },
              ),
              const SizedBox(height: 2),
              _navRow(
                context,
                icon: Icons.schedule_rounded,
                label: 'Automations',
                selected:
                    shell._section == _ShellSection.tools &&
                    shell._extensionsTab == 3,
                onTap: () => shell._updateShell(() {
                  shell._extensionsTab = 3;
                  shell._section = _ShellSection.tools;
                }),
              ),
              const SizedBox(height: 2),
              _navRow(
                context,
                icon: Icons.extension_outlined,
                label: 'Plugins',
                selected:
                    shell._section == _ShellSection.tools &&
                    shell._extensionsTab != 3,
                onTap: () => shell._updateShell(() {
                  shell._extensionsTab = 1;
                  shell._section = _ShellSection.tools;
                }),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Expanded(child: _SidebarLists(shell, ctrl)),
        // Bottom Settings row + Account switcher pill (Antigravity 2.0 layout)
        const SizedBox(height: 6),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(
            children: [
              _navRow(
                context,
                icon: Icons.settings_outlined,
                label: 'Settings',
                selected: shell._settingsOpen,
                onTap: shell._openSettings,
              ),
              const SizedBox(height: 6),
              AccountSwitcherPill(
                controller: ctrl,
                onOpenSettings: () => shell._openSettings(openAccount: true),
                onOpenCluster: () => shell._openInspectorTab(InspectorTab.swarm),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _SidebarToolbar extends StatelessWidget {
  const _SidebarToolbar(this.shell, this.ctrl);

  final _AgyAppShellState shell;
  final AgyController ctrl;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Top utility strip (Antigravity 2.0: collapse sidebar, search, refresh)
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 2, 4, 6),
          child: Row(
            children: [
              IconButton(
                tooltip: 'Collapse sidebar (Ctrl+B)',
                visualDensity: VisualDensity.compact,
                onPressed: () =>
                    shell._updateShell(() => shell._sidebarCollapsed = true),
                icon: Icon(
                  Icons.view_sidebar_outlined,
                  size: 18,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const Spacer(),
              IconButton(
                tooltip: 'New Window (Ctrl+Shift+N)',
                visualDensity: VisualDensity.compact,
                onPressed: () => ctrl.openNewWindow(
                  workspaceUri: ctrl.settings.activeWorkspaceUri,
                ),
                icon: Icon(
                  Icons.open_in_new_rounded,
                  size: 16,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              if (ctrl.serverStatus.isRunning)
                IconButton(
                  tooltip: 'Refresh',
                  visualDensity: VisualDensity.compact,
                  onPressed: ctrl.refreshConversations,
                  icon: Icon(
                    Icons.refresh_rounded,
                    size: 17,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              PopupMenuButton<String>(
                tooltip: 'Filter conversations',
                icon: Icon(
                  Icons.filter_list_rounded,
                  size: 17,
                  color: shell._sidebarFilter == 'all'
                      ? scheme.onSurfaceVariant
                      : scheme.primary,
                ),
                onSelected: (v) =>
                    shell._updateShell(() => shell._sidebarFilter = v),
                itemBuilder: (_) => [
                  CheckedPopupMenuItem(
                    value: 'all',
                    checked: shell._sidebarFilter == 'all',
                    child: const Text('All conversations'),
                  ),
                  CheckedPopupMenuItem(
                    value: 'pinned',
                    checked: shell._sidebarFilter == 'pinned',
                    child: const Text('Pinned only'),
                  ),
                  CheckedPopupMenuItem(
                    value: 'active',
                    checked: shell._sidebarFilter == 'active',
                    child: const Text('Active / Waiting'),
                  ),
                ],
              ),
              IconButton(
                tooltip: shell._searchOpen
                    ? 'Close search'
                    : 'Search conversations',
                visualDensity: VisualDensity.compact,
                onPressed: shell._toggleSidebarSearch,
                icon: Icon(
                  shell._searchOpen
                      ? Icons.close_rounded
                      : Icons.search_rounded,
                  size: 18,
                  color: shell._searchOpen
                      ? scheme.primary
                      : scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),

        // Smooth collapsible search field
        AnimatedSize(
          duration: ExpressiveMotion.durationFast,
          curve: ExpressiveMotion.emphasizedDecelerate,
          alignment: Alignment.topCenter,
          child: shell._searchOpen
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                  child: Material(
                    color: scheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(999),
                    child: TextField(
                      controller: shell._searchCtrl,
                      focusNode: shell._sidebarSearchFocus,
                      onChanged: (v) => shell._updateShell(
                        () => shell._searchQuery = v.trim(),
                      ),
                      style: Theme.of(context).textTheme.bodySmall,
                      decoration: InputDecoration(
                        hintText: 'Search conversations…',
                        hintStyle: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: scheme.onSurfaceVariant),
                        prefixIcon: Icon(
                          Icons.search_rounded,
                          size: 16,
                          color: scheme.onSurfaceVariant,
                        ),
                        border: InputBorder.none,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                      ),
                    ),
                  ),
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }
}

class _SidebarLists extends StatelessWidget {
  const _SidebarLists(this.shell, this.ctrl);

  final _AgyAppShellState shell;
  final AgyController ctrl;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final query = shell._searchQuery.toLowerCase();
    final convById = {for (final c in ctrl.conversations) c.cascadeId: c};
    var visibleProjects = List<ProjectItem>.from(ctrl.visibleProjects);
    if (shell._hideEmptyProjects) {
      visibleProjects = visibleProjects
          .where((p) => p.conversationIds.isNotEmpty)
          .toList();
    }
    if (shell._sortProjectsAlpha) {
      visibleProjects.sort(
        (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      );
    }

    final assignedIds = <String>{};
    for (final p in ctrl.visibleProjects) {
      assignedIds.addAll(p.conversationIds);
    }
    final internalProjectConvIds = <String>{};
    for (final p in ctrl.projects) {
      if (p.isInternalProject &&
          p.id != 'outside-of-project' &&
          p.name.toLowerCase() != 'outside of project') {
        internalProjectConvIds.addAll(p.conversationIds);
      }
    }
    bool matchesFilter(ConversationSummary c) {
      if (c.isHiddenFromSidebar ||
          internalProjectConvIds.contains(c.cascadeId)) {
        return false;
      }
      if (query.isNotEmpty && !c.title.toLowerCase().contains(query)) {
        return false;
      }
      if (shell._sidebarFilter == 'pinned') return c.pinned;
      if (shell._sidebarFilter == 'active') {
        return c.isRunning || c.isWaitingForUser;
      }
      return true;
    }

    final pinnedConvs = ctrl.conversations
        .where((c) => c.pinned && !c.archived)
        .where(matchesFilter)
        .toList();
    final unassignedConvs = ctrl.conversations
        .where(
          (c) => !c.pinned && !c.archived && !assignedIds.contains(c.cascadeId),
        )
        .where(matchesFilter)
        .toList();

    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      children: [
        if (pinnedConvs.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 4, 10, 4),
            child: Text(
              'Pinned',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          for (final c in pinnedConvs) _SidebarChatTile(shell, ctrl, c),
          const SizedBox(height: 6),
        ],
        _SidebarProjects(shell, ctrl, visibleProjects, convById, query),
        const SizedBox(height: 8),
        _SidebarConversations(shell, ctrl, unassignedConvs, query),
        if (visibleProjects.isEmpty && unassignedConvs.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 24, 12, 12),
            child: Text(
              ctrl.serverStatus.isRunning
                  ? 'No conversations yet'
                  : 'Waiting for language_server…',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
      ],
    );
  }
}

class _SidebarProjects extends StatelessWidget {
  const _SidebarProjects(
    this.shell,
    this.ctrl,
    this.projects,
    this.convById,
    this.query,
  );

  final _AgyAppShellState shell;
  final AgyController ctrl;
  final List<ProjectItem> projects;
  final Map<String, ConversationSummary> convById;
  final String query;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Collapsible Projects header with Create New Project + filter buttons
        _sectionHeaderRow(
          context,
          title: 'Projects',
          expanded: shell._projectsSectionExpanded || query.isNotEmpty,
          onToggle: () => shell._updateShell(
            () => shell._projectsSectionExpanded =
                !shell._projectsSectionExpanded,
          ),
          actions: [
            Tooltip(
              message: 'Create New Project',
              child: Material(
                color: Colors.transparent,
                shape: const CircleBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: ctrl.serverStatus.isRunning
                      ? () => shell._createNewProject(ctrl)
                      : null,
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(
                      Icons.create_new_folder_outlined,
                      size: 16,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ),
            PopupMenuButton<String>(
              tooltip: 'Project display options',
              padding: EdgeInsets.zero,
              iconSize: 16,
              onSelected: (v) {
                shell._updateShell(() {
                  if (v == 'recent') shell._sortProjectsAlpha = false;
                  if (v == 'alpha') shell._sortProjectsAlpha = true;
                  if (v == 'empty') {
                    shell._hideEmptyProjects = !shell._hideEmptyProjects;
                  }
                });
              },
              itemBuilder: (_) => [
                CheckedPopupMenuItem(
                  value: 'recent',
                  checked: !shell._sortProjectsAlpha,
                  child: const Text('Sort by recent'),
                ),
                CheckedPopupMenuItem(
                  value: 'alpha',
                  checked: shell._sortProjectsAlpha,
                  child: const Text('Sort A–Z'),
                ),
                CheckedPopupMenuItem(
                  value: 'empty',
                  checked: shell._hideEmptyProjects,
                  child: const Text('Hide empty projects'),
                ),
              ],
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: Icon(
                  Icons.tune_rounded,
                  size: 15,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
        AnimatedSize(
          duration: ExpressiveMotion.durationFast,
          curve: ExpressiveMotion.emphasizedDecelerate,
          alignment: Alignment.topCenter,
          child: (shell._projectsSectionExpanded || query.isNotEmpty)
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final proj in projects)
                      ..._buildProjectGroup(
                        context,
                        ctrl,
                        proj,
                        convById,
                        query,
                      ),
                  ],
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }

  List<Widget> _buildProjectGroup(
    BuildContext context,
    AgyController ctrl,
    ProjectItem proj,
    Map<String, ConversationSummary> convById,
    String query,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final matchingConvs = proj.conversationIds
        .map((id) => convById[id])
        .whereType<ConversationSummary>()
        .where((c) => query.isEmpty || c.title.toLowerCase().contains(query))
        .toList();

    if (query.isNotEmpty &&
        matchingConvs.isEmpty &&
        !proj.name.toLowerCase().contains(query)) {
      return const [];
    }

    if (!shell._initializedProjectExpansion && ctrl.projects.isNotEmpty) {
      shell._initializedProjectExpansion = true;
      for (final p in ctrl.projects.take(3)) {
        if (p.conversationIds.isNotEmpty) {
          shell._expandedProjects.add(p.id);
        }
      }
    }

    final expanded =
        query.isNotEmpty || shell._expandedProjects.contains(proj.id);

    return [
      _SidebarProjectRow(
        project: proj,
        expanded: expanded,
        conversationCount: matchingConvs.length,
        onToggleExpand: () {
          shell._updateShell(() {
            if (shell._expandedProjects.contains(proj.id)) {
              shell._expandedProjects.remove(proj.id);
            } else {
              shell._expandedProjects.add(proj.id);
            }
          });
          if (proj.workspaceUris.isNotEmpty) {
            ctrl.openWorkspace(proj.workspaceUris.first);
          }
        },
        onNewConversation: () {
          shell._updateShell(() {
            shell._section = _ShellSection.chat;
            shell._expandedProjects.add(proj.id);
          });
          ctrl.startNewConversationInProject(proj);
        },
        onOpenFiles: proj.workspaceUris.isNotEmpty
            ? () {
                ctrl.openWorkspace(proj.workspaceUris.first);
                shell._updateShell(() {
                  shell._section = _ShellSection.chat;
                  shell._inspectorOpen = true;
                  shell._inspectorPreferredSplitId = ctrl.splitCascadeId;
                  shell._inspectorTab = InspectorTab.files;
                });
              }
            : null,
        onRevealInExplorer: proj.workspaceUris.isNotEmpty
            ? () => shell._revealInFileManager(
                fileUriToPath(proj.workspaceUris.first),
              )
            : null,
        onRefresh: ctrl.refreshConversations,
      ),
      AnimatedSize(
        duration: ExpressiveMotion.durationFast,
        curve: ExpressiveMotion.emphasizedDecelerate,
        alignment: Alignment.topCenter,
        child: expanded
            ? Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (matchingConvs.isEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(34, 2, 10, 6),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'No conversations',
                              style: Theme.of(context).textTheme.labelSmall
                                  ?.copyWith(
                                    color: scheme.onSurfaceVariant.withValues(
                                      alpha: 0.7,
                                    ),
                                  ),
                            ),
                          ),
                          InkWell(
                            borderRadius: BorderRadius.circular(999),
                            onTap: () {
                              shell._updateShell(
                                () => shell._section = _ShellSection.chat,
                              );
                              ctrl.startNewConversationInProject(proj);
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              child: Text(
                                '+ New',
                                style: Theme.of(context).textTheme.labelSmall
                                    ?.copyWith(
                                      color: scheme.primary,
                                      fontWeight: FontWeight.w600,
                                    ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    for (final c in matchingConvs.take(15))
                      Padding(
                        padding: const EdgeInsets.only(left: 14),
                        child: _SidebarChatTile(shell, ctrl, c),
                      ),
                ],
              )
            : const SizedBox.shrink(),
      ),
    ];
  }
}

class _SidebarConversations extends StatelessWidget {
  const _SidebarConversations(
    this.shell,
    this.ctrl,
    this.unassignedConvs,
    this.query,
  );

  final _AgyAppShellState shell;
  final AgyController ctrl;
  final List<ConversationSummary> unassignedConvs;
  final String query;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Collapsible Conversations header with `+` (New Conversation without project)
        _sectionHeaderRow(
          context,
          title: 'Conversations',
          expanded: shell._conversationsSectionExpanded || query.isNotEmpty,
          onToggle: () => shell._updateShell(
            () => shell._conversationsSectionExpanded =
                !shell._conversationsSectionExpanded,
          ),
          actions: [
            Tooltip(
              message: 'New Conversation',
              child: Material(
                color: scheme.surfaceContainerLow,
                shape: const CircleBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () {
                    shell._updateShell(
                      () => shell._section = _ShellSection.chat,
                    );
                    ctrl.startNewDraft(preserveDraft: true);
                  },
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(
                      Icons.add_rounded,
                      size: 15,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        AnimatedSize(
          duration: ExpressiveMotion.durationFast,
          curve: ExpressiveMotion.emphasizedDecelerate,
          alignment: Alignment.topCenter,
          child: (shell._conversationsSectionExpanded || query.isNotEmpty)
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final c in unassignedConvs)
                      _SidebarChatTile(shell, ctrl, c),
                  ],
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }
}

class _SidebarChatTile extends StatelessWidget {
  const _SidebarChatTile(this.shell, this.ctrl, this.item);

  final _AgyAppShellState shell;
  final AgyController ctrl;
  final ConversationSummary item;

  @override
  Widget build(BuildContext context) => _SidebarConversationTile(
    item: item,
    selected:
        shell._section == _ShellSection.chat &&
        item.cascadeId == ctrl.activeCascadeId,
    onTap: () {
      shell._updateShell(() => shell._section = _ShellSection.chat);
      ctrl.selectConversation(item.cascadeId);
    },
    onOpenInSplit: () => shell._openSplitConversation(ctrl, item.cascadeId),
    onTogglePin: () => ctrl.updateConversationAnnotations(
      item.cascadeId,
      pinned: !item.pinned,
    ),
    onRename: () => shell._promptRename(context, ctrl, item),
    onFork: () {
      shell._updateShell(() => shell._section = _ShellSection.chat);
      ctrl.forkConversation(item.cascadeId);
    },
    onCopyMarkdown: () =>
        shell._copyConversationMarkdown(context, ctrl, item.cascadeId),
    onDelete: () =>
        confirmConversationDeletion(context, ctrl, item.cascadeId, item.title),
  );
}

Widget _sectionHeaderRow(
  BuildContext context, {
  required String title,
  required bool expanded,
  required VoidCallback onToggle,
  List<Widget> actions = const [],
}) {
  final scheme = Theme.of(context).colorScheme;
  return Padding(
    padding: const EdgeInsets.fromLTRB(8, 2, 4, 4),
    child: Row(
      children: [
        Expanded(
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: onToggle,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 3),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 2),
                    AnimatedRotation(
                      turns: expanded ? 0.0 : -0.25,
                      duration: ExpressiveMotion.durationFast,
                      curve: ExpressiveMotion.emphasizedDecelerate,
                      child: Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 14,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        for (var i = 0; i < actions.length; i++) ...[
          if (i > 0) const SizedBox(width: 2),
          actions[i],
        ],
      ],
    ),
  );
}

Widget _navRow(
  BuildContext context, {
  required IconData icon,
  required String label,
  required bool selected,
  String? trailing,
  required VoidCallback onTap,
}) {
  final scheme = Theme.of(context).colorScheme;
  return Material(
    color: selected ? scheme.secondaryContainer : Colors.transparent,
    borderRadius: BorderRadius.circular(14),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        child: Row(
          children: [
            Icon(
              icon,
              size: 18,
              color: selected
                  ? scheme.onSecondaryContainer
                  : scheme.onSurfaceVariant,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected
                      ? scheme.onSecondaryContainer
                      : scheme.onSurface,
                ),
              ),
            ),
            if (trailing != null)
              Text(
                trailing,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: selected
                      ? scheme.onSecondaryContainer
                      : scheme.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

class _SidebarProjectRow extends StatefulWidget {
  const _SidebarProjectRow({
    required this.project,
    required this.expanded,
    required this.conversationCount,
    required this.onToggleExpand,
    required this.onNewConversation,
    required this.onOpenFiles,
    required this.onRevealInExplorer,
    required this.onRefresh,
  });

  final ProjectItem project;
  final bool expanded;
  final int conversationCount;
  final VoidCallback onToggleExpand;
  final VoidCallback onNewConversation;
  final VoidCallback? onOpenFiles;
  final VoidCallback? onRevealInExplorer;
  final VoidCallback onRefresh;

  @override
  State<_SidebarProjectRow> createState() => _SidebarProjectRowState();
}

class _SidebarProjectRowState extends State<_SidebarProjectRow> {
  bool _hovered = false;

  Future<void> _openContextMenu(Offset globalPos) async {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (overlay == null) return;
    final position = RelativeRect.fromRect(
      Rect.fromLTWH(globalPos.dx, globalPos.dy, 1, 1),
      Offset.zero & overlay.size,
    );
    final selected = await showMenu<String>(
      context: context,
      position: position,
      items: [
        const PopupMenuItem(
          value: 'new',
          child: Row(
            children: [
              Icon(Icons.add_rounded, size: 16),
              SizedBox(width: 8),
              Flexible(
                child: Text(
                  'New Conversation in Project',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
        if (widget.onOpenFiles != null)
          const PopupMenuItem(
            value: 'files',
            child: Row(
              children: [
                Icon(Icons.folder_copy_outlined, size: 16),
                SizedBox(width: 8),
                Flexible(
                  child: Text(
                    'Open in Files',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        if (widget.onRevealInExplorer != null)
          const PopupMenuItem(
            value: 'explorer',
            child: Row(
              children: [
                Icon(Icons.open_in_new_rounded, size: 16),
                SizedBox(width: 8),
                Flexible(
                  child: Text(
                    'Open Folder in Explorer',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        const PopupMenuItem(
          value: 'refresh',
          child: Row(
            children: [
              Icon(Icons.refresh_rounded, size: 16),
              SizedBox(width: 8),
              Flexible(
                child: Text(
                  'Refresh',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ],
    );
    if (selected == 'new') widget.onNewConversation();
    if (selected == 'files') widget.onOpenFiles?.call();
    if (selected == 'explorer') widget.onRevealInExplorer?.call();
    if (selected == 'refresh') widget.onRefresh();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onSecondaryTapDown: (d) => _openContextMenu(d.globalPosition),
        child: Material(
          color: _hovered ? scheme.surfaceContainerLow : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: widget.onToggleExpand,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 5, 6, 5),
              child: Row(
                children: [
                  AnimatedRotation(
                    turns: widget.expanded ? 0.25 : 0.0,
                    duration: ExpressiveMotion.durationFast,
                    curve: ExpressiveMotion.emphasizedDecelerate,
                    child: Icon(
                      Icons.chevron_right_rounded,
                      size: 16,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    widget.project.isCloud
                        ? Icons.cloud_outlined
                        : (widget.expanded
                            ? Icons.folder_open_rounded
                            : Icons.folder_outlined),
                    size: 15,
                    color: widget.expanded || widget.project.isCloud
                        ? scheme.primary
                        : scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      widget.project.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                  ),
                  if (_hovered) ...[
                    Builder(
                      builder: (btnCtx) => Tooltip(
                        message: 'Project actions',
                        child: InkWell(
                          borderRadius: BorderRadius.circular(999),
                          onTap: () {
                            final box = btnCtx.findRenderObject() as RenderBox?;
                            if (box != null) {
                              final pos = box.localToGlobal(
                                Offset(0, box.size.height),
                              );
                              _openContextMenu(pos);
                            }
                          },
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: Icon(
                              Icons.more_vert_rounded,
                              size: 15,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 2),
                    Tooltip(
                      message: 'New Conversation in Project',
                      child: Material(
                        color: scheme.surfaceContainerHigh,
                        shape: const CircleBorder(),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: widget.onNewConversation,
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: Icon(
                              Icons.add_rounded,
                              size: 15,
                              color: scheme.onSurface,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ] else if (widget.conversationCount > 0) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '${widget.conversationCount}',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SidebarConversationTile extends StatefulWidget {
  const _SidebarConversationTile({
    required this.item,
    required this.selected,
    required this.onTap,
    this.onOpenInSplit,
    required this.onTogglePin,
    required this.onRename,
    required this.onFork,
    required this.onCopyMarkdown,
    required this.onDelete,
  });

  final ConversationSummary item;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onOpenInSplit;
  final VoidCallback onTogglePin;
  final VoidCallback onRename;
  final VoidCallback onFork;
  final VoidCallback onCopyMarkdown;
  final VoidCallback onDelete;

  @override
  State<_SidebarConversationTile> createState() =>
      _SidebarConversationTileState();
}

class _SidebarConversationTileState extends State<_SidebarConversationTile> {
  bool _hovered = false;

  Future<void> _openContextMenu(Offset globalPos) async {
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (overlay == null) return;
    final position = RelativeRect.fromRect(
      Rect.fromLTWH(globalPos.dx, globalPos.dy, 1, 1),
      Offset.zero & overlay.size,
    );
    final selected = await showMenu<String>(
      context: context,
      position: position,
      items: [
        const PopupMenuItem(
          value: 'open',
          child: Row(
            children: [
              Icon(Icons.chat_bubble_outline_rounded, size: 15),
              SizedBox(width: 8),
              Flexible(child: Text('Open')),
            ],
          ),
        ),
        if (widget.onOpenInSplit != null)
          const PopupMenuItem(
            value: 'split',
            child: Row(
              children: [
                Icon(Icons.vertical_split_rounded, size: 15),
                SizedBox(width: 8),
                Flexible(child: Text('Open in Split View')),
              ],
            ),
          ),
        PopupMenuItem(
          value: 'pin',
          child: Row(
            children: [
              Icon(
                widget.item.pinned
                    ? Icons.push_pin_outlined
                    : Icons.push_pin_rounded,
                size: 15,
              ),
              const SizedBox(width: 8),
              Flexible(child: Text(widget.item.pinned ? 'Unpin' : 'Pin')),
            ],
          ),
        ),
        const PopupMenuItem(
          value: 'rename',
          child: Row(
            children: [
              Icon(Icons.edit_outlined, size: 15),
              SizedBox(width: 8),
              Flexible(child: Text('Rename')),
            ],
          ),
        ),
        const PopupMenuItem(
          value: 'fork',
          child: Row(
            children: [
              Icon(Icons.fork_right_rounded, size: 15),
              SizedBox(width: 8),
              Flexible(child: Text('Fork')),
            ],
          ),
        ),
        const PopupMenuItem(
          value: 'markdown',
          child: Row(
            children: [
              Icon(Icons.copy_rounded, size: 15),
              SizedBox(width: 8),
              Flexible(child: Text('Copy as Markdown')),
            ],
          ),
        ),
        const PopupMenuItem(
          value: 'delete',
          child: Row(
            children: [
              Icon(Icons.delete_outline_rounded, size: 15),
              SizedBox(width: 8),
              Flexible(child: Text('Delete')),
            ],
          ),
        ),
      ],
    );
    if (selected == 'open') widget.onTap();
    if (selected == 'split') widget.onOpenInSplit?.call();
    if (selected == 'pin') widget.onTogglePin();
    if (selected == 'rename') widget.onRename();
    if (selected == 'fork') widget.onFork();
    if (selected == 'markdown') widget.onCopyMarkdown();
    if (selected == 'delete') widget.onDelete();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onSecondaryTapDown: (d) => _openContextMenu(d.globalPosition),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 1),
          child: Material(
            color: widget.selected
                ? scheme.secondaryContainer
                : (_hovered ? scheme.surfaceContainerLow : Colors.transparent),
            borderRadius: BorderRadius.circular(14),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: widget.onTap,
              onDoubleTap: widget.onRename,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                child: Row(
                  children: [
                    if (widget.item.pinned) ...[
                      Icon(
                        Icons.push_pin_rounded,
                        size: 12,
                        color: scheme.primary,
                      ),
                      const SizedBox(width: 6),
                    ],
                    Expanded(
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              widget.item.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                    fontWeight: widget.selected
                                        ? FontWeight.w600
                                        : FontWeight.w400,
                                    color: widget.selected
                                        ? scheme.onSecondaryContainer
                                        : scheme.onSurface,
                                  ),
                            ),
                          ),
                          if (widget.item.isCloud) ...[
                            const SizedBox(width: 5),
                            Icon(
                              Icons.cloud_outlined,
                              size: 13,
                              color: scheme.onSurfaceVariant,
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    if (_hovered)
                      Builder(
                        builder: (btnCtx) => Tooltip(
                          message: 'Conversation actions',
                          child: InkWell(
                            borderRadius: BorderRadius.circular(999),
                            onTap: () {
                              final box = btnCtx.findRenderObject() as RenderBox?;
                              if (box != null) {
                                final pos = box.localToGlobal(
                                  Offset(0, box.size.height),
                                );
                                _openContextMenu(pos);
                              }
                            },
                            child: Padding(
                              padding: const EdgeInsets.all(2),
                              child: Icon(
                                Icons.more_vert_rounded,
                                size: 15,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                      )
                    else if (widget.item.isRunning || widget.item.isWaitingForUser)
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: widget.item.isRunning
                              ? scheme.primary
                              : AppTheme.orange(context),
                        ),
                      )
                    else if (widget.item.shortAgeLabel.isNotEmpty)
                      Text(
                        widget.item.shortAgeLabel,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              fontSize: 11,
                              color: scheme.onSurfaceVariant.withValues(alpha: 0.75),
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
