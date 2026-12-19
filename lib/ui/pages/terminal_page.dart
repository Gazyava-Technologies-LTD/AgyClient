import 'package:kequi/kequi.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/agy_controller.dart';
import '../theme.dart' show kCodeFontFamily;

class TerminalPage extends StatefulWidget {
  const TerminalPage({super.key, required this.controller});

  final AgyController controller;

  @override
  State<TerminalPage> createState() => _TerminalPageState();
}

class _TerminalPageState extends State<TerminalPage> {
  final TextEditingController _cmdCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();

  static final RegExp _ansiEscapeRe = RegExp(
    r'\x1B\[[0-?]*[ -/]*[@-~]|\x1B\][^\x07]*\x07',
  );

  @override
  void dispose() {
    _cmdCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _sendLine() async {
    final active = widget.controller.activeTerminal;
    if (active == null) return;
    final line = _cmdCtrl.text;
    _cmdCtrl.clear();
    await widget.controller.sendTerminalInput(active.terminalId, '$line\r\n');
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.jumpTo(_scrollCtrl.position.maxScrollExtent);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    return ListenableBuilder(
      listenable: Listenable.merge([ctrl.terminalChanges, ctrl.serverChanges]),
      builder: (context, _) => _buildTerminal(context, ctrl),
    );
  }

  Widget _buildTerminal(BuildContext context, AgyController ctrl) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final active = ctrl.activeTerminal;
    final codeStyle = theme.textTheme.bodyMedium?.copyWith(
      fontFamily: kCodeFontFamily,
      fontFamilyFallback: const ['monospace'],
      fontSize: ctrl.settings.codeFontSize,
      height: 1.4,
      color: scheme.onSurface,
    );

    return Column(
      children: [
        _buildToolbar(context, ctrl),
        Expanded(
          child: active == null
              ? Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const ExpressiveIconBadge(
                          icon: Icons.terminal_rounded,
                          size: 56,
                          iconSize: 28,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'No active terminal sessions',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.titleMedium,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Create a PTY session managed by language_server.',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : Container(
                  width: double.infinity,
                  color: scheme.surfaceContainerLowest,
                  padding: const EdgeInsets.all(14),
                  child: SingleChildScrollView(
                    controller: _scrollCtrl,
                    child: SelectableText(
                      active.output.replaceAll(_ansiEscapeRe, ''),
                      style: codeStyle,
                    ),
                  ),
                ),
        ),
        if (active != null)
          Container(
            margin: const EdgeInsets.fromLTRB(12, 4, 12, 12),
            padding: const EdgeInsetsDirectional.fromSTEB(12, 4, 4, 4),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerLow,
              borderRadius: ExpressiveShape.radius(ExpressiveShape.large),
            ),
            child: Row(
              children: [
                Text(
                  '>',
                  style: codeStyle?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: scheme.primary,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _cmdCtrl,
                    onSubmitted: (_) => _sendLine(),
                    style: codeStyle,
                    decoration: const InputDecoration(
                      hintText: 'Type command and press Enter…',
                      border: InputBorder.none,
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.tonal(
                  onPressed: _sendLine,
                  child: const Text('Run'),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildToolbar(BuildContext context, AgyController ctrl) {
    final scheme = Theme.of(context).colorScheme;
    final active = ctrl.activeTerminal;
    return ColoredBox(
      color: scheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final create = FilledButton.tonalIcon(
              onPressed: ctrl.serverStatus.isRunning
                  ? () => ctrl.createTerminal()
                  : null,
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('New terminal'),
            );
            final interrupt = active == null
                ? null
                : TextButton.icon(
                    onPressed: () => ctrl.sendTerminalInput(
                      active.terminalId,
                      '\x03',
                    ),
                    icon: const Icon(Icons.cancel_outlined, size: 16),
                    label: const Text('Ctrl+C'),
                  );
            if (ctrl.terminals.isEmpty) {
              return Align(alignment: AlignmentDirectional.centerStart, child: create);
            }

            final sessions = SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final terminal in ctrl.terminals)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 6),
                      child: InputChip(
                        selected: terminal.terminalId == active?.terminalId,
                        tooltip: terminal.title,
                        label: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 200),
                          child: Text(
                            terminal.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        onSelected: (_) => ctrl.selectTerminal(terminal.terminalId),
                        onDeleted: () => ctrl.closeTerminal(terminal.terminalId),
                      ),
                    ),
                ],
              ),
            );

            final compact = constraints.maxWidth <
                184 + MediaQuery.textScalerOf(context).scale(220);
            if (compact) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  OverflowBar(
                    spacing: 8,
                    overflowSpacing: 4,
                    alignment: MainAxisAlignment.spaceBetween,
                    children: [create, ?interrupt],
                  ),
                  const SizedBox(height: 4),
                  sessions,
                ],
              );
            }
            return Row(
              children: [
                create,
                const SizedBox(width: 12),
                Expanded(child: sessions),
                ?interrupt,
              ],
            );
          },
        ),
      ),
    );
  }
}
