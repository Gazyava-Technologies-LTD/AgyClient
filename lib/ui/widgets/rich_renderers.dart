import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:kequi/kequi.dart';
import 'package:material_ui/material_ui.dart';

import '../theme.dart' show kCodeFontFamily;

// =============================================================================
// 1. Native Graphical LaTeX Math Renderer (Widget-tree AST, zero WebView)
// =============================================================================

const Map<String, String> _kLatexSymbols = {
  'alpha': 'α',
  'beta': 'β',
  'gamma': 'γ',
  'delta': 'δ',
  'epsilon': 'ε',
  'varepsilon': 'ε',
  'zeta': 'ζ',
  'eta': 'η',
  'theta': 'θ',
  'vartheta': 'ϑ',
  'iota': 'ι',
  'kappa': 'κ',
  'lambda': 'λ',
  'mu': 'μ',
  'nu': 'ν',
  'xi': 'ξ',
  'pi': 'π',
  'rho': 'ρ',
  'sigma': 'σ',
  'tau': 'τ',
  'upsilon': 'υ',
  'phi': 'φ',
  'varphi': 'ϕ',
  'chi': 'χ',
  'psi': 'ψ',
  'omega': 'ω',
  'Gamma': 'Γ',
  'Delta': 'Δ',
  'Theta': 'Θ',
  'Lambda': 'Λ',
  'Xi': 'Ξ',
  'Pi': 'Π',
  'Sigma': 'Σ',
  'Phi': 'Φ',
  'Psi': 'Ψ',
  'Omega': 'Ω',
  'infty': '∞',
  'partial': '∂',
  'nabla': '∇',
  'pm': '±',
  'mp': '∓',
  'times': '×',
  'cdot': '·',
  'div': '÷',
  'leq': '≤',
  'le': '≤',
  'geq': '≥',
  'ge': '≥',
  'neq': '≠',
  'ne': '≠',
  'approx': '≈',
  'equiv': '≡',
  'sim': '∼',
  'propto': '∝',
  'in': '∈',
  'notin': '∉',
  'subset': '⊂',
  'subseteq': '⊆',
  'supset': '⊃',
  'supseteq': '⊇',
  'cup': '∪',
  'cap': '∩',
  'emptyset': '∅',
  'forall': '∀',
  'exists': '∃',
  'neg': '¬',
  'land': '∧',
  'lor': '∨',
  'rightarrow': '→',
  'to': '→',
  'leftarrow': '←',
  'leftrightarrow': '↔',
  'Rightarrow': '⇒',
  'Leftarrow': '⇐',
  'Leftrightarrow': '⇔',
  'mapsto': '↦',
  'dots': '…',
  'ldots': '…',
  'cdots': '⋯',
  'mathbb{R}': 'ℝ',
  'mathbb{N}': 'ℕ',
  'mathbb{Z}': 'ℤ',
  'mathbb{C}': 'ℂ',
  'mathbb{Q}': 'ℚ',
};

const Map<String, String> _kBigOperators = {
  'sum': '∑',
  'prod': '∏',
  'int': '∫',
  'iint': '∬',
  'oint': '∮',
  'bigcup': '⋃',
  'bigcap': '⋂',
  'lim': 'lim',
};

sealed class LatexNode {
  const LatexNode();
}

class LatexSeq extends LatexNode {
  const LatexSeq(this.children);
  final List<LatexNode> children;
}

class LatexText extends LatexNode {
  const LatexText(this.text, {this.italic = false, this.bold = false});
  final String text;
  final bool italic;
  final bool bold;
}

class LatexFrac extends LatexNode {
  const LatexFrac(this.numerator, this.denominator);
  final LatexNode numerator;
  final LatexNode denominator;
}

class LatexSqrt extends LatexNode {
  const LatexSqrt(this.radicand, {this.index});
  final LatexNode radicand;
  final LatexNode? index;
}

class LatexScript extends LatexNode {
  const LatexScript(this.base, {this.sup, this.sub});
  final LatexNode base;
  final LatexNode? sup;
  final LatexNode? sub;
}

class LatexBigOp extends LatexNode {
  const LatexBigOp(this.symbol, {this.lower, this.upper});
  final String symbol;
  final LatexNode? lower;
  final LatexNode? upper;
}

class LatexMatrix extends LatexNode {
  const LatexMatrix(this.rows, {this.leftDelim = '(', this.rightDelim = ')'});
  final List<List<LatexNode>> rows;
  final String leftDelim;
  final String rightDelim;
}

/// Parses a LaTeX math expression into a renderable [LatexNode] tree.
LatexNode parseLatexExpression(String input) {
  final p = _LatexParser(input.trim());
  return p.parseSequence();
}

class _LatexParser {
  _LatexParser(this.src);
  final String src;
  int pos = 0;

