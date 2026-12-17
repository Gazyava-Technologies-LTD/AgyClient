import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:kequi/kequi.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'code_syntax.dart';

// =============================================================================
// 1. Syntax-Highlighted CodeEditingController (Edit Mode + Auto-Indent/Pairs)
// =============================================================================

/// [TextEditingController] with live syntax highlighting, optional search match
/// highlighting, Tab indentation, auto-indent on Enter, and bracket auto-close.
class CodeEditingController extends TextEditingController {
  CodeEditingController({
    super.text,
    this.language = '',
    this.searchQuery = '',
  });

  String language;
  String searchQuery;

  static const Map<String, String> _autoClosePairs = {
    '(': ')',
    '[': ']',
    '{': '}',
    '"': '"',
    "'": "'",
  };

  /// Inserts 2 spaces at the current caret or indents all selected lines.
  void insertTab() {
    final sel = selection;
    if (!sel.isValid) return;
    final t = text;
    if (sel.isCollapsed) {
      final next = t.replaceRange(sel.start, sel.end, '  ');
      value = value.copyWith(
        text: next,
        selection: TextSelection.collapsed(offset: sel.start + 2),
      );
      return;
    }
    final lineStart = t.lastIndexOf('\n', math.max(0, sel.start - 1)) + 1;
    final block = t.substring(lineStart, sel.end);
    final indented = block.split('\n').map((l) => '  $l').join('\n');
    final next = t.replaceRange(lineStart, sel.end, indented);
    value = value.copyWith(
      text: next,
      selection: TextSelection(
        baseOffset: sel.start + 2,
        extentOffset: lineStart + indented.length,
      ),
    );
  }

  /// Inserts a newline preserving the current line's leading indentation
  /// (and adding +2 spaces after `{`, `:`, or `(`).
  void insertNewlineWithAutoIndent() {
    final sel = selection;
    if (!sel.isValid) return;
    final t = text;
    final lineStart = t.lastIndexOf('\n', math.max(0, sel.start - 1)) + 1;
    final curLine = t.substring(lineStart, sel.start);
    final indentMatch = RegExp(r'^[\t ]*').firstMatch(curLine);
    var indent = indentMatch?.group(0) ?? '';
    final trimmed = curLine.trimRight();
    if (trimmed.endsWith('{') || trimmed.endsWith(':') || trimmed.endsWith('(')) {
      indent = '$indent  ';
    }
    final insertion = '\n$indent';
    final next = t.replaceRange(sel.start, sel.end, insertion);
    value = value.copyWith(
      text: next,
      selection: TextSelection.collapsed(offset: sel.start + insertion.length),
    );
  }

  /// Auto-closes opening bracket/quote pairs (`(`, `[`, `{`, `"`, `'`).
  /// Returns true if handled.
  bool tryAutoClosePair(String ch) {
    final close = _autoClosePairs[ch];
    if (close == null) return false;
    final sel = selection;
    if (!sel.isValid) return false;
    final t = text;
    if (sel.isCollapsed) {
      final next = t.replaceRange(sel.start, sel.end, '$ch$close');
      value = value.copyWith(
        text: next,
        selection: TextSelection.collapsed(offset: sel.start + 1),
      );
      return true;
    }
    final wrapped = '$ch${t.substring(sel.start, sel.end)}$close';
    final next = t.replaceRange(sel.start, sel.end, wrapped);
    value = value.copyWith(
      text: next,
      selection: TextSelection(
        baseOffset: sel.start + 1,
        extentOffset: sel.end + 1,
      ),
    );
    return true;
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final brightness = Theme.of(context).brightness;
    final baseStyle = (style ?? const TextStyle(fontFamily: 'Consolas')).copyWith(
      fontFamily: 'Consolas',
    );
    final q = searchQuery.toLowerCase();
    final matchBg = Theme.of(context).colorScheme.primary.withValues(alpha: 0.32);

    final lines = text.split('\n');
    final children = <InlineSpan>[];
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      var spans = highlightCodeLineCached(
        line,
        brightness: brightness,
        baseStyle: baseStyle,
        language: language,
      );
      if (q.isNotEmpty) {
        spans = _highlightSearchMatches(spans, line, q, matchBg);
      }
      children.addAll(spans);
      if (i + 1 < lines.length) {
        children.add(TextSpan(text: '\n', style: baseStyle));
      }
    }
    return TextSpan(style: baseStyle, children: children);
  }

  List<TextSpan> _highlightSearchMatches(
    List<TextSpan> spans,
    String line,
    String lowerQuery,
    Color matchBg,
  ) {
    final lowerLine = line.toLowerCase();
    final ranges = <({int start, int end})>[];
    var idx = 0;
    while (true) {
      final hit = lowerLine.indexOf(lowerQuery, idx);
      if (hit < 0) break;
      ranges.add((start: hit, end: hit + lowerQuery.length));
      idx = hit + lowerQuery.length;
    }
    if (ranges.isEmpty) return spans;
    final out = <TextSpan>[];
    var cursor = 0;
    for (final sp in spans) {
      final t = sp.text ?? '';
      final spStart = cursor;
      final spEnd = cursor + t.length;
      cursor = spEnd;
      if (t.isEmpty) {
        out.add(sp);
        continue;
      }
      var localPos = 0;
      for (final r in ranges) {
        if (r.end <= spStart || r.start >= spEnd) continue;
        final hiStart = math.max(r.start, spStart) - spStart;
        final hiEnd = math.min(r.end, spEnd) - spStart;
        if (hiStart > localPos) {
          out.add(TextSpan(text: t.substring(localPos, hiStart), style: sp.style));
        }
        out.add(TextSpan(
          text: t.substring(hiStart, hiEnd),
          style: (sp.style ?? const TextStyle()).copyWith(backgroundColor: matchBg),
        ));
        localPos = hiEnd;
      }
      if (localPos < t.length) {
        out.add(TextSpan(text: t.substring(localPos), style: sp.style));
      }
    }
    return out;
  }
}

