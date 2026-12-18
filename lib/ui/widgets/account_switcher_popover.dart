import 'dart:math' as math;

import 'package:kequi/kequi.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/agy_controller.dart';
import '../../core/models.dart';
import 'popover_motion.dart';

/// Bottom-of-sidebar account pill with an anchored fast account switcher popover
/// highlighting accounts with Pro/Ultra subscriptions.
class AccountSwitcherPill extends StatefulWidget {
  const AccountSwitcherPill({
    super.key,
    required this.controller,
    required this.onOpenSettings,
    this.onOpenCluster,
  });

  final AgyController controller;
  final VoidCallback onOpenSettings;
  final VoidCallback? onOpenCluster;

  @override
  State<AccountSwitcherPill> createState() => _AccountSwitcherPillState();
}

class _AccountSwitcherPillState extends State<AccountSwitcherPill> {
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
    final ctrl = widget.controller;
    final scheme = Theme.of(context).colorScheme;
    final status = ctrl.serverStatus;
    final auth = ctrl.authStatus;
    final activeAcct = ctrl.activeAccount;

    final statusDot = switch (status.state) {
      'running' => AppTheme.green(context),
      'starting' => scheme.primary,
      'error' => scheme.error,
      _ => scheme.outline,
    };

    final displayName = auth.hasValidAuth
        ? (auth.userEmail.isNotEmpty ? auth.userEmail : activeAcct.displayTitle)
        : (activeAcct.email.isNotEmpty ? activeAcct.email : 'Not signed in');
    final needsSignIn = status.isRunning &&
        ctrl.authChecked &&
        !auth.hasValidAuth &&
        !ctrl.loginInProgress;
    final badge = needsSignIn
        ? ''
        : (auth.planBadge.isNotEmpty ? auth.planBadge : activeAcct.planBadge);