  bool get eof => pos >= src.length;
  String get peek => eof ? '' : src[pos];

  void skipSpaces() {
    while (!eof && (src[pos] == ' ' || src[pos] == '\t' || src[pos] == '\n' || src[pos] == '\r')) {
      pos++;
    }
  }

  LatexNode parseSequence({String? stopChar, String? stopCmd}) {
    final nodes = <LatexNode>[];
    while (!eof) {
      skipSpaces();
      if (eof) break;
      if (stopChar != null && peek == stopChar) {
        pos++;
        break;
      }
      if (stopCmd != null && src.startsWith(stopCmd, pos)) {
        break;
      }
      final atom = _parseAtom();
      if (atom == null) break;

      // Attach optional superscript/subscript (^ and _).
      LatexNode? sup;
      LatexNode? sub;
      while (!eof) {
        skipSpaces();
        if (eof) break;
        if (peek == '^' && sup == null) {
          pos++;
          sup = _parseGroupOrSingle();
        } else if (peek == '_' && sub == null) {
          pos++;
          sub = _parseGroupOrSingle();
        } else {
          break;
        }
      }

      if (atom is LatexBigOp && (sup != null || sub != null)) {
        nodes.add(LatexBigOp(atom.symbol, lower: sub, upper: sup));
      } else if (sup != null || sub != null) {
        nodes.add(LatexScript(atom, sup: sup, sub: sub));
      } else {
        nodes.add(atom);
      }
    }
    if (nodes.length == 1) return nodes.first;
    return LatexSeq(nodes);
  }

  LatexNode _parseGroupOrSingle() {
    skipSpaces();
    if (eof) return const LatexText('');
    if (peek == '{') {
      pos++;
      return parseSequence(stopChar: '}');
    }
    return _parseAtom() ?? const LatexText('');
  }

  String _readCommandName() {
    final start = pos;
    while (!eof && RegExp(r'[A-Za-z]').hasMatch(src[pos])) {
      pos++;
    }
    if (pos == start && !eof) {
      pos++;
    }
    return src.substring(start, pos);
  }

  LatexNode? _parseAtom() {
    skipSpaces();
    if (eof) return null;
    final ch = peek;

    if (ch == '{') {
      pos++;
      return parseSequence(stopChar: '}');
    }

    if (ch == '}') {
      return null;
    }

    if (ch == r'\') {
      pos++;
      if (eof) return const LatexText(r'\');
      final cmd = _readCommandName();

      if (cmd == 'frac' || cmd == 'dfrac' || cmd == 'tfrac') {
        final num = _parseGroupOrSingle();
        final den = _parseGroupOrSingle();
        return LatexFrac(num, den);
      }

      if (cmd == 'sqrt') {
        skipSpaces();
        LatexNode? idx;
        if (!eof && peek == '[') {
          pos++;
          idx = parseSequence(stopChar: ']');
        }
        final rad = _parseGroupOrSingle();
        return LatexSqrt(rad, index: idx);
      }

      if (cmd == 'begin') {
        skipSpaces();
        final env = _readBraceText();
        return _parseEnvironment(env);
      }

      if (cmd == 'left' || cmd == 'right') {
        skipSpaces();
        if (!eof) {
          final d = src[pos++];
          if (d == '.') return const LatexText('');
          if (d == r'\' && !eof) {
            final sym = _readCommandName();
            if (sym == '{' || sym == '}') return LatexText(sym);
            return LatexText(_kLatexSymbols[sym] ?? sym);
          }
          return LatexText(d);
        }
        return const LatexText('');
      }

      if (cmd == 'text' || cmd == 'mathrm' || cmd == 'operatorname') {
        final inner = _readBraceText();
        return LatexText(inner);
      }

      if (cmd == 'mathbf' || cmd == 'boldsymbol') {
        final inner = _readBraceText();
        return LatexText(inner, bold: true);
      }

      if (cmd == 'mathbb') {
        final inner = _readBraceText();
        return LatexText(_kLatexSymbols['mathbb{$inner}'] ?? inner, bold: true);
      }

      if (cmd == ',' || cmd == ';' || cmd == ':' || cmd == 'quad' || cmd == 'qquad') {
        return LatexText(cmd == 'quad' || cmd == 'qquad' ? '  ' : ' ');
      }

      if (_kBigOperators.containsKey(cmd)) {
        return LatexBigOp(_kBigOperators[cmd]!);
      }

      if (_kLatexSymbols.containsKey(cmd)) {
        return LatexText(_kLatexSymbols[cmd]!);
      }

      if (cmd == '{' || cmd == '}' || cmd == '%' || cmd == '_') {
        return LatexText(cmd);
      }

      return LatexText(cmd);
    }

    // Numbers or identifiers or operators
    if (RegExp(r'[A-Za-z]').hasMatch(ch)) {
      pos++;
      return LatexText(ch, italic: true);
    }
    if (RegExp(r'[0-9.]').hasMatch(ch)) {
      final start = pos;
      while (!eof && RegExp(r'[0-9.]').hasMatch(src[pos])) {
        pos++;
      }
      return LatexText(src.substring(start, pos));
    }

    pos++;
    if (ch == '+' || ch == '-' || ch == '=' || ch == '<' || ch == '>') {
      return LatexText(' $ch ');
    }
    return LatexText(ch);
  }

  String _readBraceText() {
    skipSpaces();
    if (eof) return '';
    if (peek != '{') return src[pos++];
    pos++;
    var depth = 1;
    final start = pos;
    while (!eof && depth > 0) {
      if (src[pos] == '{') depth++;
      if (src[pos] == '}') depth--;
      pos++;
    }
    final end = depth == 0 ? pos - 1 : pos;
    return src.substring(start, end);
  }

  LatexNode _parseEnvironment(String env) {
    final endTag = '\\end{$env}';
    final endIdx = src.indexOf(endTag, pos);
    final body = endIdx >= 0 ? src.substring(pos, endIdx) : src.substring(pos);
    pos = endIdx >= 0 ? endIdx + endTag.length : src.length;

    final rawRows = body
        .split(r'\\')
        .map((r) => r.trim())
        .where((r) => r.isNotEmpty)
        .toList();
    final rows = <List<LatexNode>>[
      for (final r in rawRows)
        [
          for (final cell in r.split('&')) parseLatexExpression(cell.trim()),
        ],
    ];

    final (left, right) = switch (env) {
      'bmatrix' => ('[', ']'),
      'Bmatrix' => ('{', '}'),
      'vmatrix' => ('|', '|'),
      'Vmatrix' => ('‖', '‖'),
      'matrix' || 'aligned' || 'align' || 'cases' => ('', ''),
      _ => ('(', ')'),
    };
    return LatexMatrix(rows, leftDelim: left, rightDelim: right);
  }
}

/// Renders a LaTeX display math block natively using Flutter widgets.
class NativeLatexMathView extends StatefulWidget {
  const NativeLatexMathView({
    super.key,
    required this.source,
    this.fontSize = 15,
  });