// =============================================================================
// 2. Fast Workspace Full-Text Grep & Symbol Lookup (Go to Definition / Refs)
// =============================================================================

class WorkspaceGrepHit {
  const WorkspaceGrepHit({
    required this.filePath,
    required this.relativePath,
    required this.lineNumber,
    required this.lineText,
    this.isDefinition = false,
  });

  final String filePath;
  final String relativePath;
  final int lineNumber;
  final String lineText;
  final bool isDefinition;
}

const Set<String> _kIgnoredDirs = {
  '.git',
  '.dart_tool',
  'build',
  'target',
  'node_modules',
  '.idea',
  '.vscode',
  '__pycache__',
  '.gradle',
  'dist',
  'out',
};

const Set<String> _kSearchableExts = {
  '.dart', '.rs', '.ts', '.tsx', '.js', '.jsx', '.py', '.go', '.kt', '.kts',
  '.java', '.c', '.cc', '.cpp', '.h', '.hpp', '.cs', '.json', '.yaml', '.yml',
  '.toml', '.md', '.txt', '.xml', '.html', '.css', '.scss', '.sh', '.ps1',
  '.sql', '.proto', '.cmake', '.gradle',
};

/// Scans [rootPath] for lines matching [query] (case-insensitive substring).
/// When [definitionsOnly] is true, prioritizes symbol declarations matching [query].
Future<List<WorkspaceGrepHit>> grepWorkspaceFiles(
  String rootPath,
  String query, {
  bool definitionsOnly = false,
  int maxHits = 120,
}) async {
  final q = query.trim();
  if (rootPath.isEmpty || q.isEmpty) return const [];
  final rootDir = Directory(rootPath);
  if (!await rootDir.exists()) return const [];

  final lowerQ = q.toLowerCase();
  final escapedQ = RegExp.escape(q);
  final defRe = RegExp(
    '^\\s*(?:pub(?:\\([^)]*\\))?\\s+)?(?:export\\s+)?(?:abstract\\s+)?(?:sealed\\s+)?(?:async\\s+)?'
    '(?:class|enum|mixin|extension|struct|trait|impl|fn|func|def|interface|type|const|typedef|void|Future(?:<[^>]*>)?|Stream(?:<[^>]*>)?|Widget|String|int|double|bool)\\s+'
    '$escapedQ\\b',
    caseSensitive: false,
  );
  final hits = <WorkspaceGrepHit>[];
  final normRoot = rootPath.replaceAll('\\', '/');
  final prefix = normRoot.endsWith('/') ? normRoot : '$normRoot/';

  Future<void> walk(Directory dir, int depth) async {
    if (depth > 8 || hits.length >= maxHits) return;
    List<FileSystemEntity> entities;
    try {
      entities = await dir.list(followLinks: false).toList();
    } catch (_) {
      return;
    }
    for (final entity in entities) {
      if (hits.length >= maxHits) return;
      final name = p.basename(entity.path);
      if (entity is Directory) {
        if (_kIgnoredDirs.contains(name) || name.startsWith('.')) continue;
        await walk(entity, depth + 1);
      } else if (entity is File) {
        final ext = p.extension(name).toLowerCase();
        if (!_kSearchableExts.contains(ext)) continue;
        try {
          final stat = await entity.stat();
          if (stat.size > 512 * 1024) continue;
          final content = await entity.readAsString();
          if (!content.toLowerCase().contains(lowerQ)) continue;
          final lines = content.split('\n');
          final normFile = entity.path.replaceAll('\\', '/');
          final rel = normFile.toLowerCase().startsWith(prefix.toLowerCase())
              ? normFile.substring(prefix.length)
              : name;
          for (var i = 0; i < lines.length; i++) {
            final line = lines[i];
            if (!line.toLowerCase().contains(lowerQ)) continue;
            final isDef = defRe.hasMatch(line);
            if (definitionsOnly && !isDef) continue;
            hits.add(WorkspaceGrepHit(
              filePath: entity.path,
              relativePath: rel,
              lineNumber: i + 1,
              lineText: line.trim(),
              isDefinition: isDef,
            ));
            if (hits.length >= maxHits) break;
          }
        } catch (_) {}
      }
    }
  }

  await walk(rootDir, 0);
  if (definitionsOnly) {
    hits.sort((a, b) => (b.isDefinition ? 1 : 0) - (a.isDefinition ? 1 : 0));
  }
  return hits;
}

