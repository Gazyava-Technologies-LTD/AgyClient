# AgyClient

Нативный десктопный клиент Antigravity 2.0 на Rust и Flutter (Material Design 3 Expressive, `packages/kequi`), работающий поверх официального локального `language_server` через ConnectRPC v1 (HTTPS/HTTP2) без Electron и WebView.

## Основные возможности

- **Чат и траектории:** стриминг `StreamAgentStateUpdates`, фазы фокуса (`update_focus`) и группировка рабочих шагов (`Worked for Xs`), живой чеклист (`update_steps`), счётчики токенов и квот с обновлением по наведению на `View Usage`, очередь отправки с редактированием, редактирование прошлых сообщений, предупреждение `openElsewhere`, облачные сессии, форк, поиск по диалогу (`Ctrl+F`) и экспорт в Markdown.
- **Split View и Side Questions (`/btw`):** параллельный просмотр второго диалога или отдельного бокового вопроса с собственным многострочным композером и независимым выбором модели.
- **Команды и упоминания:** слэш-команды (`/btw`, `/goal`, `/plan`, `/compact`, `/swarm`, скиллы, воркфлоу, MCP-промпты), `@`-автодополнение для файлов, папок, изменённых файлов, `@terminal`, `@git`, `@symbol`, правил и скиллов, командная палитра `Ctrl+K`.
- **Нативный рендер контента (без WebView):**
  - Markdown с таблицами, кликабельными чипами файлов (включая переход к `#L123-L145`), `Add to Chat` из выделения и локальными/удалёнными изображениями `![alt](...)` с зумом.
  - Графический рендер LaTeX (`\frac`, `\sqrt`, степени/индексы, `\sum`/`\int`/`\prod`, матрицы) на виджетах Flutter.
  - Графический рендер Mermaid (`flowchart`, `graph`, `sequenceDiagram`, `stateDiagram`) на `CustomPainter` с панорамированием и зумом.
  - Подсветка синтаксиса кода (Dark+ / Light+), номера строк, маркеры изменённых строк и inline-комментарии для агента.
- **Инспектор и IDE-инструменты:**
  - `Overview`: `Context Window`, навигация в `Review` / `Files` / `Terminal` / `Plugins`, `Side Questions`, `Background Tasks`, `Goals` и `Artifacts`.
  - `Swarm`: цель, статусы воркеров, `board.jsonl` и таймлайн скриншотов.
  - `Files`: навигация, история вперёд/назад, поиск и замена в файле, полнотекстовый `grep` по воркспейсу, `Go to Definition`, `Split`-просмотр двух файлов, режим `Edit` с подсветкой синтаксиса и автоотступами, превью изображений, Markdown/артефактов (с панелью `Proceed`) и `.ipynb`, карточка бинарников.
  - `Review`: виртуализированный `VirtualizedReviewDiffList` с фоновым `Isolate`-расчётом Patience-якорей и word-level диффа, пошаговым раскрытием ханков (`+10` / `↑10`), выделением текста, горизонтальной прокруткой, гранулярным `Accept` / `Revert` по файлам и ханкам, визуальным Image Diff (`Side-by-Side` / `Slider`) и `Agent Edits` с `M`/`U`/`D`.
  - `Git`: ветки (переключение/создание/удаление), `Fetch`, `Pull`, `Push`, `Stash` / `Pop`, `Stage` / `Unstage` / `Discard`, встроенный diff, `Recent Commits`, генерация commit message и `git worktree`.
  - `Terminal`: нативный интерактивный `AnsiTerminalView` (SGR-цвета 16/256/RGB, `\r`, `\x1b[2J`, `Ctrl+C`/`D`/`L`/`Z`/`V`, `Tab`, стрелки) и Split-режим терминалов.
  - `Sidecars`: нативный **Android Device Hub** (`adb` устройства, AVD, зеркалирование экрана с тапами и Back/Home/Recents) и **Compose Preview** (`@Preview` рендер через `android preview render`).
- **Интеграция с ОС и многооконность:**
  - Бесшовное frameless-окно на Windows (`WM_NCCALCSIZE`, DWM-тени, Aero Snap, плавный ресайз), системный трей с заморозкой тикеров, Drag-and-Drop (`WM_DROPFILES`), `Ctrl+V` скриншотов/файлов из буфера обмена.
  - Запуск независимых окон с отдельными воркспейсами (`Ctrl+Shift+N` или `--workspace <uri>`).

## Структура проекта