  final String source;
  final double fontSize;

  @override
  State<NativeLatexMathView> createState() => _NativeLatexMathViewState();
}

class _NativeLatexMathViewState extends State<NativeLatexMathView> {
  bool _showSource = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ast = parseLatexExpression(widget.source);

    return Material(
      color: scheme.surfaceContainerLow,
      borderRadius: ExpressiveShape.radius(ExpressiveShape.medium),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 8, 0),
            child: Row(
              children: [
                Text(
                  'Math',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                ),
                const Spacer(),
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => setState(() => _showSource = !_showSource),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    child: Text(
                      _showSource ? 'Rendered' : 'LaTeX',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: scheme.primary,
                          ),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => Clipboard.setData(ClipboardData(text: widget.source)),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(
                      Icons.copy_rounded,
                      size: 13,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (_showSource)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
              child: SelectableText(
                widget.source,
                style: TextStyle(
                  fontFamily: kCodeFontFamily,
                  fontSize: widget.fontSize - 2,
                  color: scheme.onSurface,
                ),
              ),
            )
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
              child: _LatexNodeView(ast, widget.fontSize),
            ),
        ],
      ),
    );
  }

}

// =============================================================================
// 2. Native Graphical Mermaid Canvas Renderer (CustomPainter, zero WebView)
// =============================================================================

enum MermaidDiagramKind { flowchart, sequence, state }

enum MermaidNodeShape { rect, rounded, diamond, circle, startEnd }

class MermaidNode {
  const MermaidNode({
    required this.id,
    required this.label,
    this.shape = MermaidNodeShape.rounded,
  });

  final String id;
  final String label;
  final MermaidNodeShape shape;
}

class MermaidEdge {
  const MermaidEdge({
    required this.from,
    required this.to,
    this.label = '',
    this.dashed = false,
    this.thick = false,
  });

  final String from;
  final String to;
  final String label;
  final bool dashed;
  final bool thick;
}

class MermaidGraph {
  const MermaidGraph({
    required this.kind,
    required this.horizontal,
    required this.nodes,
    required this.edges,
  });

  final MermaidDiagramKind kind;
  final bool horizontal;
  final List<MermaidNode> nodes;
  final List<MermaidEdge> edges;

  bool get isRenderable => nodes.isNotEmpty && edges.isNotEmpty;
}

