import 'package:flutter/services.dart';
import 'package:kequi/kequi.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// Borderless Material 3 Expressive Markdown renderer matching Antigravity 2.0:
/// - Clickable file chips with language-colored icons for `[name](file:///...)`
/// - Clickable web links for `[text](https://...)`
/// - Recursive inline parser (nested `` `code` `` and links inside `**bold**` / `*italic*`)
/// - Compact rounded inline code pills (no ragged padding spaces)
/// - Nested bullet & numbered lists with real indentation, tables, dividers, and code cards
class AgyMarkdownView extends StatelessWidget {
  const AgyMarkdownView({
    super.key,
    required this.data,
    this.codeFontSize = 12.5,
    this.onOpenFile,
  });

  final String data;
  final double codeFontSize;
  final ValueChanged<String>? onOpenFile;

  @override
  Widget build(BuildContext context) {
    final blocks = _parseBlocks(data);
    if (blocks.isEmpty) {
      return const SizedBox.shrink();
    }
    return SelectionArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < blocks.length; i++) ...[
            if (i > 0)
              SizedBox(
                height: _spacingBefore(blocks[i - 1], blocks[i]),
              ),
            _buildBlock(context, blocks[i]),
          ],
        ],
      ),
    );
  }

  double _spacingBefore(_MdBlock prev, _MdBlock next) {
    if (next.kind == _MdKind.heading) return 16;
    if (prev.kind == _MdKind.listItem && next.kind == _MdKind.listItem) {
      return 6;
    }
    return 10;
  }

  Widget _buildBlock(BuildContext context, _MdBlock block) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    switch (block.kind) {
      case _MdKind.code:
        return Material(
          color: scheme.surfaceContainerLow,
          borderRadius: ExpressiveShape.radius(ExpressiveShape.large),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                color: scheme.surfaceContainer,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                child: Row(
                  children: [
                    Text(
                      block.language.isEmpty ? 'code' : block.language,
                      style: textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontFamily: 'Consolas',
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Spacer(),
                    InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: () {
                        Clipboard.setData(ClipboardData(text: block.text));
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Code copied'),
                            duration: Duration(seconds: 1),
                          ),
                        );
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.copy_rounded,
                              size: 14,
                              color: scheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'Copy',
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
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.all(14),
                child: Text(
                  block.text,
                  style: TextStyle(
                    fontFamily: 'Consolas',
                    fontSize: codeFontSize,
                    height: 1.5,
                    color: scheme.onSurface,
                  ),
                ),
              ),
            ],
          ),
        );

      case _MdKind.heading:
        final style = switch (block.level) {
          1 => textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
              letterSpacing: -0.25,
            ),
          2 => textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
              letterSpacing: -0.15,
            ),
          _ => textTheme.titleSmall?.copyWith(
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
        };
        return Text.rich(_inlineSpans(context, block.text, style));

      case _MdKind.divider:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Divider(
            height: 1,
            color: scheme.outlineVariant.withValues(alpha: 0.35),
          ),
        );

      case _MdKind.quote:
        return Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLow,
            borderRadius: ExpressiveShape.radius(ExpressiveShape.medium),
            border: Border(
              left: BorderSide(
                color: scheme.primary.withValues(alpha: 0.55),
                width: 3,
              ),
            ),
          ),
          child: Text.rich(
            _inlineSpans(
              context,
              block.text,
              textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.5,
              ),
            ),
          ),
        );

      case _MdKind.listItem:
        final indentPx = block.indentLevel * 20.0;
        final isBullet = block.prefix == '•';
        final marker = isBullet
            ? (block.indentLevel == 0
                ? '•'
                : (block.indentLevel == 1 ? '◦' : '▪'))
            : block.prefix;
        return Padding(
          padding: EdgeInsets.only(left: indentPx),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: isBullet ? 18 : 24,
                child: Text(
                  marker,
                  style: textTheme.bodyMedium?.copyWith(
                    color: isBullet ? scheme.onSurfaceVariant : scheme.onSurface,
                    fontWeight: isBullet ? FontWeight.w700 : FontWeight.w500,
                    height: 1.55,
                  ),
                ),
              ),
              Expanded(
                child: Text.rich(
                  _inlineSpans(
                    context,
                    block.text,
                    textTheme.bodyMedium?.copyWith(
                      height: 1.55,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );

      case _MdKind.table:
        return _buildTable(context, block.tableRows);

      case _MdKind.paragraph:
        return Text.rich(
          _inlineSpans(
            context,
            block.text,
            textTheme.bodyMedium?.copyWith(
              height: 1.55,
              color: scheme.onSurface,
            ),
          ),
        );
    }
  }

  Widget _buildTable(BuildContext context, List<List<String>> rows) {
    if (rows.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final colCount = rows.fold<int>(0, (m, r) => r.length > m ? r.length : m);
    if (colCount == 0) return const SizedBox.shrink();

    return Material(
      color: scheme.surfaceContainerLow,
      borderRadius: ExpressiveShape.radius(ExpressiveShape.medium),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Table(
          defaultColumnWidth: const IntrinsicColumnWidth(),
          border: TableBorder.symmetric(
            inside: BorderSide(
              color: scheme.outlineVariant.withValues(alpha: 0.25),
              width: 0.8,
            ),
          ),
          children: [
            for (var rIdx = 0; rIdx < rows.length; rIdx++)
              TableRow(
                decoration: rIdx == 0
                    ? BoxDecoration(color: scheme.surfaceContainer)
                    : null,
                children: [
                  for (var cIdx = 0; cIdx < colCount; cIdx++)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      child: Text.rich(
                        _inlineSpans(
                          context,
                          cIdx < rows[rIdx].length ? rows[rIdx][cIdx] : '',
                          textTheme.bodySmall?.copyWith(
                            fontWeight: rIdx == 0
                                ? FontWeight.w700
                                : FontWeight.w400,
                            height: 1.45,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  TextSpan _inlineSpans(BuildContext context, String text, TextStyle? base) {
    return TextSpan(
      style: base,
      children: _parseInline(context, text, base),
    );
  }

  List<InlineSpan> _parseInline(
    BuildContext context,
    String text,
    TextStyle? base,
  ) {
    final spans = <InlineSpan>[];
    // Matches in priority order:
    // 1. Inline code: `...`
    // 2. Markdown link: [label](target)
    // 3. Bold: **...**
    // 4. Strikethrough: ~~...~~
    // 5. Italic: *...*
    final pattern = RegExp(
      r'`([^`\n]+)`|\[([^\]]+)\]\(([^)\s]+)\)|\*\*((?:(?!\*\*).)+)\*\*|~~((?:(?!~~).)+)~~|\*([^*\n]+)\*',
    );

    var last = 0;
    for (final m in pattern.allMatches(text)) {
      if (m.start > last) {
        spans.add(TextSpan(text: text.substring(last, m.start), style: base));
      }

      final codeGroup = m.group(1);
      final linkLabel = m.group(2);
      final linkTarget = m.group(3);
      final boldGroup = m.group(4);
      final strikeGroup = m.group(5);
      final italicGroup = m.group(6);

      if (codeGroup != null) {
        spans.add(_inlineCodeSpan(context, codeGroup, base));
      } else if (linkLabel != null && linkTarget != null) {
        spans.add(_linkSpan(context, linkLabel, linkTarget, base));
      } else if (boldGroup != null) {
        final boldStyle = (base ?? const TextStyle()).copyWith(
          fontWeight: FontWeight.w700,
        );
        spans.addAll(_parseInline(context, boldGroup, boldStyle));
      } else if (strikeGroup != null) {
        final strikeStyle = (base ?? const TextStyle()).copyWith(
          decoration: TextDecoration.lineThrough,
        );
        spans.addAll(_parseInline(context, strikeGroup, strikeStyle));
      } else if (italicGroup != null) {
        final italicStyle = (base ?? const TextStyle()).copyWith(
          fontStyle: FontStyle.italic,
        );
        spans.addAll(_parseInline(context, italicGroup, italicStyle));
      }

      last = m.end;
    }

    if (last < text.length) {
      spans.add(TextSpan(text: text.substring(last), style: base));
    }
    return spans;
  }

  InlineSpan _inlineCodeSpan(
    BuildContext context,
    String code,
    TextStyle? base,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return WidgetSpan(
      alignment: PlaceholderAlignment.middle,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 1.5),
        padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 1),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(5),
        ),
        child: Text(
          code,
          style: TextStyle(
            fontFamily: 'Consolas',
            fontSize: (codeFontSize - 0.5).clamp(11.0, 16.0),
            height: 1.3,
            fontWeight: base?.fontWeight ?? FontWeight.w500,
            color: scheme.primary,
          ),
        ),
      ),
    );
  }

  InlineSpan _linkSpan(
    BuildContext context,
    String label,
    String target,
    TextStyle? base,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final isFile = target.startsWith('file://');
    final fileBadge = isFile ? _fileIconFor(label, target) : null;

    return WidgetSpan(
      alignment: PlaceholderAlignment.middle,
      child: Tooltip(
        message: isFile ? Uri.decodeFull(target.replaceFirst('file:///', '')) : target,
        waitDuration: const Duration(milliseconds: 450),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            onTap: () => _handleLinkTap(target),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (fileBadge != null) ...[
                    Icon(
                      fileBadge.$1,
                      size: 13.5,
                      color: fileBadge.$2,
                    ),
                    const SizedBox(width: 3.5),
                  ],
                  Text(
                    label,
                    style: (base ?? const TextStyle()).copyWith(
                      color: scheme.primary,
                      fontWeight: isFile
                          ? FontWeight.w500
                          : (base?.fontWeight ?? FontWeight.w500),
                      decoration: isFile
                          ? TextDecoration.none
                          : TextDecoration.underline,
                      decorationColor: scheme.primary.withValues(alpha: 0.5),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _handleLinkTap(String target) async {
    if (target.startsWith('file://')) {
      final cleanUri = target.split('#').first;
      if (onOpenFile != null) {
        onOpenFile!(cleanUri);
        return;
      }
    }
    final uri = Uri.tryParse(target);
    if (uri != null) {
      try {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } catch (_) {}
    }
  }

  (IconData, Color) _fileIconFor(String label, String target) {
    final lower = '${label.toLowerCase()} ${target.toLowerCase()}';
    if (lower.contains('.rs')) {
      return (Icons.settings_suggest_rounded, const Color(0xFFDEA584));
    }
    if (lower.contains('.dart')) {
      return (Icons.flutter_dash_rounded, const Color(0xFF40C4FF));
    }
    if (lower.contains('.py')) {
      return (Icons.code_rounded, const Color(0xFF81C784));
    }
    if (lower.contains('.ts') || lower.contains('.tsx')) {
      return (Icons.code_rounded, const Color(0xFF64B5F6));
    }
    if (lower.contains('.js') || lower.contains('.jsx')) {
      return (Icons.code_rounded, const Color(0xFFFFD54F));
    }
    if (lower.contains('.json') || lower.contains('.yaml') || lower.contains('.yml') || lower.contains('.toml')) {
      return (Icons.data_object_rounded, const Color(0xFFFFB74D));
    }
    if (lower.contains('.md')) {
      return (Icons.article_outlined, const Color(0xFFCE93D8));
    }
    if (lower.contains('.exe') || lower.contains('.dll') || lower.contains('.so')) {
      return (Icons.memory_rounded, const Color(0xFF90A4AE));
    }
    return (Icons.description_outlined, const Color(0xFF90CAF9));
  }
}

enum _MdKind { paragraph, heading, code, listItem, quote, divider, table }

class _MdBlock {
  const _MdBlock({
    required this.kind,
    this.text = '',
    this.language = '',
    this.level = 1,
    this.prefix = '•',
    this.indentLevel = 0,
    this.tableRows = const [],
  });

  final _MdKind kind;
  final String text;
  final String language;
  final int level;
  final String prefix;
  final int indentLevel;
  final List<List<String>> tableRows;
}

List<_MdBlock> _parseBlocks(String input) {
  final lines = input.replaceAll('\r\n', '\n').split('\n');
  final blocks = <_MdBlock>[];
  var inCode = false;
  var codeLang = '';
  final codeBuf = StringBuffer();
  final paraBuf = StringBuffer();

  void flushParagraph() {
    final p = paraBuf.toString().trim();
    if (p.isNotEmpty) {
      blocks.add(_MdBlock(kind: _MdKind.paragraph, text: p));
    }
    paraBuf.clear();
  }

  var idx = 0;
  while (idx < lines.length) {
    final line = lines[idx];
    idx++;

    if (line.trimLeft().startsWith('```')) {
      if (!inCode) {
        flushParagraph();
        inCode = true;
        codeLang = line.trimLeft().substring(3).trim();
        codeBuf.clear();
      } else {
        inCode = false;
        blocks.add(_MdBlock(
          kind: _MdKind.code,
          text: codeBuf.toString().trimRight(),
          language: codeLang,
        ));
        codeBuf.clear();
      }
      continue;
    }

    if (inCode) {
      codeBuf.writeln(line);
      continue;
    }

    final trimmed = line.trim();
    if (trimmed.isEmpty) {
      flushParagraph();
      continue;
    }

    if (RegExp(r'^(-{3,}|\*{3,}|_{3,})$').hasMatch(trimmed)) {
      flushParagraph();
      blocks.add(const _MdBlock(kind: _MdKind.divider));
      continue;
    }

    // Markdown pipe table
    if (trimmed.startsWith('|') &&
        trimmed.endsWith('|') &&
        idx < lines.length &&
        RegExp(r'^\|[\s:|-]+\|$').hasMatch(lines[idx].trim())) {
      flushParagraph();
      final tableRows = <List<String>>[_splitTableRow(trimmed)];
      idx++; // skip separator row
      while (idx < lines.length) {
        final nextTrim = lines[idx].trim();
        if (!nextTrim.startsWith('|') || !nextTrim.endsWith('|')) break;
        tableRows.add(_splitTableRow(nextTrim));
        idx++;
      }
      blocks.add(_MdBlock(kind: _MdKind.table, tableRows: tableRows));
      continue;
    }

    final headingMatch = RegExp(r'^(#{1,4})\s+(.+)$').firstMatch(trimmed);
    if (headingMatch != null) {
      flushParagraph();
      blocks.add(_MdBlock(
        kind: _MdKind.heading,
        level: headingMatch.group(1)!.length,
        text: headingMatch.group(2)!,
      ));
      continue;
    }

    if (trimmed.startsWith('> ')) {
      flushParagraph();
      blocks.add(_MdBlock(kind: _MdKind.quote, text: trimmed.substring(2)));
      continue;
    }

    final leadingSpaces = line.length - line.trimLeft().length;
    final indentLevel = (leadingSpaces ~/ 2).clamp(0, 4);

    final bulletMatch = RegExp(r'^[-*]\s+(.+)$').firstMatch(trimmed);
    if (bulletMatch != null) {
      flushParagraph();
      blocks.add(_MdBlock(
        kind: _MdKind.listItem,
        prefix: '•',
        indentLevel: indentLevel,
        text: bulletMatch.group(1)!,
      ));
      continue;
    }

    final numMatch = RegExp(r'^(\d+\.)\s+(.+)$').firstMatch(trimmed);
    if (numMatch != null) {
      flushParagraph();
      blocks.add(_MdBlock(
        kind: _MdKind.listItem,
        prefix: numMatch.group(1)!,
        indentLevel: indentLevel,
        text: numMatch.group(2)!,
      ));
      continue;
    }

    if (paraBuf.isNotEmpty) paraBuf.write('\n');
    paraBuf.write(trimmed);
  }

  if (inCode && codeBuf.isNotEmpty) {
    blocks.add(_MdBlock(
      kind: _MdKind.code,
      text: codeBuf.toString().trimRight(),
      language: codeLang,
    ));
  }
  flushParagraph();
  return blocks;
}

List<String> _splitTableRow(String line) {
  final inner = line.substring(1, line.length - 1);
  return inner.split('|').map((c) => c.trim()).toList();
}
