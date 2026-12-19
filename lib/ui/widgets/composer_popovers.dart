import 'package:kequi/kequi.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models.dart';
import 'popover_motion.dart';

/// Antigravity 2.0 `+` Add Context popover (`Files`, `Folder`, `Mentions`,
/// `Actions`, `Browser`, `Drive`).
class AddContextButton extends StatefulWidget {
  const AddContextButton({
    super.key,
    required this.enabled,
    required this.onPickFiles,
    required this.onPickFolder,
    required this.onInsertMention,
    required this.onInsertAction,
    required this.onInsertBrowser,
    required this.onSetupDrive,
  });

  final bool enabled;
  final VoidCallback onPickFiles;
  final VoidCallback onPickFolder;
  final VoidCallback onInsertMention;
  final VoidCallback onInsertAction;
  final VoidCallback onInsertBrowser;
  final VoidCallback onSetupDrive;

  @override
  State<AddContextButton> createState() => _AddContextButtonState();
}

class _AddContextButtonState extends State<AddContextButton> {
  final OverlayPortalController _portalCtrl = OverlayPortalController();

  void _toggle() {
    if (!widget.enabled) return;
    if (_portalCtrl.isShowing) {
      _portalCtrl.hide();
    } else {
      _portalCtrl.show();
    }
    setState(() {});
  }