/// Parses Mermaid flowchart/graph, sequenceDiagram, or stateDiagram source
/// into a [MermaidGraph] suitable for Canvas layout and painting.
MermaidGraph parseMermaidDiagram(String source) {
  final lines = const LineSplitter().convert(source);
  var kind = MermaidDiagramKind.flowchart;
  var horizontal = false;

  for (final raw in lines) {
    final l = raw.trim();
    if (l.isEmpty || l.startsWith('%%')) continue;
    if (l.startsWith('sequenceDiagram')) {
      kind = MermaidDiagramKind.sequence;
      break;
    }
    if (l.startsWith('stateDiagram')) {
      kind = MermaidDiagramKind.state;
      break;
    }
    if (l.startsWith('graph ') || l.startsWith('flowchart ')) {
      kind = MermaidDiagramKind.flowchart;
      final upper = l.toUpperCase();
      horizontal = upper.contains(' LR') || upper.contains(' RL');
      break;
    }
  }

  final nodeMap = <String, MermaidNode>{};
  final edges = <MermaidEdge>[];

  void ensureNode(String id, [String? label, MermaidNodeShape? shape]) {
    final cleanId = id.trim();
    if (cleanId.isEmpty) return;
    final cleanLabel =
        (label ?? '').trim().replaceAll('"', '').replaceAll("'", '');
    final existing = nodeMap[cleanId];
    if (existing == null) {
      nodeMap[cleanId] = MermaidNode(
        id: cleanId,
        label: cleanLabel.isNotEmpty ? cleanLabel : cleanId,
        shape: shape ??
            (cleanId == '[*]'
                ? MermaidNodeShape.startEnd
                : MermaidNodeShape.rounded),
      );
    } else if (cleanLabel.isNotEmpty && existing.label == existing.id) {
      nodeMap[cleanId] = MermaidNode(
        id: cleanId,
        label: cleanLabel,
        shape: shape ?? existing.shape,
      );
    }
  }

  if (kind == MermaidDiagramKind.sequence) {
    final partRe = RegExp(r'^(?:participant|actor)\s+([A-Za-z0-9_]+)(?:\s+as\s+(.+))?$');
    final msgRe = RegExp(r'^([A-Za-z0-9_]+)\s*(--?>>?|--?>|->)\s*([A-Za-z0-9_]+)\s*:\s*(.*)$');
    for (final raw in lines) {
      final line = raw.trim();
      if (line.isEmpty || line.startsWith('%%') || line.startsWith('sequenceDiagram')) {
        continue;
      }
      final pm = partRe.firstMatch(line);
      if (pm != null) {
        ensureNode(pm.group(1)!, pm.group(2), MermaidNodeShape.rect);
        continue;
      }
      final mm = msgRe.firstMatch(line);
      if (mm != null) {
        final from = mm.group(1)!;
        final arrow = mm.group(2)!;
        final to = mm.group(3)!;
        final label = (mm.group(4) ?? '').trim();
        ensureNode(from, null, MermaidNodeShape.rect);
        ensureNode(to, null, MermaidNodeShape.rect);
        edges.add(MermaidEdge(
          from: from,
          to: to,
          label: label,
          dashed: arrow.startsWith('--'),
        ));
      }
    }
    return MermaidGraph(
      kind: kind,
      horizontal: true,
      nodes: nodeMap.values.toList(),
      edges: edges,
    );
  }

  if (kind == MermaidDiagramKind.state) {
    final stateRe = RegExp(r'^(\[\*\]|[A-Za-z0-9_]+)\s*-->\s*(\[\*\]|[A-Za-z0-9_]+)(?:\s*:\s*(.*))?$');
    for (final raw in lines) {
      final line = raw.trim();
      if (line.isEmpty || line.startsWith('%%') || line.startsWith('stateDiagram')) {
        continue;
      }
      final sm = stateRe.firstMatch(line);
      if (sm != null) {
        final from = sm.group(1)!;
        final to = sm.group(2)!;
        final label = (sm.group(3) ?? '').trim();
        ensureNode(from, from == '[*]' ? 'Start' : from);
        ensureNode(to, to == '[*]' ? 'End' : to);
        edges.add(MermaidEdge(from: from, to: to, label: label));
      }
    }
    return MermaidGraph(
      kind: kind,
      horizontal: false,
      nodes: nodeMap.values.toList(),
      edges: edges,
    );
  }

  // Flowchart / Graph parser
  final edgeRe = RegExp(
    r'([A-Za-z0-9_]+)(?:\s*(\(\(|\(\[|\[|\(|\{)([^\]\)\}]+)(?:\)\)|\]\)|\]|\)|\}))?\s*(--+>|==+>|-\.+->|-->)\s*(?:\|([^|]+)\|\s*)?([A-Za-z0-9_]+)(?:\s*(\(\(|\(\[|\[|\(|\{)([^\]\)\}]+)(?:\)\)|\]\)|\]|\)|\}))?',
  );

  MermaidNodeShape shapeFromOpen(String? open) => switch (open) {
        '{' => MermaidNodeShape.diamond,
        '((' => MermaidNodeShape.circle,
        '[' => MermaidNodeShape.rect,
        _ => MermaidNodeShape.rounded,
      };

  for (final raw in lines) {
    final line = raw.trim();
    if (line.isEmpty ||
        line.startsWith('%%') ||
        line.startsWith('graph ') ||
        line.startsWith('flowchart ') ||
        line.startsWith('subgraph ') ||
        line == 'end' ||
        line.startsWith('style ') ||
        line.startsWith('classDef ')) {
      continue;
    }
    final m = edgeRe.firstMatch(line);
    if (m != null) {
      final from = m.group(1)!;
      final fromOpen = m.group(2);
      final fromLabel = m.group(3);
      final arrow = m.group(4)!;
      final edgeLabel = (m.group(5) ?? '').trim();
      final to = m.group(6)!;
      final toOpen = m.group(7);
      final toLabel = m.group(8);

      ensureNode(from, fromLabel, shapeFromOpen(fromOpen));
      ensureNode(to, toLabel, shapeFromOpen(toOpen));
      edges.add(MermaidEdge(
        from: from,
        to: to,
        label: edgeLabel,
        dashed: arrow.contains('.'),
        thick: arrow.contains('='),
      ));
    }
  }

  return MermaidGraph(
    kind: kind,
    horizontal: horizontal,
    nodes: nodeMap.values.toList(),
    edges: edges,
  );
}

