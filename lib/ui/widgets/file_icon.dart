import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

/// A file or folder icon for workspace lists and references in agent output.
class AgyFileIcon extends StatelessWidget {
  const AgyFileIcon(
    this.path, {
    super.key,
    this.isDirectory = false,
    this.expanded = false,
    this.size = 16,
    this.color,
  });

  final String path;
  final bool isDirectory;
  final bool expanded;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final uri = Uri.tryParse(path);
    final filePath = uri != null && uri.scheme == 'file'
        ? uri.pathSegments.where((part) => part.isNotEmpty).lastOrNull ?? ''
        : p.posix.basename(path.replaceAll('\\', '/'));
    final name = filePath.toLowerCase();

    final blue = Color(dark ? 0xFF81C5F5 : 0xFF17659B);
    final green = Color(dark ? 0xFF8DDDB1 : 0xFF24734C);
    final purple = Color(dark ? 0xFFD4B3F5 : 0xFF773BA6);
    final amber = Color(dark ? 0xFFF9D382 : 0xFF8B5C08);
    final orange = Color(dark ? 0xFFF0AD8D : 0xFF9A4326);

    final (icon, accent) = isDirectory
        ? (
            expanded ? Icons.folder_open_outlined : Icons.folder_outlined,
            switch (name) {
              '.git' || '.github' => orange,
              'lib' || 'src' => blue,
              'test' || 'tests' => green,
              'doc' || 'docs' => purple,
              'build' || 'dist' || 'node_modules' => scheme.onSurfaceVariant,
              _ => amber,
            },
          )
        : switch (p.posix.extension(name)) {
            '.dart' => (Icons.flutter_dash_rounded, blue),
            '.rs' => (Icons.memory_rounded, orange),
            '.ts' || '.tsx' => (Icons.code_rounded, blue),
            '.js' || '.jsx' || '.mjs' => (Icons.javascript_rounded, amber),
            '.py' || '.ipynb' => (Icons.data_object_rounded, blue),
            '.json' || '.jsonc' => (Icons.data_object_rounded, amber),
            '.yaml' || '.yml' || '.toml' => (Icons.tune_rounded, purple),
            '.md' || '.markdown' || '.mdx' => (Icons.article_outlined, purple),
            '.lock' => (Icons.lock_outline_rounded, scheme.onSurfaceVariant),
            '.png' ||
            '.jpg' ||
            '.jpeg' ||
            '.gif' ||
            '.svg' ||
            '.webp' => (Icons.image_outlined, green),
            '.sh' || '.bash' || '.ps1' => (Icons.terminal_rounded, green),
            '.c' ||
            '.cc' ||
            '.cpp' ||
            '.h' ||
            '.hpp' => (Icons.developer_board_rounded, blue),
            '.exe' ||
            '.dll' ||
            '.so' ||
            '.dylib' => (Icons.memory_rounded, scheme.onSurfaceVariant),
            _
                when name == '.git' ||
                    name == '.gitignore' ||
                    name == '.gitattributes' =>
              (Icons.account_tree_outlined, orange),
            _ => (Icons.description_outlined, scheme.onSurfaceVariant),
          };
    return Icon(icon, size: size, color: color ?? accent);
  }
}
