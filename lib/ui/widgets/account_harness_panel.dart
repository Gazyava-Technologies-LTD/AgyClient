import 'package:flutter/services.dart';
import 'package:kequi/kequi.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/account_harness.dart';
import '../../core/agy_controller.dart';
import '../../core/models.dart';
import 'markdown_view.dart';

/// Multi-account parallel compute harness panel ("Repultion Cluster").
/// Links multiple signed-in account profiles (each running its own isolated
/// `language_server` process) into a single orchestrated compute block with
/// file-edit isolation (Read-Only / Git Worktrees), pre-flight auth & quota
/// checks, inline WAITING approval, tool activity, auto-failover, auto-sleep,
/// and persistent run history.
class AccountHarnessPanel extends StatefulWidget {
  const AccountHarnessPanel({
    super.key,
    required this.controller,
  });

  final AgyController controller;

  @override
  State<AccountHarnessPanel> createState() => _AccountHarnessPanelState();
}

class _AccountHarnessPanelState extends State<AccountHarnessPanel> {
  final TextEditingController _promptCtrl = TextEditingController();
  final Map<String, TextEditingController> _customCtrls = {};
  final Set<String> _expandedOutputs = {};
  bool _historyExpanded = false;

  AccountHarnessOrchestrator get _harness => widget.controller.harness;