class NativeMermaidCanvas extends StatelessWidget {
  const NativeMermaidCanvas({
    super.key,
    required this.graph,
  });

  final MermaidGraph graph;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final layout = _computeLayout(graph);

    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 420),
      child: InteractiveViewer(
        constrained: false,
        boundaryMargin: const EdgeInsets.all(24),
        minScale: 0.6,
        maxScale: 2.2,
        child: CustomPaint(
          size: layout.canvasSize,
          painter: _MermaidPainter(
            graph: graph,
            layout: layout,
            scheme: scheme,
          ),
        ),
      ),
    );
  }
}

class _MermaidLayout {
  const _MermaidLayout({
    required this.canvasSize,
    required this.nodeRects,
  });

  final Size canvasSize;
  final Map<String, Rect> nodeRects;
}

_MermaidLayout _computeLayout(MermaidGraph graph) {
  const pad = 24.0;
  if (graph.kind == MermaidDiagramKind.sequence) {
    const colW = 148.0;
    const boxW = 112.0;
    const boxH = 34.0;
    const rowH = 44.0;
    final rects = <String, Rect>{};
    for (var i = 0; i < graph.nodes.length; i++) {
      final cx = pad + i * colW + colW / 2;
      rects[graph.nodes[i].id] = Rect.fromCenter(
        center: Offset(cx, pad + boxH / 2),
        width: boxW,
        height: boxH,
      );
    }
    final width = math.max(260.0, pad * 2 + graph.nodes.length * colW);
    final height = math.max(
      140.0,
      pad * 2 + boxH + 24 + graph.edges.length * rowH + 24,
    );
    return _MermaidLayout(canvasSize: Size(width, height), nodeRects: rects);
  }

  // BFS topological layering for flowchart / stateDiagram.
  final inDegree = <String, int>{for (final n in graph.nodes) n.id: 0};
  final adj = <String, List<String>>{for (final n in graph.nodes) n.id: []};
  for (final e in graph.edges) {
    adj[e.from]?.add(e.to);
    inDegree[e.to] = (inDegree[e.to] ?? 0) + 1;
  }

  final layer = <String, int>{};
  final queue = <String>[
    for (final n in graph.nodes)
      if ((inDegree[n.id] ?? 0) == 0) n.id,
  ];
  if (queue.isEmpty && graph.nodes.isNotEmpty) {
    queue.add(graph.nodes.first.id);
  }
  for (final id in queue) {
    layer[id] = 0;
  }
  var head = 0;
  while (head < queue.length) {
    final cur = queue[head++];
    final curL = layer[cur] ?? 0;
    for (final next in adj[cur] ?? const <String>[]) {
      final candidate = curL + 1;
      if (!layer.containsKey(next)) {
        layer[next] = candidate;
        queue.add(next);
      } else if (candidate > layer[next]! && candidate < graph.nodes.length) {
        layer[next] = candidate;
      }
    }
  }
  for (final n in graph.nodes) {
    layer.putIfAbsent(n.id, () => 0);
  }

  final byLayer = <int, List<MermaidNode>>{};
  for (final n in graph.nodes) {
    byLayer.putIfAbsent(layer[n.id] ?? 0, () => []).add(n);
  }
  final sortedLayers = byLayer.keys.toList()..sort();

  const nodeW = 148.0;
  const nodeH = 44.0;
  const gapMain = 56.0;
  const gapCross = 28.0;

  final rects = <String, Rect>{};
  var maxW = 0.0;
  var maxH = 0.0;

  if (graph.horizontal) {
    for (var li = 0; li < sortedLayers.length; li++) {
      final group = byLayer[sortedLayers[li]]!;
      final x = pad + li * (nodeW + gapMain);
      for (var gi = 0; gi < group.length; gi++) {
        final n = group[gi];
        final w = n.shape == MermaidNodeShape.startEnd ? 28.0 : nodeW;
        final h = n.shape == MermaidNodeShape.startEnd ? 28.0 : nodeH;
        final y = pad + gi * (nodeH + gapCross) + (nodeH - h) / 2;
        rects[n.id] = Rect.fromLTWH(x, y, w, h);
        maxW = math.max(maxW, x + w + pad);
        maxH = math.max(maxH, y + h + pad);
      }
    }
  } else {
    for (var li = 0; li < sortedLayers.length; li++) {
      final group = byLayer[sortedLayers[li]]!;
      final y = pad + li * (nodeH + gapMain);
      for (var gi = 0; gi < group.length; gi++) {
        final n = group[gi];
        final w = n.shape == MermaidNodeShape.startEnd ? 28.0 : nodeW;
        final h = n.shape == MermaidNodeShape.startEnd ? 28.0 : nodeH;
        final x = pad + gi * (nodeW + gapCross) + (nodeW - w) / 2;
        rects[n.id] = Rect.fromLTWH(x, y, w, h);
        maxW = math.max(maxW, x + w + pad);
        maxH = math.max(maxH, y + h + pad);
      }
    }
  }

  return _MermaidLayout(
    canvasSize: Size(math.max(240.0, maxW), math.max(120.0, maxH)),
    nodeRects: rects,
  );
}

