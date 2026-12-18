# Архитектура Repultion

## Общая схема

Repultion состоит из двух слоёв, соединённых через C-ABI FFI:

```text
Flutter UI (Dart, Material Design 3 Expressive / kequi)
    │
    │  dart:ffi (agy_core) + опрос очереди событий / async RPC
    ▼
Rust Core (rust/src/lib.rs, service.rs, connect.rs, server.rs)
    │
    │  HTTP / HTTPS ConnectRPC v1 + x-codeium-csrf-token (схема по логу порта)
    ▼
language_server (standalone binary, управляется жизненным циклом ядра)
```

## 1. Rust-ядро (`rust/src/`)

- **`server.rs`**: поиск установленного или управляемого `language_server`, запуск процесса с `--standalone --override_ide_name antigravity --subclient_type hub --https_server_port 0 --app_data_dir antigravity --enable_sidecars`. Парсер `parse_listening_endpoint` извлекает одновременно порт и схему (`http://` для `language_server >= 2.42.0` или `https://` для более ранних версий). На Windows дочерний процесс привязывается к Win32 Job Object (`JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE`), на Linux в `pre_exec` на постоянном worker-потоке Tokio устанавливается `PR_SET_PDEATHSIG(SIGKILL)`, чтобы гарантированно завершать сервер при закрытии или падении клиента. На macOS при штатной остановке Repultion завершает группу процессов `language_server`, однако при аварийном завершении клиента (в том числе через `SIGKILL`) сервер и его дочерние процессы могут остаться запущенными, так как защита через `PR_SET_PDEATHSIG` доступна только на Linux.
- **`connect.rs`**: локальный HTTP/HTTPS клиент ConnectRPC v1 (`ConnectClient::new_with_scheme`). Поддерживает unary JSON (`application/json`) и server-streaming (`application/connect+json` с 5-байтовым фреймингом `[flags:1][len:4 BE]`).
- **`service.rs`**: Tokio runtime, диспетчер асинхронных RPC-вызовов, подписок (`StreamAgentStateUpdates`, `JetboxSubscribeToSummaries`, `StreamTerminalOutput`, `WatchVersionControlState`) и пул параллельных воркеров `language_server` по профилям аккаунтов (`pool_start_worker_async`, `pool_rpc_async`, `pool_start_stream`, `pool_stop_all`) для **Repultion Cluster**.
- **`diag_log.rs`**: персистентное диагностическое логирование с ротацией (2 MiB) и нативный watchdog зависаний UI (`agy-watchdog`, `[UI_FREEZE]` / `[SLOW_FFI]`).
- **`config.rs`**: хранение настроек клиента (`ClientSettings`, включая `plannerMode` для `Planning` / `Fast`), изоляция профилей аккаунтов (отдельный `USERPROFILE`/`HOME` с `AGY_CLI_FORCE_FILE_TOKEN_STORAGE=1` для файла `jetski-standalone-oauth-token` при общем `--gemini_dir` для чатов, проектов, MCP и скиллов) и синхронизация `userSettings` с `~/.gemini/config/config.json`.
- **`clipboard.rs`**: чтение медиа из буфера обмена реализовано только на Windows. Для вставки скриншотов и файлов по `Ctrl+V` используются `CF_HDROP`, `PNG` и `CF_DIB`.

## 2. Состояние и модели (`lib/core/`)

- **`models.dart`**:
  - `ChatStep`: разбор шагов траектории (`userInput`, `plannerResponse`, `runCommand`, `viewFile`, `codeAction`, `search`, `mcpTool`, `notifyUser`, `taskBoundary`, `updateSteps`, `updateFocus`).
  - `PendingAttachment`: медиа-вложения в формате `exa.codeium_common_pb.Media` (`mimeType`, `inlineData`, `description`) и кэш `decodeBase64Cached` для UI.
  - `ProjectItem` и `ConversationSummary`: фильтрация внутренних/служебных траекторий (`isHiddenFromSidebar`, `isInternalProject`).
- **`agy_controller.dart`**:
  - Единый `ChangeNotifier` с `SplayTreeMap<int, ChatStep>` и покадровым кэшированием списков (`activeSteps`, `splitSteps`, `visibleProjects`).
  - Параллельный опрос `GetAuthStatus` и `GetUserStatus` при подключении (с определением тарифа `Ultra` / `Pro` по `userTier` и фоновой загрузкой квот `RetrieveUserQuotaSummary`), автоповторы загрузки моделей и стандартный OAuth `Login({})` без дублирования вкладок браузера.
  - Оптимистичная отправка сообщений и вложений, сохранение режима `Planning` / `Fast` (`plannerMode`), агрегация токенов хода (`turnTokenUsageForStep`), прямое обновление квот `refreshQuota(forceRefresh: true)`.
  - Полноценный Git-клиент поверх `git` CLI и RPC (`Fetch`, `Pull`, `Push`, ветки, `Discard`, `Stash`, `git log`, `git worktree`).
- **`account_harness.dart` + `diag_reporter.dart`**:
  - `AccountHarnessOrchestrator`: мультиаккаунтная оркестрация (`Auto-Split`, `Custom`, `Broadcast`), режимы изоляции (`Read-Only`, изолированные `Git Worktrees` с merge/cleanup, `Shared`), pre-flight проверка `GetAuthStatus` и квот, проброс `effectivePermissionPreset` и обработка `WAITING`, авто-переброс (`Auto-failover`) при 429/таймаутах, auto-sleep простаивающих воркеров и сохранение истории запусков (`cluster_history.json`).
  - `diag_reporter.dart`: единая запись пойманных ошибок (`reportCaughtError`) в `agy_client.log` с 5-секундной дедупликацией; отсутствие тихих `catch` контролируется тестом `no_silent_catches_test.dart`.

## 3. Интерфейс (`lib/ui/`)

- **`app_shell.dart`**: трёхколоночный каркас с плавным перетаскиваемым разделителем на `ValueNotifier` (без лишних перестроек дерева при ресайзе), поиском по проектам и диалогам, модальными настройками и `SplitChatPane` для `/btw`.
- **`chat_page.dart`**: виртуализированная обратная лента, группировка шагов по фазам `update_focus` (`WorkStepsGroupCard` с 1-секундным таймером), живые карточки `update_steps`, раскрываемый список `N files changed` для каждого хода, поиск `Ctrl+F`, предпросмотр картинок по клику.
- **`inspector_panel.dart` + `inspector_wp10_{overview,review,files,git}.dart` + `code_syntax.dart` + `editor_tools.dart`**:
  - `Overview`: `Context Window`, быстрая навигация, `Side Questions`, `Background Tasks`, `Goals`, `Artifacts`.
  - `Review`: `VirtualizedReviewDiffList` (один `CustomScrollView` со `SliverList.builder` на файл), фоновый расчёт диффов в `Isolate.run` (`computeUnifiedDiffAsync`) через Patience-якоря и плоский `Int32List` LCS, word-level подсветка, `SelectionArea`, горизонтальный скролл без вложенных `ScrollView`, гранулярный `Accept`/`Revert` по файлам и ханкам, `VisualImageDiffCard`.
  - `Files`: `CodeEditingController` с подсветкой синтаксиса, автоотступами, скобками, `Find & Replace`, полнотекстовым `grep`, поиском символов и Split-просмотром.
  - `Terminal`: `AnsiTerminalView` с разбором SGR-цветов и прямой передачей клавиш в PTY.
  - `Sidecars`: `NativeSidecarsPanel` (Android Device Hub через `adb` / `emulator` и Compose `@Preview` через `android preview render`).
