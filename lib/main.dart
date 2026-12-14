import 'dart:async';
import 'dart:io';

import 'package:dynamic_color/dynamic_color.dart';
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

import 'core/agy_controller.dart';
import 'core/agy_ffi.dart';
import 'ui/app_shell.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    try {
      final window = WindowManager.instance.getCurrent();
      if (window != null) {
        window.title = 'AgyClient';
        window.setSize(const Size(1340, 860).toNative(), false);
        window.minimumSize = const Size(920, 620).toNative();
        window.center();
        window.show();
        window.focus();
      }
    } catch (_) {}
  }

  final controller = AgyController();
  unawaited(controller.initialize());
  runApp(AgyClientApp(controller: controller));
}

class AgyClientApp extends StatefulWidget {
  const AgyClientApp({super.key, required this.controller});

  final AgyController controller;

  @override
  State<AgyClientApp> createState() => _AgyClientAppState();
}

class _AgyClientAppState extends State<AgyClientApp> {
  @override
  void dispose() {
    widget.controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final settings = widget.controller.settings;
        final seed = Color(settings.seedColorArgb);
        final mode = switch (settings.themeMode) {
          'light' => ThemeMode.light,
          'dark' => ThemeMode.dark,
          _ => ThemeMode.system,
        };

        return DynamicColorBuilder(
          builder: (lightDynamic, darkDynamic) {
            return MaterialApp(
              title: 'AgyClient',
              debugShowCheckedModeBanner: false,
              themeMode: mode,
              theme: buildAgyTheme(
                brightness: Brightness.light,
                dynamicScheme: settings.useDynamicColor ? lightDynamic : null,
                seedColor: seed,
              ),
              darkTheme: buildAgyTheme(
                brightness: Brightness.dark,
                dynamicScheme: settings.useDynamicColor ? darkDynamic : null,
                seedColor: seed,
              ),
              home: AgyAppShell(controller: widget.controller),
            );
          },
        );
      },
    );
  }
}

AgyController createTestController() => AgyController(
      backend: MockAgyCoreBackend(),
    );