class _MermaidPainter extends CustomPainter {
  const _MermaidPainter({
    required this.graph,
    required this.layout,
    required this.scheme,
  });

  final MermaidGraph graph;
  final _MermaidLayout layout;
  final ColorScheme scheme;

  @override
  void paint(Canvas canvas, Size size) {
    if (graph.kind == MermaidDiagramKind.sequence) {
      _paintSequence(canvas, size);
      return;
    }

    // 1. Paint edges first (under nodes)
    for (final edge in graph.edges) {
      final fromRect = layout.nodeRects[edge.from];
      final toRect = layout.nodeRects[edge.to];
      if (fromRect == null || toRect == null) continue;
      _paintFlowEdge(canvas, fromRect, toRect, edge);
    }

    // 2. Paint nodes
    for (final node in graph.nodes) {
      final rect = layout.nodeRects[node.id];
      if (rect == null) continue;
      _paintNode(canvas, rect, node);
    }
  }

  void _paintSequence(Canvas canvas, Size size) {
    final lifelinePaint = Paint()
      ..color = scheme.outlineVariant.withValues(alpha: 0.6)
      ..strokeWidth = 1.2;
    final bottomY = size.height - 16;

    for (final node in graph.nodes) {
      final rect = layout.nodeRects[node.id]!;
      _drawDashedLine(
        canvas,
        Offset(rect.center.dx, rect.bottom),
        Offset(rect.center.dx, bottomY),
        lifelinePaint,
      );
      _paintNode(canvas, rect, node);
    }

    const rowH = 44.0;
    final startY = (layout.nodeRects.values.firstOrNull?.bottom ?? 56) + 28;
    final linePaint = Paint()
      ..color = scheme.primary
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;

    for (var i = 0; i < graph.edges.length; i++) {
      final e = graph.edges[i];
      final fromRect = layout.nodeRects[e.from];
      final toRect = layout.nodeRects[e.to];
      if (fromRect == null || toRect == null) continue;
      final y = startY + i * rowH;
      final p1 = Offset(fromRect.center.dx, y);
      final p2 = Offset(toRect.center.dx, y);
      if (e.dashed) {
        _drawDashedLine(canvas, p1, p2, linePaint);
      } else {
        canvas.drawLine(p1, p2, linePaint);
      }
      _drawArrowHead(canvas, p1, p2, scheme.primary);
      if (e.label.isNotEmpty) {
        _drawLabelPill(
          canvas,
          Offset((p1.dx + p2.dx) / 2, y - 12),
          e.label,
        );
      }
    }
  }