// =============================================================================
// 3. Per-Hunk Reverse Patch Engine (Granular Accept / Reject per Hunk)
// =============================================================================

class DiffHunk {
  const DiffHunk({
    required this.hunkIndex,
    required this.rawStartIdx,
    required this.rawEndIdx,
    required this.addedCount,
    required this.removedCount,
  });

  final int hunkIndex;
  final int rawStartIdx;
  final int rawEndIdx;
  final int addedCount;
  final int removedCount;
}

/// Groups contiguous added/removed rows in [diff] into discrete hunks.
List<DiffHunk> extractDiffHunks(ComputedDiff diff) {
  final rows = diff.rawRows;
  final out = <DiffHunk>[];
  var i = 0;
  var hunkIdx = 0;
  while (i < rows.length) {
    if (rows[i].kind == DiffRowKind.context) {
      i++;
      continue;
    }
    final start = i;
    var add = 0;
    var rem = 0;
    while (i < rows.length && rows[i].kind != DiffRowKind.context) {
      if (rows[i].kind == DiffRowKind.added) add++;
      if (rows[i].kind == DiffRowKind.removed) rem++;
      i++;
    }
    out.add(DiffHunk(
      hunkIndex: hunkIdx++,
      rawStartIdx: start,
      rawEndIdx: i,
      addedCount: add,
      removedCount: rem,
    ));
  }
  return out;
}

/// Reconstructs file content with ONLY [targetHunkIndex] reverted back to
/// [original], preserving all other hunks' modifications.
String revertSingleHunk(
  String original,
  String modified,
  int targetHunkIndex,
) {
  final diff = computeUnifiedDiff(original, modified);
  final hunks = extractDiffHunks(diff);
  if (targetHunkIndex < 0 || targetHunkIndex >= hunks.length) {
    return modified;
  }
  final target = hunks[targetHunkIndex];
  final outLines = <String>[];
  for (var i = 0; i < diff.rawRows.length; i++) {
    final row = diff.rawRows[i];
    final inTarget = i >= target.rawStartIdx && i < target.rawEndIdx;
    if (row.kind == DiffRowKind.context) {
      outLines.add(row.text);
    } else if (inTarget) {
      // Revert this hunk: keep removed (original) lines, drop added lines.
      if (row.kind == DiffRowKind.removed) {
        outLines.add(row.text);
      }
    } else {
      // Keep other hunks' edits: keep added lines, drop removed lines.
      if (row.kind == DiffRowKind.added) {
        outLines.add(row.text);
      }
    }
  }
  return outLines.join('\n');
}

// =============================================================================
// 4. Visual Image Diff Card (Side-by-Side & Before/After Slider)
// =============================================================================

class VisualImageDiffCard extends StatefulWidget {
  const VisualImageDiffCard({
    super.key,
    required this.filePath,
    required this.fileName,
    required this.displayDir,
    this.beforeBytes,
    this.afterBytes,
    this.onOpenFile,
    this.onRevertFile,
  });

