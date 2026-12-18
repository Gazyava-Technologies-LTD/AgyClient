import 'package:material_ui/material_ui.dart';

import '../../core/agy_controller.dart';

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
    final scheme = Theme.of(context).colorScheme;
    final terminals = ctrl.terminals;
    final active = ctrl.activeTerminal;

    return Column(
      children: [
        Container(
          height: 52,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: scheme.surface,
            border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
          ),
          child: Row(
            children: [
              FilledButton.tonalIcon(
                onPressed: ctrl.serverStatus.isRunning ? () => ctrl.createTerminal() : null,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('New terminal'),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: terminals.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 6),
                  itemBuilder: (context, i) {
                    final t = terminals[i];
                    final selected = t.terminalId == active?.terminalId;
                    return InputChip(
                      selected: selected,
                      label: Text(t.title),
                      onSelected: (_) => ctrl.selectTerminal(t.terminalId),
                      onDeleted: () => ctrl.closeTerminal(t.terminalId),
                    );
                  },
                ),
              ),
              if (active != null)
                TextButton.icon(
                  onPressed: () => ctrl.sendTerminalInput(active.terminalId, '\x03'),
                  icon: const Icon(Icons.cancel_outlined, size: 16),
                  label: const Text('Ctrl+C'),
                ),
            ],
          ),
        ),
        Expanded(
          child: active == null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.terminal_rounded, size: 36, color: scheme.onSurfaceVariant),
                      const SizedBox(height: 10),
                      Text(
                        'No active terminal sessions',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Create a PTY session managed by language_server.',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                      ),
                    ],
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
                      style: TextStyle(
                        fontFamily: 'Consolas',
                        fontSize: ctrl.settings.codeFontSize,
                        height: 1.4,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                ),
        ),
        if (active != null)
          Container(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
            decoration: BoxDecoration(
              color: scheme.surface,
              border: Border(top: BorderSide(color: scheme.outlineVariant)),
            ),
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
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _cmdCtrl,
                    onSubmitted: (_) => _sendLine(),
                    style: TextStyle(
                      fontFamily: 'Consolas',
                      fontSize: ctrl.settings.codeFontSize,
                    ),
                    decoration: const InputDecoration(
                      hintText: 'Type command and press Enter…',
                      border: InputBorder.none,
                      isDense: true,
                    ),
                  ),
                ),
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
}