  void _paintFlowEdge(Canvas canvas, Rect from, Rect to, MermaidEdge edge) {
    final paint = Paint()
      ..color = scheme.outline.withValues(alpha: 0.85)
      ..strokeWidth = edge.thick ? 2.4 : 1.5
      ..style = PaintingStyle.stroke;

    final Offset start;
    final Offset end;
    if (graph.horizontal) {
      if (to.center.dx >= from.center.dx) {
        start = Offset(from.right, from.center.dy);
        end = Offset(to.left, to.center.dy);
      } else {
        start = Offset(from.left, from.center.dy);
        end = Offset(to.right, to.center.dy);
      }
    } else {
      if (to.center.dy >= from.center.dy) {
        start = Offset(from.center.dx, from.bottom);
        end = Offset(to.center.dx, to.top);
      } else {
        start = Offset(from.center.dx, from.top);
        end = Offset(to.center.dx, to.bottom);
      }
    }

    final path = Path()..moveTo(start.dx, start.dy);
    final midX = (start.dx + end.dx) / 2;
    final midY = (start.dy + end.dy) / 2;
    if (graph.horizontal) {
      path.cubicTo(midX, start.dy, midX, end.dy, end.dx, end.dy);
    } else {
      path.cubicTo(start.dx, midY, end.dx, midY, end.dx, end.dy);
    }

    if (edge.dashed) {
      _drawDashedLine(canvas, start, end, paint);
    } else {
      canvas.drawPath(path, paint);
    }

    final tangentFrom = graph.horizontal
        ? Offset(midX, end.dy)
        : Offset(end.dx, midY);
    _drawArrowHead(canvas, tangentFrom, end, paint.color);

    if (edge.label.isNotEmpty) {
      _drawLabelPill(canvas, Offset(midX, midY), edge.label);
    }
  }

  void _paintNode(Canvas canvas, Rect rect, MermaidNode node) {
    final fill = Paint()
      ..color = scheme.surfaceContainerHigh
      ..style = PaintingStyle.fill;
    final border = Paint()
      ..color = scheme.primary.withValues(alpha: 0.65)
      ..strokeWidth = 1.4
      ..style = PaintingStyle.stroke;

    switch (node.shape) {
      case MermaidNodeShape.startEnd:
        final r = math.min(rect.width, rect.height) / 2;
        canvas.drawCircle(
          rect.center,
          r,
          Paint()..color = scheme.primary,
        );
        return;
      case MermaidNodeShape.diamond:
        final path = Path()
          ..moveTo(rect.center.dx, rect.top)
          ..lineTo(rect.right, rect.center.dy)
          ..lineTo(rect.center.dx, rect.bottom)
          ..lineTo(rect.left, rect.center.dy)
          ..close();
        canvas.drawPath(path, fill);
        canvas.drawPath(path, border);
      case MermaidNodeShape.circle:
        final r = math.min(rect.width, rect.height) / 2;
        canvas.drawCircle(rect.center, r, fill);
        canvas.drawCircle(rect.center, r, border);
      case MermaidNodeShape.rect:
        final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(4));
        canvas.drawRRect(rrect, fill);
        canvas.drawRRect(rrect, border);
      case MermaidNodeShape.rounded:
        final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(12));
        canvas.drawRRect(rrect, fill);
        canvas.drawRRect(rrect, border);
    }

    final tp = TextPainter(
      text: TextSpan(
        text: node.label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: scheme.onSurface,
        ),
      ),
      textAlign: TextAlign.center,
      maxLines: 2,
      ellipsis: '…',
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: rect.width - 14);
    tp.paint(
      canvas,
      Offset(
        rect.center.dx - tp.width / 2,
        rect.center.dy - tp.height / 2,
      ),
    );
  }

  void _drawArrowHead(Canvas canvas, Offset from, Offset to, Color color) {
    final angle = math.atan2(to.dy - from.dy, to.dx - from.dx);
    const arrowLen = 8.0;
    const arrowSpread = 0.45;
    final p1 = Offset(
      to.dx - arrowLen * math.cos(angle - arrowSpread),
      to.dy - arrowLen * math.sin(angle - arrowSpread),
    );
    final p2 = Offset(
      to.dx - arrowLen * math.cos(angle + arrowSpread),
      to.dy - arrowLen * math.sin(angle + arrowSpread),
    );
    final path = Path()
      ..moveTo(to.dx, to.dy)
      ..lineTo(p1.dx, p1.dy)
      ..lineTo(p2.dx, p2.dy)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  void _drawDashedLine(Canvas canvas, Offset p1, Offset p2, Paint paint) {
    final dist = (p2 - p1).distance;
    if (dist <= 0) return;
    const dash = 5.0;
    const gap = 4.0;
    final dx = (p2.dx - p1.dx) / dist;
    final dy = (p2.dy - p1.dy) / dist;
    var cur = 0.0;
    while (cur < dist) {
      final end = math.min(cur + dash, dist);
      canvas.drawLine(
        Offset(p1.dx + dx * cur, p1.dy + dy * cur),
        Offset(p1.dx + dx * end, p1.dy + dy * end),
        paint,
      );
      cur += dash + gap;
    }
  }

  void _drawLabelPill(Canvas canvas, Offset center, String text) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w500,
          color: scheme.primary,
        ),
      ),
      maxLines: 1,
      ellipsis: '…',
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: 140);
    final rect = Rect.fromCenter(
      center: center,
      width: tp.width + 10,
      height: tp.height + 4,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(6)),
      Paint()..color = scheme.surfaceContainerLowest.withValues(alpha: 0.92),
    );
    tp.paint(canvas, Offset(center.dx - tp.width / 2, center.dy - tp.height / 2));
  }

  @override
  bool shouldRepaint(covariant _MermaidPainter oldDelegate) =>
      oldDelegate.graph != graph || oldDelegate.scheme != scheme;
}