  final String filePath;
  final String fileName;
  final String displayDir;
  final Uint8List? beforeBytes;
  final Uint8List? afterBytes;
  final VoidCallback? onOpenFile;
  final VoidCallback? onRevertFile;

  @override
  State<VisualImageDiffCard> createState() => _VisualImageDiffCardState();
}

class _VisualImageDiffCardState extends State<VisualImageDiffCard> {
  bool _sliderMode = false;
  double _sliderPos = 0.5;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final hasBoth = widget.beforeBytes != null && widget.afterBytes != null;

    return Material(
      color: scheme.surface,
      borderRadius: ExpressiveShape.radius(ExpressiveShape.medium),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: scheme.surfaceContainer,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            child: Row(
              children: [
                Icon(Icons.image_outlined, size: 15, color: scheme.primary),
                const SizedBox(width: 7),
                Text(
                  widget.fileName,
                  style: textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600),
                ),
                if (widget.displayDir.isNotEmpty) ...[
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      widget.displayDir,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant.withValues(alpha: 0.72),
                      ),
                    ),
                  ),
                ] else
                  const Spacer(),
                if (hasBoth) ...[
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: false, label: Text('Side-by-Side')),
                      ButtonSegment(value: true, label: Text('Slider')),
                    ],
                    selected: {_sliderMode},
                    showSelectedIcon: false,
                    style: SegmentedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      textStyle: textTheme.labelSmall,
                    ),
                    onSelectionChanged: (s) => setState(() => _sliderMode = s.first),
                  ),
                  const SizedBox(width: 6),
                ],
                if (widget.onRevertFile != null)
                  IconButton(
                    tooltip: 'Revert image',
                    visualDensity: VisualDensity.compact,
                    iconSize: 15,
                    onPressed: widget.onRevertFile,
                    icon: const Icon(Icons.undo_rounded),
                  ),
                if (widget.onOpenFile != null)
                  IconButton(
                    tooltip: 'Open image',
                    visualDensity: VisualDensity.compact,
                    iconSize: 15,
                    onPressed: widget.onOpenFile,
                    icon: const Icon(Icons.open_in_new_rounded),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: hasBoth && _sliderMode
                ? _buildSliderCompare(scheme)
                : _buildSideBySide(scheme, textTheme),
          ),
        ],
      ),
    );
  }

  Widget _buildSideBySide(ColorScheme scheme, TextTheme textTheme) {
    Widget pane(String label, Uint8List? bytes, Color tagColor) {
      return Expanded(
        child: Container(
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(10),
          ),
          padding: const EdgeInsets.all(8),
          child: Column(
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  label,
                  style: textTheme.labelSmall?.copyWith(
                    color: tagColor,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              SizedBox(
                height: 220,
                child: bytes != null
                    ? Image.memory(bytes, fit: BoxFit.contain)
                    : Center(
                        child: Text(
                          'Not present',
                          style: textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
              ),
            ],
          ),
        ),
      );
    }

    return Row(
      children: [
        pane('Before', widget.beforeBytes, scheme.error),
        const SizedBox(width: 10),
        pane('After', widget.afterBytes, const Color(0xFF4CAF50)),
      ],
    );
  }

  Widget _buildSliderCompare(ColorScheme scheme) {
    return Column(
      children: [
        SizedBox(
          height: 260,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final w = constraints.maxWidth;
              final splitX = w * _sliderPos;
              return GestureDetector(
                onHorizontalDragUpdate: (d) {
                  setState(() {
                    _sliderPos = (_sliderPos + d.delta.dx / w).clamp(0.0, 1.0);
                  });
                },
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Image.memory(widget.afterBytes!, fit: BoxFit.contain),
                    ClipRect(
                      clipper: _LeftClipper(splitX),
                      child: Image.memory(widget.beforeBytes!, fit: BoxFit.contain),
                    ),
                    Positioned(
                      left: splitX - 1,
                      top: 0,
                      bottom: 0,
                      child: Container(width: 2, color: scheme.primary),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        Slider(
          value: _sliderPos,
          onChanged: (v) => setState(() => _sliderPos = v),
        ),
      ],
    );
  }
}

class _LeftClipper extends CustomClipper<Rect> {
  const _LeftClipper(this.width);
  final double width;

  @override
  Rect getClip(Size size) => Rect.fromLTWH(0, 0, width, size.height);

  @override
  bool shouldReclip(covariant _LeftClipper oldClipper) => oldClipper.width != width;
}
