import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:kequi/kequi.dart';
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

import '../core/agy_controller.dart';
import '../core/models.dart';
import 'pages/chat_page.dart';
import 'pages/extensions_page.dart';
import 'pages/inspector_panel.dart';
import 'pages/settings_page.dart';
import 'widgets/account_switcher_popover.dart';
import 'widgets/command_palette_dialog.dart';
import 'widgets/conversation_delete_dialog.dart';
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
  const AgyAppShell({super.key, required this.controller});

  final AgyController controller;

  @override
  State<AgyAppShell> createState() => _AgyAppShellState();
}

class _AgyAppShellState extends State<AgyAppShell> {
  final TextEditingController _searchCtrl = TextEditingController();
  _ShellSection _section = _ShellSection.chat;
  int _extensionsTab = 1; // 1 = Plugins, 3 = Automations
  bool _settingsOpen = false;
  bool _settingsOpenAccount = false;
  bool _sidebarCollapsed = false;
  bool _searchOpen = false;
  bool _projectsSectionExpanded = true;
  bool _conversationsSectionExpanded = true;
  bool _sortProjectsAlpha = false;
  bool _hideEmptyProjects = false;
  bool _inspectorOpen = false;
  InspectorTab _inspectorTab = InspectorTab.files;
  final ValueNotifier<double?> _inspectorWidthNotifier = ValueNotifier(null);
  final ValueNotifier<({bool hover, bool dragging})> _inspectorHandleNotifier =
      ValueNotifier((hover: false, dragging: false));
  bool _inspectorExpanded = false;
  String? _focusDiffUri;
  String _searchQuery = '';
  String _sidebarFilter = 'all'; // all | pinned | active
  final Set<String> _expandedProjects = {};
  bool _initializedProjectExpansion = false;