class _LatexNodeView extends StatelessWidget {
  const _LatexNodeView(this.node, this.size);

  final LatexNode node;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final baseStyle = TextStyle(
      fontFamily: 'Noto Sans Math',
      fontFamilyFallback: const ['Google Sans'],
      fontSize: size,
      height: 1.2,
      color: scheme.onSurface,
    );

    return switch (node) {
      LatexText(:final text, :final italic, :final bold) => Text(
        text,
        style: baseStyle.copyWith(
          fontStyle: italic ? FontStyle.italic : FontStyle.normal,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
        ),
      ),
      LatexSeq(:final children) => Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [for (final child in children) _LatexNodeView(child, size)],
      ),
      LatexFrac(:final numerator, :final denominator) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: IntrinsicWidth(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: _LatexNodeView(numerator, size * 0.86),
              ),
              Container(
                height: 1.2,
                constraints: const BoxConstraints(minWidth: 16),
                color: scheme.onSurface.withValues(alpha: 0.85),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: _LatexNodeView(denominator, size * 0.86),
              ),
            ],
          ),
        ),
      ),
      LatexSqrt(:final radicand, :final index) => Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (index != null)
            Transform.translate(
              offset: Offset(3, -size * 0.3),
              child: _LatexNodeView(index, size * 0.65),
            ),
          Text('√', style: baseStyle.copyWith(fontSize: size * 1.18)),
          Container(
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(
                  color: scheme.onSurface.withValues(alpha: 0.85),
                  width: 1.15,
                ),
              ),
            ),
            padding: const EdgeInsets.fromLTRB(3, 2, 3, 0),
            child: _LatexNodeView(radicand, size * 0.94),
          ),
        ],
      ),
      LatexScript(:final base, :final sup, :final sub) => Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          _LatexNodeView(base, size),
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (sup != null)
                Transform.translate(
                  offset: Offset(0, -size * 0.16),
                  child: _LatexNodeView(sup, size * 0.72),
                ),
              if (sub != null)
                Transform.translate(
                  offset: Offset(0, size * 0.16),
                  child: _LatexNodeView(sub, size * 0.72),
                ),
            ],
          ),
        ],
      ),
      LatexBigOp(:final symbol, :final lower, :final upper) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (upper != null) _LatexNodeView(upper, size * 0.68),
            Text(
              symbol,
              style: baseStyle.copyWith(
                fontSize: symbol == 'lim' ? size * 0.95 : size * 1.55,
                height: 1.05,
              ),
            ),
            if (lower != null) _LatexNodeView(lower, size * 0.68),
          ],
        ),
      ),
      LatexMatrix(:final rows, :final leftDelim, :final rightDelim) =>
        _LatexMatrixView(
          rows: rows,
          leftDelim: leftDelim,
          rightDelim: rightDelim,
          baseStyle: baseStyle,
          size: size,
        ),
    };
  }
}

class _LatexMatrixView extends StatelessWidget {
  const _LatexMatrixView({
    required this.rows,
    required this.leftDelim,
    required this.rightDelim,
    required this.baseStyle,
    required this.size,
  });

  final List<List<LatexNode>> rows;
  final String leftDelim;
  final String rightDelim;
  final TextStyle baseStyle;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (leftDelim.isNotEmpty)
          Text(
            leftDelim,
            style: baseStyle.copyWith(
              fontSize: size * math.max(1.4, rows.length * 0.85),
              fontWeight: FontWeight.w200,
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final row in rows)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var c = 0; c < row.length; c++) ...[
                        if (c > 0) const SizedBox(width: 12),
                        _LatexNodeView(row[c], size * 0.9),
                      ],
                    ],
                  ),
                ),
            ],
          ),
        ),
        if (rightDelim.isNotEmpty)
          Text(
            rightDelim,
            style: baseStyle.copyWith(
              fontSize: size * math.max(1.4, rows.length * 0.85),
              fontWeight: FontWeight.w200,
            ),
          ),
      ],
    );
  }
}