    return OverlayPortal.overlayChildLayoutBuilder(
      controller: _portalCtrl,
      overlayChildBuilder: (context, layoutInfo) => PopoverFocus(
        onDismiss: _close,
        child: _buildOverlay(context, layoutInfo),
      ),
      child: Material(
        color: scheme.surfaceContainerLow,
        borderRadius: ExpressiveShape.radius(ExpressiveShape.large),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: _toggle,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
            child: Row(
              children: [
                Stack(
                  children: [
                    CircleAvatar(
                      radius: 15,
                      backgroundColor: scheme.primaryContainer,
                      child: Text(
                        _initials(displayName),
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              color: scheme.onPrimaryContainer,
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                    ),
                    Positioned(
                      right: 0,
                      bottom: 0,
                      child: Container(
                        width: 9,
                        height: 9,
                        decoration: BoxDecoration(
                          color: statusDot,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      LayoutBuilder(
                        builder: (context, constraints) => Row(
                          children: [
                            Flexible(
                              child: Text(
                                displayName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                              ),
                            ),
                            if (badge.isNotEmpty) ...[
                              const SizedBox(width: 6),
                              _planPill(
                                context,
                                badge,
                                highlight: auth.isPro || activeAcct.isPro,
                                maxWidth: math.min(84.0, constraints.maxWidth * 0.45),
                              ),
                            ],
                          ],
                        ),
                      ),
                      Text(
                        ctrl.loginInProgress
                            ? 'Waiting for browser sign-in…'
                            : (status.isRunning
                                ? (needsSignIn
                                    ? 'Not signed in · LS :${status.port}'
                                    : 'LS :${status.port}')
                                : (status.isStarting
                                    ? 'Switching profile…'
                                    : 'LS ${status.state}')),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              color: ctrl.loginInProgress
                                  ? scheme.primary
                                  : (needsSignIn
                                      ? scheme.error
                                      : scheme.onSurfaceVariant),
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.unfold_more_rounded,
                  size: 17,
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
    final ctrl = widget.controller;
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
              constraints: const BoxConstraints(
                minWidth: 268,
                maxWidth: 288,
                maxHeight: 420,
              ),
              child: Material(
                color: scheme.surfaceContainerHigh,
                elevation: 10,
                shadowColor: Colors.black.withValues(alpha: 0.36),
                borderRadius: ExpressiveShape.radius(ExpressiveShape.large),
                clipBehavior: Clip.antiAlias,
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(10, 4, 10, 6),
                        child: Row(
                          children: [
                            Text(
                              'Accounts',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                    fontWeight: FontWeight.w600,
                                  ),
                            ),
                            if (formatAccountTierSummary(ctrl.accounts)
                                case final summary when summary.isNotEmpty) ...[
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  summary,
                                  textAlign: TextAlign.end,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                        color: scheme.primary,
                                        fontWeight: FontWeight.w600,
                                      ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      Flexible(
                        child: _AccountChoices(
                          controller: ctrl,
                          onSwitchAccount: (id) {
                            _close();
                            ctrl.switchAccount(id);
                          },
                        ),
                      ),
                      const SizedBox(height: 4),
                      if (ctrl.serverStatus.isRunning &&
                          ctrl.authChecked &&
                          !ctrl.authStatus.hasValidAuth &&
                          !ctrl.loginInProgress)
                        _actionRow(
                          context,
                          icon: Icons.login_rounded,
                          label: ctrl.activeAccount.email.isNotEmpty
                              ? 'Sign in (${ctrl.activeAccount.email})'
                              : 'Sign in with Google',
                          onTap: () {
                            _close();
                            ctrl.startLogin(
                              loginHintEmail: ctrl.activeAccount.email.isNotEmpty
                                  ? ctrl.activeAccount.email
                                  : null,
                            );
                          },
                        ),
                      _actionRow(
                        context,
                        icon: Icons.person_add_outlined,
                        label: 'Add account (Pro / Google)',
                        onTap: () {
                          _close();
                          ctrl.addAccount();
                        },
                      ),
                      if (widget.onOpenCluster != null)
                        _actionRow(
                          context,
                          icon: Icons.memory_rounded,
                          label: 'Account Cluster (${ctrl.accounts.length} nodes)',
                          onTap: () {
                            _close();
                            widget.onOpenCluster!();
                          },
                        ),
                      _actionRow(
                        context,
                        icon: Icons.manage_accounts_outlined,
                        label: 'Account settings',
                        onTap: () {
                          _close();
                          widget.onOpenSettings();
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

  Widget _actionRow(
    BuildContext context, {
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7.5),
          child: Row(
            children: [
              Icon(icon, size: 16, color: scheme.onSurfaceVariant),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: scheme.onSurface,
                        fontWeight: FontWeight.w500,
                      ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

}

class _AccountChoices extends StatelessWidget {
  const _AccountChoices({
    required this.controller,
    required this.onSwitchAccount,
  });

  final AgyController controller;
  final ValueChanged<String> onSwitchAccount;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      controller.serverChanges,
      controller.settingsChanges,
    ]),
    builder: (context, _) => _buildChoices(context),
  );

  Widget _buildChoices(BuildContext context) {
    final ctrl = controller;
    final scheme = Theme.of(context).colorScheme;
    final accounts = ctrl.sortedAccounts;
    final activeId = ctrl.activeAccount.id;
    final otherPro = ctrl.proAccounts
        .where((a) => a.id != activeId)
        .firstOrNull;
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (ctrl.loginInProgress)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 13,
                      height: 13,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: scheme.primary,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Finish sign-in in browser',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                    ),
                    if (ctrl.loginUrl != null)
                      TextButton(
                        onPressed: ctrl.reopenLoginUrl,
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                        ),
                        child: const Text('Open'),
                      ),
                    IconButton(
                      tooltip: 'Cancel sign-in',
                      visualDensity: VisualDensity.compact,
                      iconSize: 15,
                      onPressed: ctrl.cancelLogin,
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
            ),
          if (!ctrl.activeAccount.isPro &&
              !ctrl.authStatus.isPro &&
              otherPro != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: FilledButton.tonalIcon(
                onPressed: () => onSwitchAccount(otherPro.id),
                style: FilledButton.styleFrom(
                  alignment: Alignment.centerLeft,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: const Icon(Icons.bolt_rounded, size: 16),
                label: Text(
                  'Switch to Pro (${otherPro.displayTitle})',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          for (final acct in accounts)
            _accountRow(
              context,
              account: acct,
              selected: acct.id == activeId,
              onTap: () => onSwitchAccount(acct.id),
            ),
        ],
      ),
    );
  }

  Widget _accountRow(
    BuildContext context, {
    required AccountProfile account,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final badge = account.planBadge;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Material(
        color: selected
            ? scheme.secondaryContainer.withValues(alpha: 0.72)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 13,
                  backgroundColor: selected
                      ? scheme.primaryContainer
                      : scheme.surfaceContainerHighest,
                  child: Text(
                    _initials(account.displayTitle),
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: selected
                          ? scheme.onPrimaryContainer
                          : scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      LayoutBuilder(
                        builder: (context, constraints) => Row(
                          children: [
                            Flexible(
                              child: Text(
                                account.displayTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(
                                      fontWeight: selected
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: selected
                                          ? scheme.onSecondaryContainer
                                          : scheme.onSurface,
                                    ),
                              ),
                            ),
                            if (badge.isNotEmpty) ...[
                              const SizedBox(width: 6),
                              _planPill(
                                context,
                                badge,
                                highlight: account.isPro,
                                maxWidth: math.min(
                                  84.0,
                                  constraints.maxWidth * 0.45,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (account.planName.isNotEmpty)
                        Text(
                          account.planName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
                                fontSize: 10.5,
                                color: scheme.onSurfaceVariant,
                              ),
                        ),
                    ],
                  ),
                ),
                if (selected) ...[
                  const SizedBox(width: 6),
                  Icon(Icons.check_rounded, size: 15, color: scheme.primary),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Widget _planPill(
  BuildContext context,
  String label, {
  required bool highlight,
  double maxWidth = 84.0,
}) {
  final scheme = Theme.of(context).colorScheme;
  return ConstrainedBox(
    constraints: BoxConstraints(maxWidth: maxWidth),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 1.5),
      decoration: BoxDecoration(
        color: highlight
            ? scheme.primaryContainer
            : scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          fontSize: 9.5,
          fontWeight: FontWeight.w700,
          color: highlight
              ? scheme.onPrimaryContainer
              : scheme.onSurfaceVariant,
        ),
      ),
    ),
  );
}

String formatAccountTierSummary(List<AccountProfile> accounts) {
  var ultra = 0;
  var pro = 0;
  var ent = 0;
  var team = 0;
  for (final a in accounts) {
    switch (a.planBadge) {
      case 'ULTRA':
        ultra++;
      case 'PRO':
        pro++;
      case 'ENT':
        ent++;
      case 'TEAM':
        team++;
    }
  }
  final parts = <String>[
    if (ultra > 0) '$ultra Ultra',
    if (pro > 0) '$pro Pro',
    if (ent > 0) '$ent Ent',
    if (team > 0) '$team Team',
  ];
  return parts.join(' · ');
}

String _initials(String src) {
  final t = src.trim();
  if (t.isEmpty) return 'A';
  final first = t.characters.firstOrNull;
  return (first == null || first.isEmpty) ? 'A' : first.toUpperCase();
}