  @override
  void dispose() {
    _promptCtrl.dispose();
    for (final c in _customCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _customControllerFor(String profileId) {
    return _customCtrls.putIfAbsent(
      profileId,
      () => TextEditingController(text: _harness.customPromptFor(profileId)),
    );
  }

  String _formatDuration(Duration? d) {
    if (d == null) return '';
    final secs = d.inSeconds;
    if (secs < 60) return '${secs}s';
    final mins = secs ~/ 60;
    final rem = secs % 60;
    return '${mins}m ${rem}s';
  }

  String _formatTimestamp(DateTime dt) {
    final local = dt.toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '${local.month}/${local.day} $hh:$mm';
  }

  String _autoSleepLabel(int minutes) => switch (minutes) {
        0 => 'Sleep: Off',
        -1 => 'Sleep: After run',
        _ => 'Sleep: ${minutes}m',
      };

  Color _workerStatusColor(ServerStatus st, ColorScheme scheme) {
    if (st.isRunning) return const Color(0xFF4CAF50);
    if (st.isStarting) return const Color(0xFFE6A23C);
    if (st.isError) return scheme.error;
    return scheme.onSurfaceVariant.withValues(alpha: 0.45);
  }

  String _workerStatusText(ServerStatus st, bool isPrimary) {
    if (st.isRunning) {
      final port = st.port > 0 ? ':${st.port}' : 'online';
      return isPrimary ? 'Primary · $port' : 'Worker · $port';
    }
    if (st.isStarting) return 'Booting…';
    if (st.isError) return 'Error';
    return isPrimary ? 'Primary · offline' : 'Offline';
  }

  IconData _toolIcon(ChatStepKind kind) => switch (kind) {
        ChatStepKind.runCommand => Icons.terminal_rounded,
        ChatStepKind.viewFile => Icons.visibility_outlined,
        ChatStepKind.codeAction => Icons.edit_note_rounded,
        ChatStepKind.mcpTool => Icons.extension_rounded,
        ChatStepKind.search => Icons.search_rounded,
        _ => Icons.handyman_outlined,
      };

  Future<void> _copyText(BuildContext context, String text, String label) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$label copied to clipboard'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _addResultToChatContext(BuildContext context) {
    final output = _harness.synthesizedOutput.trim();
    if (output.isEmpty) return;
    final snippet =
        'Cluster result (${_harness.currentPrompt.isNotEmpty ? _harness.currentPrompt : "Repultion Cluster"}):\n\n$output\n\n';
    widget.controller.appendToChatDraft(snippet);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Added cluster result to chat input'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  void _continueInChat(BuildContext context) {
    final output = _harness.synthesizedOutput.trim();
    if (output.isEmpty) return;
    final ctrl = widget.controller;
    final prompt =
        'Continue from this Repultion Cluster synthesis:\n\n$output\n\nNext steps: ';
    ctrl.setDraftText(ctrl.activeCascadeId, prompt);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Prepared follow-up prompt in main chat'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  Future<void> _mergeWorktree(BuildContext context, String profileId) async {
    final res = await _harness.mergeWorktreeSlice(profileId);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(res.message),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    return ListenableBuilder(
      listenable: Listenable.merge([
        ctrl.harness,
        ctrl.settingsChanges,
        ctrl.serverChanges,
      ]),
      builder: (context, _) {
        final scheme = Theme.of(context).colorScheme;
        final textTheme = Theme.of(context).textTheme;
        final accounts = _harness.availableAccounts;
        final selectedIds = _harness.selectedProfileIds;
        final selectedCount = selectedIds.length;
        final onlineCount = _harness.onlineSelectedCount;
        final hasPoolWorkers = ctrl.poolWorkerStatuses.values
            .any((s) => s.isRunning || s.isStarting);

        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. Cluster status header + auto-sleep control
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerLow,
                  borderRadius: ExpressiveShape.radius(ExpressiveShape.large),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: scheme.primaryContainer,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            Icons.memory_rounded,
                            size: 16,
                            color: scheme.onPrimaryContainer,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Repultion Cluster',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                '$onlineCount / $selectedCount selected nodes online',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: textTheme.labelSmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        PopupMenuButton<int>(
                          tooltip: 'Auto-sleep idle pool workers',
                          initialValue: _harness.autoSleepMinutes,
                          onSelected: _harness.setAutoSleepMinutes,
                          itemBuilder: (_) => const [
                            PopupMenuItem(value: 0, child: Text('Auto-sleep: Off')),
                            PopupMenuItem(
                              value: -1,
                              child: Text('Auto-sleep: Immediately after run'),
                            ),
                            PopupMenuItem(value: 5, child: Text('Auto-sleep: 5 min idle')),
                            PopupMenuItem(value: 15, child: Text('Auto-sleep: 15 min idle')),
                          ],
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.surfaceContainerHigh,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.bedtime_outlined,
                                  size: 13,
                                  color: scheme.onSurfaceVariant,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  _autoSleepLabel(_harness.autoSleepMinutes),
                                  style: textTheme.labelSmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        FilledButton.tonalIcon(
                          onPressed: selectedCount == 0 || _harness.isRunning
                              ? null
                              : _harness.powerOnSelectedNodes,
                          style: FilledButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                          ),
                          icon: const Icon(Icons.power_settings_new_rounded, size: 15),
                          label: const Text('Power On All'),
                        ),
                        if (hasPoolWorkers)
                          OutlinedButton.icon(
                            onPressed: _harness.isRunning
                                ? null
                                : _harness.powerOffAllPoolNodes,
                            style: OutlinedButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                            ),
                            icon: const Icon(Icons.stop_circle_outlined, size: 15),
                            label: const Text('Stop Workers'),
                          ),
                        if (selectedCount < accounts.length)
                          TextButton(
                            onPressed: _harness.isRunning
                                ? null
                                : _harness.selectAllProfiles,
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                            ),
                            child: Text('Select all (${accounts.length})'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 12),

              // 2. Account Compute Nodes
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Compute Nodes',
                      style: textTheme.labelMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text(
                    '${accounts.length} accounts',
                    style: textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              for (final acc in accounts) ...[
                _buildAccountNodeCard(context, acc, selectedIds.contains(acc.id)),
                const SizedBox(height: 6),
              ],

              const SizedBox(height: 8),

              // 3. Mode + Workspace Isolation + Unified Prompt Composer
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerLow,
                  borderRadius: ExpressiveShape.radius(ExpressiveShape.large),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildModeSelector(context, scheme, textTheme),
                    const SizedBox(height: 8),
                    _buildWorkspaceIsolationSelector(context, scheme, textTheme),
                    const SizedBox(height: 10),
                    if (_harness.mode != HarnessMode.customSlices) ...[
                      TextField(
                        controller: _promptCtrl,
                        enabled: !_harness.isRunning,
                        minLines: 2,
                        maxLines: 5,
                        style: textTheme.bodySmall,
                        decoration: InputDecoration(
                          hintText: _harness.mode == HarnessMode.autoSplit
                              ? 'Enter one request — Repultion splits it across $selectedCount accounts and merges the result…'
                              : 'Enter one prompt to run in parallel across all $selectedCount selected accounts…',
                          hintStyle: textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                          filled: true,
                          fillColor: scheme.surfaceContainerLowest.withValues(
                            alpha: 0.65,
                          ),
                          contentPadding: const EdgeInsets.all(10),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(
                              color: scheme.outlineVariant.withValues(alpha: 0.4),
                            ),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(
                              color: scheme.outlineVariant.withValues(alpha: 0.4),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (_harness.mode == HarnessMode.autoSplit)
                          FilterChip(
                            label: const Text('Review plan'),
                            selected: _harness.reviewPlanBeforeRun,
                            onSelected: _harness.isRunning
                                ? null
                                : _harness.setReviewPlanBeforeRun,
                            visualDensity: VisualDensity.compact,
                          ),
                        FilterChip(
                          label: const Text('Workspace'),
                          selected: _harness.includeWorkspaceContext,
                          onSelected: _harness.isRunning
                              ? null
                              : _harness.setIncludeWorkspaceContext,
                          visualDensity: VisualDensity.compact,
                        ),
                        FilterChip(
                          label: const Text('Auto-failover'),
                          selected: _harness.autoFailover,
                          onSelected: _harness.isRunning
                              ? null
                              : _harness.setAutoFailover,
                          visualDensity: VisualDensity.compact,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        if (_harness.isRunning)
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: _harness.cancelRun,
                              style: FilledButton.styleFrom(
                                backgroundColor: scheme.errorContainer,
                                foregroundColor: scheme.onErrorContainer,
                                shape: const StadiumBorder(),
                              ),
                              icon: const Icon(Icons.stop_rounded, size: 16),
                              label: const Text('Stop Cluster'),
                            ),
                          )
                        else if (_harness.phase ==
                            HarnessPhase.awaitingPlanApproval) ...[
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: _harness.approvePlanAndExecute,
                              style: FilledButton.styleFrom(
                                shape: const StadiumBorder(),
                              ),
                              icon: const Icon(Icons.play_arrow_rounded, size: 16),
                              label: Text('Launch ${_harness.slices.length} Nodes'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton(
                            onPressed: _harness.resetRun,
                            style: OutlinedButton.styleFrom(
                              shape: const StadiumBorder(),
                            ),
                            child: const Text('Cancel'),
                          ),
                        ] else ...[
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: selectedCount == 0
                                  ? null
                                  : () => _harness.startRun(_promptCtrl.text),
                              style: FilledButton.styleFrom(
                                shape: const StadiumBorder(),
                              ),
                              icon: const Icon(Icons.bolt_rounded, size: 16),
                              label: Text(
                                selectedCount > 1
                                    ? 'Run Cluster (${selectedCount}x)'
                                    : 'Run on 1 Account',
                              ),
                            ),
                          ),
                          if (_harness.slices.isNotEmpty ||
                              _harness.synthesizedOutput.isNotEmpty) ...[
                            const SizedBox(width: 6),
                            IconButton(
                              onPressed: _harness.resetRun,
                              tooltip: 'Clear run',
                              visualDensity: VisualDensity.compact,
                              icon: Icon(
                                Icons.delete_sweep_outlined,
                                size: 18,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ],
                      ],
                    ),
                  ],
                ),
              ),

              // 4. Phase progress, pre-flight notes & errors
              if (_harness.phase != HarnessPhase.idle) ...[
                const SizedBox(height: 12),
                _buildPhaseBanner(context, scheme, textTheme),
              ],

              if (_harness.preflightNotes.isNotEmpty) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: scheme.secondaryContainer.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final note in _harness.preflightNotes)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                Icons.info_outline_rounded,
                                size: 14,
                                color: scheme.onSecondaryContainer,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  note,
                                  style: textTheme.labelSmall?.copyWith(
                                    color: scheme.onSecondaryContainer,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],

              if (_harness.runError != null) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: scheme.errorContainer.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.error_outline_rounded,
                        size: 16,
                        color: scheme.onErrorContainer,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _harness.runError!,
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.onErrorContainer,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              // 5. Slices (plan review OR live parallel execution)
              if (_harness.slices.isNotEmpty) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _harness.phase == HarnessPhase.awaitingPlanApproval
                            ? 'Review Assigned Slices'
                            : 'Account Workers (${_harness.slices.length})',
                        style: textTheme.labelMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (_harness.hasActiveWorktrees && !_harness.isRunning)
                      TextButton.icon(
                        onPressed: _harness.cleanupWorktrees,
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                        ),
                        icon: const Icon(Icons.cleaning_services_outlined, size: 14),
                        label: const Text('Clean worktrees'),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                for (var i = 0; i < _harness.slices.length; i++) ...[
                  _buildSliceCard(context, i, _harness.slices[i]),
                  const SizedBox(height: 8),
                ],
              ],

              // 6. Synthesized Result + Chat Integration
              if (_harness.synthesizedOutput.isNotEmpty) ...[
                const SizedBox(height: 8),
                _buildSynthesizedResultCard(context, scheme, textTheme),
              ],

              // 7. Persistent Run History
              if (_harness.runHistory.isNotEmpty) ...[
                const SizedBox(height: 14),
                _buildHistorySection(context, scheme, textTheme),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildAccountNodeCard(
    BuildContext context,
    AccountProfile acc,
    bool selected,
  ) {
    final ctrl = widget.controller;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final isPrimary = acc.id == ctrl.activeAccount.id;
    final status = ctrl.poolWorkerStatusFor(acc.id);
    final statusColor = _workerStatusColor(status, scheme);
    final models = ctrl.models;
    final selectedModel = _harness.modelOverrideFor(acc.id);

    return AnimatedContainer(
      duration: ExpressiveMotion.durationFast,
      curve: ExpressiveMotion.emphasizedDecelerate,
      padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
      decoration: BoxDecoration(
        color: selected
            ? scheme.surfaceContainerHigh
            : scheme.surfaceContainerLow.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: selected
              ? scheme.primary.withValues(alpha: 0.45)
              : scheme.outlineVariant.withValues(alpha: 0.25),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              SizedBox(
                width: 24,
                height: 24,
                child: Checkbox(
                  value: selected,
                  onChanged: _harness.isRunning
                      ? null
                      : (_) => _harness.toggleProfileSelected(acc.id),
                  visualDensity: VisualDensity.compact,
                ),
              ),
              const SizedBox(width: 6),
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: statusColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            acc.displayTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.bodySmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (acc.isPro || acc.planName.isNotEmpty) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.secondaryContainer,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              acc.planName.toUpperCase().contains('ULTRA')
                                  ? 'ULTRA'
                                  : 'PRO',
                              style: textTheme.labelSmall?.copyWith(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: scheme.onSecondaryContainer,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    Text(
                      _workerStatusText(status, isPrimary),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.labelSmall?.copyWith(
                        fontSize: 11,
                        color: status.isError
                            ? scheme.error
                            : scheme.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              if (!isPrimary)
                IconButton(
                  onPressed: _harness.isRunning
                      ? null
                      : () {
                          if (status.isRunning || status.isStarting) {
                            _harness.powerOffNode(acc.id);
                          } else {
                            _harness.powerOnNode(acc.id);
                          }
                        },
                  tooltip: status.isRunning ? 'Stop worker' : 'Start worker',
                  visualDensity: VisualDensity.compact,
                  iconSize: 16,
                  icon: status.isStarting
                      ? SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: scheme.primary,
                          ),
                        )
                      : Icon(
                          status.isRunning
                              ? Icons.power_off_outlined
                              : Icons.play_arrow_rounded,
                          color: status.isRunning
                              ? scheme.onSurfaceVariant
                              : scheme.primary,
                        ),
                ),
            ],
          ),
          if (selected && models.isNotEmpty) ...[
            const SizedBox(height: 6),
            DropdownButtonHideUnderline(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerLowest.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: DropdownButton<String>(
                  isExpanded: true,
                  isDense: true,
                  value: models.any((m) => m.id == selectedModel)
                      ? selectedModel
                      : '',
                  style: textTheme.labelSmall?.copyWith(
                    color: scheme.onSurface,
                  ),
                  items: [
                    const DropdownMenuItem(
                      value: '',
                      child: Text(
                        'Model: Default',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    for (final m in models)
                      DropdownMenuItem(
                        value: m.id,
                        child: Text(
                          m.label,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: _harness.isRunning
                      ? null
                      : (v) => _harness.setNodeModelOverride(
                            acc.id,
                            (v == null || v.isEmpty) ? null : v,
                          ),
                ),
              ),
            ),
          ],
          if (selected && _harness.mode == HarnessMode.customSlices) ...[
            const SizedBox(height: 6),
            TextField(
              controller: _customControllerFor(acc.id),
              enabled: !_harness.isRunning,
              minLines: 1,
              maxLines: 3,
              onChanged: (v) => _harness.setCustomPrompt(acc.id, v),
              style: textTheme.bodySmall,
              decoration: InputDecoration(
                hintText: 'Assigned sub-task for ${acc.displayTitle}…',
                isDense: true,
                filled: true,
                fillColor: scheme.surfaceContainerLowest.withValues(alpha: 0.6),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildModeSelector(
    BuildContext context,
    ColorScheme scheme,
    TextTheme textTheme,
  ) {
    Widget chip(HarnessMode mode, IconData icon, String label) {
      final active = _harness.mode == mode;
      return Expanded(
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(999),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: _harness.isRunning ? null : () => _harness.setMode(mode),
            child: AnimatedContainer(
              duration: ExpressiveMotion.durationFast,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
              decoration: BoxDecoration(
                color: active ? scheme.secondaryContainer : Colors.transparent,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    icon,
                    size: 14,
                    color: active
                        ? scheme.onSecondaryContainer
                        : scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.labelSmall?.copyWith(
                        fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                        color: active
                            ? scheme.onSecondaryContainer
                            : scheme.onSurfaceVariant,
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

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        children: [
          chip(HarnessMode.autoSplit, Icons.call_split_rounded, 'Auto-Split'),
          chip(HarnessMode.customSlices, Icons.tune_rounded, 'Custom'),
          chip(HarnessMode.broadcast, Icons.dynamic_feed_rounded, 'Broadcast'),
        ],
      ),
    );
  }

  Widget _buildWorkspaceIsolationSelector(
    BuildContext context,
    ColorScheme scheme,
    TextTheme textTheme,
  ) {
    Widget option(HarnessWorkspaceMode mode, IconData icon, String label) {
      final active = _harness.workspaceMode == mode;
      return Expanded(
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: _harness.isRunning
                ? null
                : () => _harness.setWorkspaceMode(mode),
            child: AnimatedContainer(
              duration: ExpressiveMotion.durationFast,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
              decoration: BoxDecoration(
                color: active
                    ? scheme.primaryContainer.withValues(alpha: 0.65)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    icon,
                    size: 13,
                    color: active
                        ? scheme.onPrimaryContainer
                        : scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.labelSmall?.copyWith(
                        fontSize: 11,
                        fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                        color: active
                            ? scheme.onPrimaryContainer
                            : scheme.onSurfaceVariant,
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

    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          option(HarnessWorkspaceMode.readOnly, Icons.visibility_outlined, 'Read-Only'),
          option(HarnessWorkspaceMode.gitWorktree, Icons.fork_right_rounded, 'Worktrees'),
          option(HarnessWorkspaceMode.sharedWorkspace, Icons.folder_shared_outlined, 'Shared'),
        ],
      ),
    );
  }

  Widget _buildPhaseBanner(
    BuildContext context,
    ColorScheme scheme,
    TextTheme textTheme,
  ) {
    final (label, icon, showProgress) = switch (_harness.phase) {
      HarnessPhase.booting => (
        'Booting account workers in parallel…',
        Icons.power_settings_new_rounded,
        true,
      ),
      HarnessPhase.preflight => (
        'Pre-flight checking auth & quota across nodes…',
        Icons.verified_user_outlined,
        true,
      ),
      HarnessPhase.decomposing => (
        'Lead account splitting task with workspace context…',
        Icons.call_split_rounded,
        true,
      ),
      HarnessPhase.awaitingPlanApproval => (
        'Plan ready — edit slices if needed, then launch.',
        Icons.fact_check_outlined,
        false,
      ),
      HarnessPhase.running => (
        'Running ${_harness.slices.where((s) => s.status == HarnessNodeRunStatus.running || s.status == HarnessNodeRunStatus.waiting).length} / ${_harness.slices.length} accounts in parallel…',
        Icons.bolt_rounded,
        true,
      ),
      HarnessPhase.failover => (
        'Auto-failover: reassigning rate-limited slices to healthy nodes…',
        Icons.swap_horiz_rounded,
        true,
      ),
      HarnessPhase.synthesizing => (
        'Synthesizing combined result on lead account…',
        Icons.merge_type_rounded,
        true,
      ),
      HarnessPhase.completed => (
        'Cluster run complete (${_formatDuration(_harness.runStartedAt != null && _harness.runFinishedAt != null ? _harness.runFinishedAt!.difference(_harness.runStartedAt!) : null)})',
        Icons.check_circle_outline_rounded,
        false,
      ),
      HarnessPhase.cancelled => (
        'Cluster run cancelled',
        Icons.cancel_outlined,
        false,
      ),
      HarnessPhase.error => (
        'Cluster run finished with errors',
        Icons.error_outline_rounded,
        false,
      ),
      HarnessPhase.idle => ('', Icons.circle, false),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, size: 15, color: scheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  style: textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              if (_harness.phase == HarnessPhase.completed &&
                  _harness.slices.length > 1)
                TextButton(
                  onPressed: () => _harness.synthesizeNow(),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  child: const Text('Re-merge'),
                ),
            ],
          ),
          if (showProgress) ...[
            const SizedBox(height: 8),
            LinearProgressIndicator(
              minHeight: 3,
              borderRadius: BorderRadius.circular(999),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSliceCard(BuildContext context, int index, HarnessSlice slice) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final isPlanEdit = _harness.phase == HarnessPhase.awaitingPlanApproval;
    final isWaiting = slice.status == HarnessNodeRunStatus.waiting;
    final expanded = _expandedOutputs.contains(slice.profileId) ||
        slice.status == HarnessNodeRunStatus.running ||
        isWaiting;

    final (statusColor, statusIcon) = switch (slice.status) {
      HarnessNodeRunStatus.completed => (
        const Color(0xFF4CAF50),
        Icons.check_circle_rounded,
      ),
      HarnessNodeRunStatus.failed => (scheme.error, Icons.error_rounded),
      HarnessNodeRunStatus.cancelled => (
        scheme.onSurfaceVariant,
        Icons.cancel_outlined,
      ),
      HarnessNodeRunStatus.waiting => (
        const Color(0xFFE6A23C),
        Icons.pan_tool_alt_outlined,
      ),
      HarnessNodeRunStatus.running => (scheme.primary, Icons.bolt_rounded),
      _ => (scheme.onSurfaceVariant, Icons.schedule_rounded),
    };

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: isWaiting
            ? scheme.primaryContainer.withValues(alpha: 0.35)
            : scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: isWaiting
            ? Border.all(color: scheme.primary.withValues(alpha: 0.55))
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: isPlanEdit
                ? null
                : () => setState(() {
                      if (_expandedOutputs.contains(slice.profileId)) {
                        _expandedOutputs.remove(slice.profileId);
                      } else {
                        _expandedOutputs.add(slice.profileId);
                      }
                    }),
            child: Row(
              children: [
                if (slice.status == HarnessNodeRunStatus.running ||
                    slice.status == HarnessNodeRunStatus.booting)
                  SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: statusColor,
                    ),
                  )
                else
                  Icon(statusIcon, size: 15, color: statusColor),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        slice.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        '${slice.accountLabel}${slice.reassignedFrom != null ? ' (failover)' : ''}${slice.stepCount > 0 ? ' · ${slice.stepCount} steps' : ''}${slice.elapsed != null ? ' · ${_formatDuration(slice.elapsed)}' : ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (slice.cascadeId != null && slice.cascadeId!.isNotEmpty)
                  IconButton(
                    onPressed: () =>
                        widget.controller.openSplitConversation(slice.cascadeId!),
                    tooltip: 'Open worker in Split View',
                    visualDensity: VisualDensity.compact,
                    iconSize: 15,
                    icon: Icon(
                      Icons.vertical_split_outlined,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                if (slice.status == HarnessNodeRunStatus.failed &&
                    !_harness.isRunning)
                  IconButton(
                    onPressed: () => _harness.retryNode(slice.profileId),
                    tooltip: 'Retry node',
                    visualDensity: VisualDensity.compact,
                    iconSize: 16,
                    icon: Icon(Icons.refresh_rounded, color: scheme.primary),
                  ),
                if (slice.outputText.isNotEmpty)
                  IconButton(
                    onPressed: () => _copyText(
                      context,
                      slice.outputText,
                      slice.accountLabel,
                    ),
                    tooltip: 'Copy output',
                    visualDensity: VisualDensity.compact,
                    iconSize: 15,
                    icon: Icon(
                      Icons.copy_rounded,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),

          // Inline WAITING approval banner (Approve / Reject)
          if (isWaiting && slice.pendingInteractionStep != null) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.verified_user_outlined,
                        size: 15,
                        color: scheme.primary,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Waiting for approval: ${slice.pendingInteractionStep!.title.isNotEmpty ? slice.pendingInteractionStep!.title : slice.pendingInteractionStep!.kind.name}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.labelSmall?.copyWith(
                            color: scheme.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (slice.pendingInteractionStep!.text.trim().isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      slice.pendingInteractionStep!.text.trim(),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.labelSmall?.copyWith(
                        fontFamily: 'Consolas',
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () => _harness.respondToNodeInteraction(
                          slice.profileId,
                          allow: false,
                        ),
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                        ),
                        child: const Text('Deny'),
                      ),
                      const SizedBox(width: 6),
                      FilledButton(
                        onPressed: () => _harness.respondToNodeInteraction(
                          slice.profileId,
                          allow: true,
                        ),
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                        ),
                        child: const Text('Allow'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],

          // Git worktree branch & merge bar
          if (slice.worktreeBranch != null) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerLowest.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.fork_right_rounded,
                    size: 14,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      slice.worktreeBranch!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.labelSmall?.copyWith(
                        fontFamily: 'Consolas',
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  if (slice.worktreeMerged)
                    Text(
                      'Merged',
                      style: textTheme.labelSmall?.copyWith(
                        color: const Color(0xFF4CAF50),
                        fontWeight: FontWeight.w600,
                      ),
                    )
                  else if (slice.status == HarnessNodeRunStatus.completed &&
                      slice.worktreeDiffStat != null &&
                      slice.worktreeDiffStat!.isNotEmpty)
                    FilledButton.tonal(
                      onPressed: () => _mergeWorktree(context, slice.profileId),
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                      ),
                      child: const Text('Merge'),
                    ),
                ],
              ),
            ),
          ],

          // Recent tool calls / commands executed by this worker
          if (expanded && slice.recentTools.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                for (final tool in slice.recentTools)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHighest.withValues(alpha: 0.7),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _toolIcon(tool.kind),
                          size: 12,
                          color: tool.isRunning
                              ? scheme.primary
                              : scheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 4),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 160),
                          child: Text(
                            tool.subtitle.isNotEmpty
                                ? '${tool.title}: ${tool.subtitle}'
                                : tool.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.labelSmall?.copyWith(
                              fontSize: 10.5,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],

          if (isPlanEdit) ...[
            const SizedBox(height: 8),
            TextFormField(
              key: ValueKey('plan_${slice.profileId}_${slice.title}'),
              initialValue: slice.prompt,
              minLines: 2,
              maxLines: 4,
              onChanged: (v) => _harness.updatePlannedSlice(index, prompt: v),
              style: textTheme.bodySmall,
              decoration: InputDecoration(
                isDense: true,
                filled: true,
                fillColor: scheme.surfaceContainerLowest.withValues(alpha: 0.6),
                contentPadding: const EdgeInsets.all(8),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ] else if (slice.error != null) ...[
            const SizedBox(height: 6),
            Text(
              slice.error!,
              style: textTheme.labelSmall?.copyWith(color: scheme.error),
            ),
          ] else if (expanded && slice.outputText.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerLowest.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(10),
              ),
              child: AgyMarkdownView(data: slice.outputText),
            ),
          ] else if (expanded && slice.thinkingText.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              slice.thinkingText,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
                fontStyle: FontStyle.italic,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSynthesizedResultCard(
    BuildContext context,
    ColorScheme scheme,
    TextTheme textTheme,
  ) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: ExpressiveShape.radius(ExpressiveShape.large),
        border: Border.all(color: scheme.primary.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.auto_awesome_rounded, size: 16, color: scheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Synthesized Result',
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              IconButton(
                onPressed: () => _copyText(
                  context,
                  _harness.synthesizedOutput,
                  'Synthesized result',
                ),
                tooltip: 'Copy result',
                visualDensity: VisualDensity.compact,
                iconSize: 16,
                icon: Icon(Icons.copy_rounded, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              FilledButton.tonalIcon(
                onPressed: () => _continueInChat(context),
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                ),
                icon: const Icon(Icons.chat_bubble_outline_rounded, size: 14),
                label: const Text('Continue in Chat'),
              ),
              OutlinedButton.icon(
                onPressed: () => _addResultToChatContext(context),
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                ),
                icon: const Icon(Icons.add_comment_outlined, size: 14),
                label: const Text('Add to Context'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          AgyMarkdownView(data: _harness.synthesizedOutput),
        ],
      ),
    );
  }

  Widget _buildHistorySection(
    BuildContext context,
    ColorScheme scheme,
    TextTheme textTheme,
  ) {
    final history = _harness.runHistory;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => setState(() => _historyExpanded = !_historyExpanded),
            child: Row(
              children: [
                Icon(
                  Icons.history_rounded,
                  size: 15,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Recent Runs (${history.length})',
                    style: textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                if (_historyExpanded)
                  TextButton(
                    onPressed: _harness.isRunning ? null : _harness.clearRunHistory,
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    child: const Text('Clear'),
                  ),
                Icon(
                  _historyExpanded
                      ? Icons.expand_less_rounded
                      : Icons.expand_more_rounded,
                  size: 18,
                  color: scheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
          if (_historyExpanded) ...[
            const SizedBox(height: 6),
            for (final rec in history)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Material(
                  color: scheme.surfaceContainerLowest.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(10),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: _harness.isRunning
                        ? null
                        : () => _harness.loadHistoryRun(rec),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  rec.prompt.isNotEmpty
                                      ? rec.prompt
                                      : '(Custom slices)',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: textTheme.bodySmall?.copyWith(
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                Text(
                                  '${_formatTimestamp(rec.timestamp)} · ${rec.slices.length} nodes · ${rec.phase.name}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: textTheme.labelSmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 16,
                            color: scheme.onSurfaceVariant,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
