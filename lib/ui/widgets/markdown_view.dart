import 'package:flutter/services.dart';
import 'package:kequi/kequi.dart';
import 'package:material_ui/material_ui.dart';

/// Borderless Material 3 Expressive Markdown renderer with tonal code cards.
class AgyMarkdownView extends StatelessWidget {
  const AgyMarkdownView({
    super.key,
    required this.data,
    this.codeFontSize = 12.5,
  });

  final String data;
  final double codeFontSize;

  @override
  Widget build(BuildContext context) {
    final blocks = _parseBlocks(data);
    if (blocks.isEmpty) {
      return const SizedBox.shrink();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < blocks.length; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          _buildBlock(context, blocks[i]),
        ],
      ],
    );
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
                child: SelectableText(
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
          1 => textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
          2 => textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          _ => textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
        };
        return SelectableText.rich(_inlineSpans(context, block.text, style));

      case _MdKind.quote:
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLow,
            borderRadius: ExpressiveShape.radius(ExpressiveShape.medium),
          ),
          child: SelectableText.rich(
            _inlineSpans(
              context,
              block.text,
              textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.45,
              ),
            ),
          ),
        );

      case _MdKind.listItem:
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 22,
              child: Text(
                block.prefix,
                style: textTheme.bodyMedium?.copyWith(
                  color: scheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Expanded(
              child: SelectableText.rich(
                _inlineSpans(
                  context,
                  block.text,
                  textTheme.bodyMedium?.copyWith(height: 1.5),
                ),
              ),
            ),
          ],
        );

      case _MdKind.paragraph:
        return SelectableText.rich(
          _inlineSpans(
            context,
            block.text,
            textTheme.bodyMedium?.copyWith(height: 1.55),
          ),
        );
    }
  }

  TextSpan _inlineSpans(BuildContext context, String text, TextStyle? base) {
    final scheme = Theme.of(context).colorScheme;
    final spans = <InlineSpan>[];
    final pattern = RegExp(r'(`[^`]+`|\*\*[^*]+\*\*|\*[^*]+\*)');
    var last = 0;

    for (final m in pattern.allMatches(text)) {
      if (m.start > last) {
        spans.add(TextSpan(text: text.substring(last, m.start)));
      }
      final tok = m.group(0)!;
      if (tok.startsWith('`') && tok.endsWith('`') && tok.length >= 2) {
        spans.add(
          TextSpan(
            text: ' ${tok.substring(1, tok.length - 1)} ',
            style: TextStyle(
              fontFamily: 'Consolas',
              fontSize: codeFontSize,
              backgroundColor: scheme.surfaceContainerHigh,
              color: scheme.primary,
            ),
          ),
        );
      } else if (tok.startsWith('**') && tok.endsWith('**') && tok.length >= 4) {
        spans.add(
          TextSpan(
            text: tok.substring(2, tok.length - 2),
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        );
      } else if (tok.startsWith('*') && tok.endsWith('*') && tok.length >= 2) {
        spans.add(
          TextSpan(
            text: tok.substring(1, tok.length - 1),
            style: const TextStyle(fontStyle: FontStyle.italic),
          ),
        );
      }
      last = m.end;
    }

    if (last < text.length) {
      spans.add(TextSpan(text: text.substring(last)));
    }
    return TextSpan(style: base, children: spans);
  }
}

enum _MdKind { paragraph, heading, code, listItem, quote }

class _MdBlock {
  const _MdBlock({
    required this.kind,
    required this.text,
    this.language = '',
    this.level = 1,
    this.prefix = '•',
  });

  final _MdKind kind;
  final String text;
  final String language;
  final int level;
  final String prefix;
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

  for (final line in lines) {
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

    final bulletMatch = RegExp(r'^[-*]\s+(.+)$').firstMatch(trimmed);
    if (bulletMatch != null) {
      flushParagraph();
      blocks.add(_MdBlock(
        kind: _MdKind.listItem,
        prefix: '•',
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
        text: numMatch.group(2)!,
      ));
      continue;
    }

    if (paraBuf.isNotEmpty) paraBuf.writeln();
    paraBuf.write(line);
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