  Future<void> _createNewProject(AgyController ctrl) async {
    final uri = await FilePicker.pickDirectory(
      dialogTitle: 'Create New Project from Folder',
    );
    if (uri != null) {
      await ctrl.createProjectFromFolder(uri.toString());
      if (mounted) {
        setState(() {
          _section = _ShellSection.chat;
          _projectsSectionExpanded = true;
        });
      }
    }
  }

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleGlobalKeyEvent);
  }

  bool _handleGlobalKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      if (_settingsOpen) {
        setState(() => _settingsOpen = false);
        return true;
      }
      if (_section != _ShellSection.chat) {
        setState(() => _section = _ShellSection.chat);
        return true;
      }
    }
    return false;
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleGlobalKeyEvent);
    _searchCtrl.dispose();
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
          _settingsOpen = false;
        });
        ctrl.startNewDraft();
      },
      onOpenSettings: () => setState(() {
        _settingsOpen = true;
        _settingsOpenAccount = false;
      }),
      onOpenPlugins: () => setState(() {
        _settingsOpen = false;
        _section = _ShellSection.tools;
        _extensionsTab = 1;
      }),
      onOpenOverview: () {
        setState(() {
          _settingsOpen = false;
          _section = _ShellSection.chat;
          _inspectorOpen = true;
          _inspectorTab = InspectorTab.overview;
        });
        ctrl.refreshActiveDiffs();
      },
      onToggleSidebar: () =>
          setState(() => _sidebarCollapsed = !_sidebarCollapsed),
      onSelectConversation: (id) {
        setState(() {
          _settingsOpen = false;
          _section = _ShellSection.chat;
        });
        ctrl.selectConversation(id);
      },
      onOpenFile: (uri) {
        ctrl.openFile(uri);
        setState(() {
          _settingsOpen = false;
          _section = _ShellSection.chat;
          _inspectorOpen = true;
          _inspectorTab = InspectorTab.files;
        });
      },
      onSelectProject: (proj) {
        setState(() {
          _settingsOpen = false;
          _section = _ShellSection.chat;
          _expandedProjects.add(proj.id);
        });
        ctrl.startNewDraft(project: proj);
      },
    );
  }

  void _openInspectorTab(InspectorTab tab) {
    setState(() {
      if (_inspectorOpen && _inspectorTab == tab) {
        _inspectorOpen = false;
      } else {
        _inspectorOpen = true;
        _inspectorTab = tab;
      }
    });
    if (tab == InspectorTab.diffs) {
      widget.controller.refreshActiveDiffs();
    }
  }

  void _openReviewForFile(String uri) {
    setState(() {
      _section = _ShellSection.chat;
      _inspectorOpen = true;
      _inspectorTab = InspectorTab.diffs;
      _focusDiffUri = uri;
    });
    widget.controller.refreshActiveDiffs();
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    return ListenableBuilder(
      listenable: ctrl,
      builder: (context, _) => _buildShell(context, ctrl),
    );
  }

  Widget _buildShell(BuildContext context, AgyController ctrl) {
    final scheme = Theme.of(context).colorScheme;
    final hideMainSidebar = _sidebarCollapsed;
    final showInspectorSlot = _section == _ShellSection.chat && _inspectorOpen;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyB, control: true): () =>
            setState(() => _sidebarCollapsed = !_sidebarCollapsed),
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): () =>
            _openCommandPalette(context, ctrl),
        const SingleActivator(LogicalKeyboardKey.keyN, control: true): () {
          setState(() {
            _settingsOpen = false;
            _section = _ShellSection.chat;
          });
          ctrl.startNewDraft();
        },
        const SingleActivator(LogicalKeyboardKey.keyN, control: true, shift: true):
            () => ctrl.openNewWindow(
                  workspaceUri: ctrl.settings.activeWorkspaceUri,
                ),
        const SingleActivator(LogicalKeyboardKey.comma, control: true): () =>
            setState(() {
              _settingsOpen = !_settingsOpen;
              _settingsOpenAccount = false;
            }),
        const SingleActivator(LogicalKeyboardKey.keyJ, control: true): () =>
            _openInspectorTab(InspectorTab.terminal),
        const SingleActivator(LogicalKeyboardKey.keyO, control: true, shift: true):
            () => _openInspectorTab(InspectorTab.overview),
        const SingleActivator(LogicalKeyboardKey.backslash, control: true): () =>
            setState(() => _inspectorOpen = !_inspectorOpen),
      },
      child: Focus(
        autofocus: true,
        child: TickerMode(
          enabled: !ctrl.isInTray,
          child: Scaffold(
          backgroundColor: scheme.surfaceContainerLowest,
          body: Stack(
            children: [
              Column(
                children: [
              if (Platform.isWindows) _buildDesktopTitleBar(context, ctrl),
              AnimatedSize(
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
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Row(
                    children: [
                      // Smoothly animated collapsible left sidebar (auto-hidden in Settings)
                      AnimatedContainer(
                        duration: ExpressiveMotion.durationDefault,
                        curve: ExpressiveMotion.emphasizedDecelerate,
                        width: hideMainSidebar ? 0 : 278,
                        child: hideMainSidebar
                            ? const SizedBox.shrink()
                            : RepaintBoundary(
                                child: ClipRect(
                                  child: OverflowBox(
                                    alignment: Alignment.centerLeft,
                                    minWidth: 278,
                                    maxWidth: 278,
                                    child: Padding(
                                      padding: const EdgeInsets.only(right: 10),
                                      child: _buildSidebar(context, ctrl),
                                    ),
                                  ),
                                ),
                              ),
                      ),
                      // Main floating rounded sheet
                      Expanded(
                        child: RepaintBoundary(
                          child: Material(
                            color: scheme.surface,
                            borderRadius:
                                ExpressiveShape.radius(ExpressiveShape.extraLarge),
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
                                  child: SlideTransition(
                                    position: slide,
                                    child: child,
                                  ),
                                );
                              },
                              child: switch (_section) {
                                _ShellSection.chat => ChatPage(
                                    key: const ValueKey(_ShellSection.chat),
                                    controller: ctrl,
                                    sidebarCollapsed: _sidebarCollapsed,
                                    onToggleSidebar: () => setState(
                                      () => _sidebarCollapsed = !_sidebarCollapsed,
                                    ),
                                    inspectorOpen: _inspectorOpen,
                                    inspectorTab: _inspectorTab,
                                    onOpenInspectorTab: _openInspectorTab,
                                    onOpenReviewFile: _openReviewForFile,
                                    onOpenPlugins: () => setState(() {
                                      _section = _ShellSection.tools;
                                      _extensionsTab = 1;
                                    }),
                                  ),
                                _ShellSection.tools => ExtensionsPage(
                                    key: const ValueKey(_ShellSection.tools),
                                    controller: ctrl,
                                    sidebarCollapsed: _sidebarCollapsed,
                                    initialTab: _extensionsTab,
                                    onToggleSidebar: () => setState(
                                      () => _sidebarCollapsed = !_sidebarCollapsed,
                                    ),
                                    onBackToChat: () => setState(
                                      () => _section = _ShellSection.chat,
                                    ),
                                  ),
                              },
                            ),
                          ),
                        ),
                      ),
                      // Smoothly animated Split View / Side Question pane
                      AnimatedSize(
                        duration: ExpressiveMotion.durationDefault,
                        curve: ExpressiveMotion.emphasizedDecelerate,
                        alignment: Alignment.centerRight,
                        child: (_section == _ShellSection.chat &&
                                ctrl.splitCascadeId != null)
                            ? Padding(
                                padding: const EdgeInsets.only(left: 10),
                                child: SizedBox(
                                  width: (MediaQuery.sizeOf(context).width * 0.34)
                                      .clamp(340.0, 560.0),
                                  child: RepaintBoundary(
                                    child: SplitChatPane(
                                      controller: ctrl,
                                      onOpenFile: (uri) {
                                        ctrl.openFile(uri);
                                        _openInspectorTab(InspectorTab.files);
                                      },
                                    ),
                                  ),
                                ),
                              )
                            : const SizedBox.shrink(),
                      ),
                      // Smoothly animated resizable right inspector / Review sheet
                      AnimatedSize(
                        duration: ExpressiveMotion.durationDefault,
                        curve: ExpressiveMotion.emphasizedDecelerate,
                        alignment: Alignment.centerRight,
                        child: !showInspectorSlot
                            ? const SizedBox.shrink()
                            : Builder(
                          builder: (context) {
                            final totalWidth = MediaQuery.sizeOf(context).width;
                            final sidebarW = hideMainSidebar ? 0.0 : 278.0;
                            final avail = (totalWidth - sidebarW - 20.0).clamp(0.0, totalWidth);
                            if (avail < 620) return const SizedBox.shrink();
                            final minW = 340.0;
                            final maxW = (avail - 320.0).clamp(minW, avail * 0.78);
                            final defaultW = _inspectorTab == InspectorTab.diffs
                                ? (avail * 0.54).clamp(minW, maxW)
                                : (totalWidth >= 1320 ? 460.0 : 390.0).clamp(minW, maxW);

                            final inspectorChild = RepaintBoundary(
                              child: InspectorPanel(
                                controller: ctrl,
                                activeTab: _inspectorTab,
                                focusDiffUri: _focusDiffUri,
                                isExpandedWidth: _inspectorExpanded,
                                onToggleExpandWidth: () => setState(
                                  () => _inspectorExpanded = !_inspectorExpanded,
                                ),
                                onTabChanged: (t) =>
                                    setState(() => _inspectorTab = t),
                                onOpenPlugins: () => setState(() {
                                  _section = _ShellSection.tools;
                                  _extensionsTab = 1;
                                }),
                                onClose: () =>
                                    setState(() => _inspectorOpen = false),
                              ),
                            );

                            return ValueListenableBuilder<double?>(
                              valueListenable: _inspectorWidthNotifier,
                              child: inspectorChild,
                              builder: (context, draggedW, child) {
                                final effectiveW = _inspectorExpanded
                                    ? (avail * 0.72).clamp(minW, maxW)
                                    : (draggedW ?? defaultW).clamp(minW, maxW);
                                return Row(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    MouseRegion(
                                      cursor: SystemMouseCursors.resizeColumn,
                                      onEnter: (_) {
                                        final cur = _inspectorHandleNotifier.value;
                                        if (!cur.hover) {
                                          _inspectorHandleNotifier.value =
                                              (hover: true, dragging: cur.dragging);
                                        }
                                      },
                                      onExit: (_) {
                                        final cur = _inspectorHandleNotifier.value;
                                        if (cur.hover) {
                                          _inspectorHandleNotifier.value =
                                              (hover: false, dragging: cur.dragging);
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
                                          _inspectorHandleNotifier.value =
                                              (hover: cur.hover, dragging: true);
                                          _inspectorWidthNotifier.value ??= effectiveW;
                                          if (_inspectorExpanded) {
                                            setState(() => _inspectorExpanded = false);
                                          }
                                        },
                                        onHorizontalDragUpdate: (details) {
                                          final base =
                                              _inspectorWidthNotifier.value ?? effectiveW;
                                          _inspectorWidthNotifier.value =
                                              (base - details.delta.dx).clamp(minW, maxW);
                                        },
                                        onHorizontalDragEnd: (_) {
                                          final cur = _inspectorHandleNotifier.value;
                                          _inspectorHandleNotifier.value =
                                              (hover: cur.hover, dragging: false);
                                        },
                                        onHorizontalDragCancel: () {
                                          final cur = _inspectorHandleNotifier.value;
                                          _inspectorHandleNotifier.value =
                                              (hover: cur.hover, dragging: false);
                                        },
                                        child: SizedBox(
                                          width: 12,
                                          child: Center(
                                            child: ValueListenableBuilder<
                                                ({bool hover, bool dragging})>(
                                              valueListenable: _inspectorHandleNotifier,
                                              builder: (context, hs, _) =>
                                                  AnimatedContainer(
                                                duration: ExpressiveMotion.durationFast,
                                                width: hs.dragging
                                                    ? 4
                                                    : (hs.hover ? 3 : 2),
                                                height: hs.dragging || hs.hover
                                                    ? 56
                                                    : 34,
                                                decoration: BoxDecoration(
                                                  color: hs.dragging
                                                      ? scheme.primary
                                                      : (hs.hover
                                                          ? scheme.primary
                                                              .withValues(alpha: 0.65)
                                                          : scheme.outlineVariant
                                                              .withValues(alpha: 0.32)),
                                                  borderRadius:
                                                      BorderRadius.circular(999),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    SizedBox(
                                      width: effectiveW,
                                      child: child,
                                    ),
                                  ],
                                );
                              },
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
                ],
              ),
              // Modal Settings overlay (preserves ChatPage state & drafts underneath, closes on Esc or backdrop tap)
              Positioned.fill(
                child: IgnorePointer(
                  ignoring: !_settingsOpen,
                  child: AnimatedSwitcher(
                    duration: ExpressiveMotion.durationFast,
                    switchInCurve: ExpressiveMotion.emphasizedDecelerate,
                    switchOutCurve: ExpressiveMotion.emphasizedAccelerate,
                    transitionBuilder: (child, anim) {
                      final scale =
                          Tween<double>(begin: 0.97, end: 1.0).animate(anim);
                      return FadeTransition(
                        opacity: anim,
                        child: ScaleTransition(scale: scale, child: child),
                      );
                    },
                    child: _settingsOpen
                        ? Stack(
                            key: const ValueKey('settings_modal'),
                            children: [
                              GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () =>
                                    setState(() => _settingsOpen = false),
                                child: Container(
                                  color: Colors.black.withValues(alpha: 0.52),
                                ),
                              ),
                              Center(
                                child: Padding(
                                  padding: const EdgeInsets.all(24),
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: 1020,
                                      maxHeight: 740,
                                    ),
                                    child: Material(
                                      color: scheme.surfaceContainerLowest,
                                      elevation: 20,
                                      shadowColor:
                                          Colors.black.withValues(alpha: 0.55),
                                      borderRadius: ExpressiveShape.radius(
                                        ExpressiveShape.extraLarge,
                                      ),
                                      clipBehavior: Clip.antiAlias,
                                      child: SettingsPage(
                                        key: ValueKey(
                                            'settings_$_settingsOpenAccount'),
                                        controller: ctrl,
                                        sidebarCollapsed: _sidebarCollapsed,
                                        initialOpenAccount:
                                            _settingsOpenAccount,
                                        onToggleSidebar: () => setState(
                                          () => _sidebarCollapsed =
                                              !_sidebarCollapsed,
                                        ),
                                        onBackToChat: () => setState(
                                            () => _settingsOpen = false),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          )
                        : const SizedBox.shrink(),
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

  Widget _buildDesktopTitleBar(BuildContext context, AgyController ctrl) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    void startDrag() {
      try {
        WindowManager.instance.getCurrent()?.startDragging();
      } catch (_) {}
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
      } catch (_) {}
    }

    void minimize() {
      try {
        WindowManager.instance.getCurrent()?.minimize();
      } catch (_) {}
    }

    void closeWindow() {
      if (Platform.isWindows) {
        ctrl.hideToTray();
        return;
      }
      try {
        WindowManager.instance.getCurrent()?.close();
      } catch (_) {}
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
                      'Antigravity',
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

  Widget _buildSidebar(BuildContext context, AgyController ctrl) {
    final scheme = Theme.of(context).colorScheme;

    final query = _searchQuery.toLowerCase();
    final convById = {
      for (final c in ctrl.conversations) c.cascadeId: c,
    };
    var visibleProjects = List<ProjectItem>.from(ctrl.visibleProjects);
    if (_hideEmptyProjects) {
      visibleProjects =
          visibleProjects.where((p) => p.conversationIds.isNotEmpty).toList();
    }
    if (_sortProjectsAlpha) {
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
      if (c.isHiddenFromSidebar || internalProjectConvIds.contains(c.cascadeId)) {
        return false;
      }
      if (query.isNotEmpty && !c.title.toLowerCase().contains(query)) {
        return false;
      }
      if (_sidebarFilter == 'pinned') return c.pinned;
      if (_sidebarFilter == 'active') return c.isRunning || c.isWaitingForUser;
      return true;
    }

    final pinnedConvs = ctrl.conversations
        .where((c) => c.pinned && !c.archived)
        .where(matchesFilter)
        .toList();
    final unassignedConvs = ctrl.conversations
        .where((c) => !c.pinned && !c.archived && !assignedIds.contains(c.cascadeId))
        .where(matchesFilter)
        .toList();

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
                onPressed: () => setState(() => _sidebarCollapsed = true),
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
                  color: _sidebarFilter == 'all'
                      ? scheme.onSurfaceVariant
                      : scheme.primary,
                ),
                onSelected: (v) => setState(() => _sidebarFilter = v),
                itemBuilder: (_) => [
                  CheckedPopupMenuItem(
                    value: 'all',
                    checked: _sidebarFilter == 'all',
                    child: const Text('All conversations'),
                  ),
                  CheckedPopupMenuItem(
                    value: 'pinned',
                    checked: _sidebarFilter == 'pinned',
                    child: const Text('Pinned only'),
                  ),
                  CheckedPopupMenuItem(
                    value: 'active',
                    checked: _sidebarFilter == 'active',
                    child: const Text('Active / Waiting'),
                  ),
                ],
              ),
              IconButton(
                tooltip: _searchOpen ? 'Close search' : 'Search conversations',
                visualDensity: VisualDensity.compact,
                onPressed: () {
                  setState(() {
                    _searchOpen = !_searchOpen;
                    if (!_searchOpen) {
                      _searchCtrl.clear();
                      _searchQuery = '';
                    }
                  });
                },
                icon: Icon(
                  _searchOpen ? Icons.close_rounded : Icons.search_rounded,
                  size: 18,
                  color: _searchOpen ? scheme.primary : scheme.onSurfaceVariant,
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
          child: _searchOpen
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                  child: Material(
                    color: scheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(999),
                    child: TextField(
                      controller: _searchCtrl,
                      autofocus: true,
                      onChanged: (v) => setState(() => _searchQuery = v.trim()),
                      style: Theme.of(context).textTheme.bodySmall,
                      decoration: InputDecoration(
                        hintText: 'Search conversations…',
                        hintStyle: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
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

        // Antigravity 2.0 top nav items: + New Conversation, Automations, Plugins
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(
            children: [
              _navRow(
                context,
                icon: Icons.add_rounded,
                label: 'New Conversation',
                selected: _section == _ShellSection.chat &&
                    ctrl.activeCascadeId == null &&
                    ctrl.draftProject == null,
                onTap: () {
                  setState(() => _section = _ShellSection.chat);
                  ctrl.startNewDraft();
                },
              ),
              const SizedBox(height: 2),
              _navRow(
                context,
                icon: Icons.schedule_rounded,
                label: 'Automations',
                selected: _section == _ShellSection.tools && _extensionsTab == 3,
                onTap: () => setState(() {
                  _extensionsTab = 3;
                  _section = _ShellSection.tools;
                }),
              ),
              const SizedBox(height: 2),
              _navRow(
                context,
                icon: Icons.extension_outlined,
                label: 'Plugins',
                selected: _section == _ShellSection.tools && _extensionsTab != 3,
                onTap: () => setState(() {
                  _extensionsTab = 1;
                  _section = _ShellSection.tools;
                }),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // Projects & Conversations scroll area
        Expanded(
          child: ListView(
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
                for (final c in pinnedConvs)
                  _SidebarConversationTile(
                    item: c,
                    selected:
                        _section == _ShellSection.chat && c.cascadeId == ctrl.activeCascadeId,
                    onTap: () {
                      setState(() => _section = _ShellSection.chat);
                      ctrl.selectConversation(c.cascadeId);
                    },
                    onOpenInSplit: () {
                      setState(() => _section = _ShellSection.chat);
                      ctrl.openSplitConversation(c.cascadeId);
                    },
                    onTogglePin: () => ctrl.updateConversationAnnotations(
                      c.cascadeId,
                      pinned: !c.pinned,
                    ),
                    onRename: () => _promptRename(context, ctrl, c),
                    onFork: () {
                      setState(() => _section = _ShellSection.chat);
                      ctrl.forkConversation(c.cascadeId);
                    },
                    onCopyMarkdown: () => _copyConversationMarkdown(context, ctrl, c.cascadeId),
                    onDelete: () => confirmConversationDeletion(
                      context, ctrl, c.cascadeId, c.title,
                    ),
                  ),
                const SizedBox(height: 6),
              ],

              // Collapsible Projects header with Create New Project + filter buttons
              _sectionHeaderRow(
                context,
                title: 'Projects',
                expanded: _projectsSectionExpanded || query.isNotEmpty,
                onToggle: () => setState(
                  () => _projectsSectionExpanded = !_projectsSectionExpanded,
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
                            ? () => _createNewProject(ctrl)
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
                      setState(() {
                        if (v == 'recent') _sortProjectsAlpha = false;
                        if (v == 'alpha') _sortProjectsAlpha = true;
                        if (v == 'empty') _hideEmptyProjects = !_hideEmptyProjects;
                      });
                    },
                    itemBuilder: (_) => [
                      CheckedPopupMenuItem(
                        value: 'recent',
                        checked: !_sortProjectsAlpha,
                        child: const Text('Sort by recent'),
                      ),
                      CheckedPopupMenuItem(
                        value: 'alpha',
                        checked: _sortProjectsAlpha,
                        child: const Text('Sort A–Z'),
                      ),
                      CheckedPopupMenuItem(
                        value: 'empty',
                        checked: _hideEmptyProjects,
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
                child: (_projectsSectionExpanded || query.isNotEmpty)
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final proj in visibleProjects)
                            ..._buildProjectGroup(context, ctrl, proj, convById, query),
                        ],
                      )
                    : const SizedBox.shrink(),
              ),

              const SizedBox(height: 8),

              // Collapsible Conversations header with `+` (New Conversation without project)
              _sectionHeaderRow(
                context,
                title: 'Conversations',
                expanded: _conversationsSectionExpanded || query.isNotEmpty,
                onToggle: () => setState(
                  () => _conversationsSectionExpanded = !_conversationsSectionExpanded,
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
                          setState(() => _section = _ShellSection.chat);
                          ctrl.startNewDraft();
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
                child: (_conversationsSectionExpanded || query.isNotEmpty)
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final c in unassignedConvs)
                            _SidebarConversationTile(
                              item: c,
                              selected: _section == _ShellSection.chat &&
                                  c.cascadeId == ctrl.activeCascadeId,
                              onTap: () {
                                setState(() => _section = _ShellSection.chat);
                                ctrl.selectConversation(c.cascadeId);
                              },
                              onOpenInSplit: () {
                                setState(() => _section = _ShellSection.chat);
                                ctrl.openSplitConversation(c.cascadeId);
                              },
                              onTogglePin: () => ctrl.updateConversationAnnotations(
                                c.cascadeId,
                                pinned: !c.pinned,
                              ),
                              onRename: () => _promptRename(context, ctrl, c),
                              onFork: () {
                                setState(() => _section = _ShellSection.chat);
                                ctrl.forkConversation(c.cascadeId);
                              },
                              onCopyMarkdown: () =>
                                  _copyConversationMarkdown(context, ctrl, c.cascadeId),
                              onDelete: () => confirmConversationDeletion(
                                context, ctrl, c.cascadeId, c.title,
                              ),
                            ),
                        ],
                      )
                    : const SizedBox.shrink(),
              ),

              if (visibleProjects.isEmpty && unassignedConvs.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 24, 12, 12),
                  child: Text(
                    ctrl.serverStatus.isRunning
                        ? 'No conversations yet'
                        : 'Waiting for language_server…',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                  ),
                ),
            ],
          ),
        ),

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
                selected: _settingsOpen,
                onTap: () => setState(() {
                  _settingsOpenAccount = false;
                  _settingsOpen = true;
                }),
              ),
              const SizedBox(height: 6),
              AccountSwitcherPill(
                controller: ctrl,
                onOpenSettings: () => setState(() {
                  _settingsOpenAccount = true;
                  _settingsOpen = true;
                }),
              ),
            ],
          ),
        ),
      ],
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
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: onToggle,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 3),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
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
          const Spacer(),
          for (var i = 0; i < actions.length; i++) ...[
            if (i > 0) const SizedBox(width: 2),
            actions[i],
          ],
        ],
      ),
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

    if (!_initializedProjectExpansion && ctrl.projects.isNotEmpty) {
      _initializedProjectExpansion = true;
      for (final p in ctrl.projects.take(3)) {
        if (p.conversationIds.isNotEmpty) {
          _expandedProjects.add(p.id);
        }
      }
    }

    final expanded =
        query.isNotEmpty || _expandedProjects.contains(proj.id);

    return [
      _SidebarProjectRow(
        project: proj,
        expanded: expanded,
        conversationCount: matchingConvs.length,
        onToggleExpand: () {
          setState(() {
            if (_expandedProjects.contains(proj.id)) {
              _expandedProjects.remove(proj.id);
            } else {
              _expandedProjects.add(proj.id);
            }
          });
          if (proj.workspaceUris.isNotEmpty) {
            ctrl.openWorkspace(proj.workspaceUris.first);
          }
        },
        onNewConversation: () {
          setState(() {
            _section = _ShellSection.chat;
            _expandedProjects.add(proj.id);
          });
          ctrl.startNewConversationInProject(proj);
        },
        onOpenFiles: proj.workspaceUris.isNotEmpty
            ? () {
                ctrl.openWorkspace(proj.workspaceUris.first);
                setState(() {
                  _section = _ShellSection.chat;
                  _inspectorOpen = true;
                  _inspectorTab = InspectorTab.files;
                });
              }
            : null,
        onRevealInExplorer: proj.workspaceUris.isNotEmpty
            ? () => _revealInFileManager(fileUriToPath(proj.workspaceUris.first))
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
                              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                    color: scheme.onSurfaceVariant.withValues(alpha: 0.7),
                                  ),
                            ),
                          ),
                          InkWell(
                            borderRadius: BorderRadius.circular(999),
                            onTap: () {
                              setState(() => _section = _ShellSection.chat);
                              ctrl.startNewConversationInProject(proj);
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              child: Text(
                                '+ New',
                                style: Theme.of(context).textTheme.labelSmall?.copyWith(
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
                        child: _SidebarConversationTile(
                          item: c,
                          selected: _section == _ShellSection.chat &&
                              c.cascadeId == ctrl.activeCascadeId,
                          onTap: () {
                            setState(() => _section = _ShellSection.chat);
                            ctrl.selectConversation(c.cascadeId);
                          },
                          onOpenInSplit: () {
                            setState(() => _section = _ShellSection.chat);
                            ctrl.openSplitConversation(c.cascadeId);
                          },
                          onTogglePin: () => ctrl.updateConversationAnnotations(
                            c.cascadeId,
                            pinned: !c.pinned,
                          ),
                          onRename: () => _promptRename(context, ctrl, c),
                          onFork: () {
                            setState(() => _section = _ShellSection.chat);
                            ctrl.forkConversation(c.cascadeId);
                          },
                          onCopyMarkdown: () =>
                              _copyConversationMarkdown(context, ctrl, c.cascadeId),
                          onDelete: () => confirmConversationDeletion(
                            context, ctrl, c.cascadeId, c.title,
                          ),
                        ),
                      ),
                ],
              )
            : const SizedBox.shrink(),
      ),
    ];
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
                color: selected ? scheme.onSecondaryContainer : scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                        color: selected ? scheme.onSecondaryContainer : scheme.onSurface,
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
    } catch (_) {}
  }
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
              Text('New Conversation in Project'),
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
                Text('Open in Files'),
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
                Text('Open Folder in Explorer'),
              ],
            ),
          ),
        const PopupMenuItem(
          value: 'refresh',
          child: Row(
            children: [
              Icon(Icons.refresh_rounded, size: 16),
              SizedBox(width: 8),
              Text('Refresh'),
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