```text
AgyClient/
├── lib/
│   ├── main.dart                               # Точка входа, --workspace, кэширование тем Material 3 / kequi
│   ├── core/
│   │   ├── agy_controller.dart                 # Состояние приложения, стримы, RPC, Git, трей, классификация файлов
│   │   ├── agy_ffi.dart                        # Dart FFI-обёртка над agy_core
│   │   ├── models.dart                         # Модели шагов, чеклистов, диффов, квот, MCP, настроек
│   │   └── update_checker.dart                 # Проверка релизов, changelog и управление standalone language_server
│   └── ui/
│       ├── app_shell.dart                      # Каркас окна, сайдбар, перетаскиваемый разделитель панелей
│       ├── theme.dart                          # Темы Material Design 3 Expressive (kequi) + TooltipTheme
│       ├── pages/
│       │   ├── chat_page.dart                  # Лента диалога, композер, @-упоминания, /-команды, поиск Ctrl+F
│       │   ├── extensions_page.dart            # MCP, плагины, Marketplace, скиллы, хуки, субагенты, автоматизации
│       │   ├── inspector_panel.dart            # Правая панель: Overview, Swarm, Files, Review, Git, Terminal, Sidecars
│       │   ├── settings_page.dart              # Настройки клиента, аккаунты, бэкенд LS, SSH, логи
│       │   ├── terminal_page.dart              # Полноэкранный терминал
│       │   └── workspace_page.dart             # Управление рабочими пространствами
│       └── widgets/
│           ├── account_switcher_popover.dart   # Переключатель профилей и квот
│           ├── ansi_terminal_view.dart         # Нативный интерактивный ANSI/VT100 терминал
│           ├── chat_step_card.dart             # Карточки шагов, чеклисты, подтверждения, превью вложений
│           ├── code_syntax.dart                # Patience + LCS дифф, word-diff, VirtualizedReviewDiffList
│           ├── command_palette_dialog.dart     # Командная палитра Ctrl+K
│           ├── composer_popovers.dart          # Поповеры композера
│           ├── editor_tools.dart               # CodeEditingController, grep, символы, hunk-revert, Image Diff
│           ├── markdown_view.dart              # Markdown-рендерер, таблицы, чипы файлов, изображения
│           ├── model_picker_popover.dart       # Выбор модели, уровня усилий и flyout View Usage
│           ├── permission_picker_popover.dart  # Выбор политики разрешений (Request Review / Auto / Turbo)
│           ├── popover_motion.dart             # Анимации поповеров
│           ├── rich_renderers.dart             # Нативные рендереры LaTeX (AST) и Mermaid (Canvas)
│           ├── sidecar_panel.dart              # Нативные панели Android Device Hub и Compose Preview
│           ├── split_chat_pane.dart            # Панель Split View и /btw с выбором модели
│           ├── swarm_panel.dart                # Swarm UI: Overview, Message Board, Screenshot Timeline
│           └── work_steps_group.dart           # Компактные сворачиваемые фазы работы (update_focus / Worked for Xs)
├── rust/
│   └── src/
│       ├── lib.rs                              # C-ABI FFI-экспорты (agy_core)
│       ├── service.rs                          # Tokio runtime, очередь событий, управление стримами
│       ├── server.rs                           # Запуск language_server, Win32 Job Object (kill-on-close)
│       ├── connect.rs                          # ConnectRPC v1 клиент (HTTPS/HTTP2, unary и streaming)
│       ├── config.rs                           # Настройки клиента, поиск управляемых версий LS, профили
│       ├── clipboard.rs                        # Нативная работа с буфером обмена (изображения и пути файлов)
│       ├── alpha_patch.rs                      # Управление copy-on-write патчами локального кэша LS
│       └── error.rs                            # Типы ошибок ядра
├── windows/
│   └── runner/
│       ├── win32_window.h / .cpp               # Frameless WM_NCCALCSIZE, WM_NCHITTEST, плавный ресайз
│       ├── flutter_window.h / .cpp             # System Tray (Shell_NotifyIconW), Drag-and-Drop (WM_DROPFILES)
│       └── main.cpp                            # Инициализация Win32-раннера
├── packages/
│   └── kequi/                                  # Локальный UI-пакет Material Design 3 Expressive (AGPL-3.0)
├── docs/
│   ├── ARCHITECTURE.md                         # Архитектура клиента, FFI и ConnectRPC
│   └── DEVELOPMENT.md                          # Настройка окружения, сборка и отладка
├── CONTRIBUTING.md                             # Правила участия и чеклист перед PR
└── test/
    └── widget_test.dart                        # Виджет- и юнит-тесты
```

## Горячие клавиши

| Комбинация | Действие |
| :--- | :--- |
| `Ctrl+K` | Открыть командную палитру |
| `Ctrl+N` | Новый диалог |
| `Ctrl+Shift+N` | Открыть новое окно приложения |
| `Ctrl+B` | Скрыть / показать левый сайдбар |
| `Ctrl+\` | Скрыть / показать правый инспектор |
| `Ctrl+J` | Открыть терминал в инспекторе |
| `Ctrl+Shift+O` | Открыть `Overview` в инспекторе |
| `Ctrl+F` | Поиск по текущему диалогу |
| `Ctrl+,` | Открыть настройки |

## Быстрый старт (Windows)

Требования: Flutter SDK, Rust toolchain (`stable-x86_64-pc-windows-msvc`), Visual Studio Build Tools (C++ + CMake).

```powershell
# 1. Проверить и собрать Rust-ядро
cd rust
cargo +stable-x86_64-pc-windows-msvc clippy --all-targets -- -D warnings
cargo +stable-x86_64-pc-windows-msvc test --lib
cargo +stable-x86_64-pc-windows-msvc build --release

# 2. Проверить и собрать Flutter-приложение
cd ..
flutter pub get
flutter analyze
flutter test test/widget_test.dart -r expanded
if (Test-Path "build\flutter_assets") { Remove-Item -Recurse -Force "build\flutter_assets" }
flutter build windows
```

`windows/CMakeLists.txt` автоматически копирует `rust/target/release/agy_core.dll` рядом с `build/windows/x64/runner/Release/agy_client.exe`. Подробнее о настройке окружения и других платформах см. [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) и [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).