  void _close() {
    if (_portalCtrl.isShowing) {
      _portalCtrl.hide();
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return OverlayPortal.overlayChildLayoutBuilder(
      controller: _portalCtrl,
      overlayChildBuilder: (context, layoutInfo) => PopoverFocus(
        onDismiss: _close,
        child: _buildOverlay(context, layoutInfo),
      ),
      child: Material(
        color: _portalCtrl.isShowing
            ? scheme.surfaceContainerHigh
            : Colors.transparent,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: widget.enabled ? _toggle : null,
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Icon(
              Icons.add_rounded,
              size: 18,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildOverlay(
    BuildContext context,
    OverlayChildLayoutInfo layoutInfo,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: _close,
          ),
        ),
        AnchoredPopover(
          layoutInfo: layoutInfo,
          child: PopoverMotion(
            alignment: Alignment.bottomLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 204, maxWidth: 224),
              child: Material(
                color: scheme.surfaceContainerHigh,
                elevation: 6,
                shadowColor: scheme.shadow,
                borderRadius: ExpressiveShape.radius(ExpressiveShape.large),
                clipBehavior: Clip.antiAlias,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(6),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(10, 6, 10, 4),
                        child: Text(
                          'Add Context',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                      ),
                      _row(
                        context,
                        icon: Icons.attach_file_rounded,
                        label: 'Files',
                        onTap: () {
                          _close();
                          widget.onPickFiles();
                        },
                      ),
                      _row(
                        context,
                        icon: Icons.folder_outlined,
                        label: 'Folder',
                        onTap: () {
                          _close();
                          widget.onPickFolder();
                        },
                      ),
                      _row(
                        context,
                        icon: Icons.alternate_email_rounded,
                        label: 'Mentions',
                        onTap: () {
                          _close();
                          widget.onInsertMention();
                        },
                      ),
                      _row(
                        context,
                        icon: Icons.edit_note_rounded,
                        label: 'Actions',
                        onTap: () {
                          _close();
                          widget.onInsertAction();
                        },
                      ),
                      _row(
                        context,
                        icon: Icons.language_rounded,
                        label: 'Browser',
                        onTap: () {
                          _close();
                          widget.onInsertBrowser();
                        },
                      ),
                      _row(
                        context,
                        icon: Icons.add_to_drive_rounded,
                        label: 'Drive',
                        trailing: Text(
                          'Set up',
                          textAlign: TextAlign.end,
                          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                color: scheme.primary,
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                        onTap: () {
                          _close();
                          widget.onSetupDrive();
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _row(
    BuildContext context, {
    required IconData icon,
    required String label,
    Widget? trailing,
    required VoidCallback onTap,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: Colors.transparent,
      borderRadius: ExpressiveShape.radius(ExpressiveShape.medium),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          child: Row(
            children: [
              Icon(icon, size: 16, color: scheme.onSurfaceVariant),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(color: scheme.onSurface),
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: 8),
                Flexible(child: trailing),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Antigravity 2.0 `This Computer ⌄` / `Cloud ⌄` environment selector popover.
class EnvironmentPickerButton extends StatefulWidget {
  const EnvironmentPickerButton({
    super.key,
    required this.isCloud,
    required this.onSelected,
    this.cloudAvailable = false,
    this.cloudUnavailableReason,
  });

  final bool isCloud;
  final ValueChanged<String> onSelected;
  final bool cloudAvailable;
  final String? cloudUnavailableReason;

  @override
  State<EnvironmentPickerButton> createState() => _EnvironmentPickerButtonState();
}

class _EnvironmentPickerButtonState extends State<EnvironmentPickerButton> {
  final OverlayPortalController _portalCtrl = OverlayPortalController();

  void _toggle() {
    if (_portalCtrl.isShowing) {
      _portalCtrl.hide();
    } else {
      _portalCtrl.show();
    }
    setState(() {});
  }

  void _close() {
    if (_portalCtrl.isShowing) {
      _portalCtrl.hide();
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isCloud = widget.isCloud;

    return OverlayPortal.overlayChildLayoutBuilder(
      controller: _portalCtrl,
      overlayChildBuilder: (context, layoutInfo) => PopoverFocus(
        onDismiss: _close,
        child: _buildOverlay(context, layoutInfo),
      ),
      child: Material(
        color: _portalCtrl.isShowing || isCloud
            ? scheme.surfaceContainerHigh
            : Colors.transparent,
        borderRadius: BorderRadius.circular(999),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: _toggle,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4.5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  isCloud ? Icons.cloud_outlined : Icons.desktop_windows_outlined,
                  size: 14,
                  color: isCloud ? scheme.primary : scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    isCloud ? 'Cloud' : 'This Computer',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          fontWeight: FontWeight.w500,
                          color: isCloud ? scheme.onSurface : scheme.onSurfaceVariant,
                        ),
                  ),
                ),
                const SizedBox(width: 2),
                Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 14,
                  color: scheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildOverlay(
    BuildContext context,
    OverlayChildLayoutInfo layoutInfo,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: _close,
          ),
        ),
        AnchoredPopover(
          layoutInfo: layoutInfo,
          child: PopoverMotion(
            alignment: Alignment.bottomLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 248, maxWidth: 268),
              child: Material(
                color: scheme.surfaceContainerHigh,
                elevation: 6,
                shadowColor: scheme.shadow,
                borderRadius: ExpressiveShape.radius(ExpressiveShape.large),
                clipBehavior: Clip.antiAlias,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(6),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _envOption(
                        context,
                        icon: Icons.desktop_windows_outlined,
                        title: 'This Computer',
                        subtitle: 'Run locally with your files and tools.',
                        selected: !widget.isCloud,
                        onTap: () {
                          _close();
                          widget.onSelected('local');
                        },
                      ),
                      _envOption(
                        context,
                        icon: Icons.cloud_outlined,
                        title: 'Cloud',
                        subtitle: 'Run in a remote sandbox environment.',
                        selected: widget.isCloud,
                        onTap: () {
                          _close();
                          widget.onSelected('cloud');
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _envOption(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: selected ? scheme.secondaryContainer : Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              Icon(
                icon,
                size: 16,
                color: selected
                    ? scheme.onSecondaryContainer
                    : scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: selected
                            ? scheme.onSecondaryContainer
                            : scheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: selected
                            ? scheme.onSecondaryContainer
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (selected) ...[
                const SizedBox(width: 8),
                Icon(
                  Icons.check_rounded,
                  size: 16,
                  color: scheme.onSecondaryContainer,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Antigravity 2.0 searchable `Project` selector popover (`Search Projects`,
/// compact scrollable list, `New Project`, `No Project`).
class ProjectPickerButton extends StatefulWidget {
  const ProjectPickerButton({
    super.key,
    required this.projects,
    required this.selected,
    required this.onSelected,
    required this.onCreateNewProject,
  });

  final List<ProjectItem> projects;
  final ProjectItem? selected;
  final ValueChanged<ProjectItem?> onSelected;
  final VoidCallback onCreateNewProject;

  @override
  State<ProjectPickerButton> createState() => _ProjectPickerButtonState();
}

class _ProjectPickerButtonState extends State<ProjectPickerButton> {
  final OverlayPortalController _portalCtrl = OverlayPortalController();
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _toggle() {
    if (_portalCtrl.isShowing) {
      _close();
    } else {
      setState(() {
        _searchCtrl.clear();
        _query = '';
      });
      _portalCtrl.show();
    }
  }

  void _close() {
    if (_portalCtrl.isShowing) {
      _portalCtrl.hide();
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sel = widget.selected;

    return OverlayPortal.overlayChildLayoutBuilder(
      controller: _portalCtrl,
      overlayChildBuilder: (context, layoutInfo) => PopoverFocus(
        onDismiss: _close,
        child: _buildOverlay(context, layoutInfo),
      ),
      child: Material(
        color: sel != null || _portalCtrl.isShowing
            ? scheme.surfaceContainerHigh
            : Colors.transparent,
        borderRadius: BorderRadius.circular(999),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: _toggle,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4.5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  sel != null ? Icons.folder_outlined : Icons.folder_off_outlined,
                  size: 14,
                  color: sel != null ? scheme.onSurface : scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 5),
                Flexible(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 160),
                    child: Text(
                      sel != null ? sel.name : 'No Project',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            fontWeight: sel != null ? FontWeight.w600 : FontWeight.w500,
                            color: sel != null
                                ? scheme.onSurface
                                : scheme.onSurfaceVariant,
                          ),
                    ),
                  ),
                ),
                const SizedBox(width: 2),
                Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 14,
                  color: scheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildOverlay(
    BuildContext context,
    OverlayChildLayoutInfo layoutInfo,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final filtered = widget.projects
        .where(
          (p) =>
              _query.isEmpty ||
              p.name.toLowerCase().contains(_query.toLowerCase()),
        )
        .toList();

    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: _close,
          ),
        ),
        AnchoredPopover(
          layoutInfo: layoutInfo,
          child: PopoverMotion(
            alignment: Alignment.bottomLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minWidth: 256,
                maxWidth: 276,
                maxHeight: 360,
              ),
              child: Material(
                color: scheme.surfaceContainerHigh,
                elevation: 6,
                shadowColor: scheme.shadow,
                borderRadius: ExpressiveShape.radius(ExpressiveShape.large),
                clipBehavior: Clip.antiAlias,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final search = Padding(
                      padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
                      child: Material(
                        color: scheme.surfaceContainer,
                        borderRadius: BorderRadius.circular(12),
                        child: TextField(
                          controller: _searchCtrl,
                          autofocus: true,
                          onChanged: (v) => setState(() => _query = v.trim()),
                          style: Theme.of(context).textTheme.bodyMedium,
                          decoration: InputDecoration(
                            hintText: 'Search Projects',
                            hintStyle: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(color: scheme.onSurfaceVariant),
                            prefixIconConstraints: const BoxConstraints(
                              minWidth: 36,
                            ),
                            prefixIcon: Icon(
                              Icons.search_rounded,
                              size: 16,
                              color: scheme.onSurfaceVariant,
                            ),
                            border: InputBorder.none,
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                          ),
                        ),
                      ),
                    );
                    final results = Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final proj in filtered)
                            _projectRow(
                              context,
                              icon: Icons.folder_outlined,
                              label: proj.name,
                              selected: widget.selected?.id == proj.id,
                              onTap: () {
                                _close();
                                widget.onSelected(proj);
                              },
                            ),
                          if (filtered.isEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 10,
                              ),
                              child: Text(
                                'No matching projects',
                                style: Theme.of(context).textTheme.labelSmall
                                    ?.copyWith(color: scheme.onSurfaceVariant),
                              ),
                            ),
                        ],
                      ),
                    );
                    final actions = Padding(
                      padding: const EdgeInsets.fromLTRB(6, 4, 6, 6),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _projectRow(
                            context,
                            icon: Icons.create_new_folder_outlined,
                            label: 'New Project',
                            selected: false,
                            onTap: () {
                              _close();
                              widget.onCreateNewProject();
                            },
                          ),
                          _projectRow(
                            context,
                            icon: Icons.folder_off_outlined,
                            label: 'No Project',
                            selected: widget.selected == null,
                            onTap: () {
                              _close();
                              widget.onSelected(null);
                            },
                          ),
                        ],
                      ),
                    );
                    final scrollTogether =
                        constraints.maxHeight <
                        114 + MediaQuery.textScalerOf(context).scale(52);
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        search,
                        Flexible(
                          child: SingleChildScrollView(
                            child: scrollTogether
                                ? Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [results, actions],
                                  )
                                : results,
                          ),
                        ),
                        if (!scrollTogether) actions,
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _projectRow(
    BuildContext context, {
    required IconData icon,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: selected ? scheme.secondaryContainer : Colors.transparent,
      borderRadius: ExpressiveShape.radius(ExpressiveShape.medium),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              Icon(
                icon,
                size: 15,
                color: selected
                    ? scheme.onSecondaryContainer
                    : scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    color: selected
                        ? scheme.onSecondaryContainer
                        : scheme.onSurface,
                  ),
                ),
              ),
              if (selected) ...[
                const SizedBox(width: 8),
                Icon(
                  Icons.check_rounded,
                  size: 16,
                  color: scheme.onSecondaryContainer,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
