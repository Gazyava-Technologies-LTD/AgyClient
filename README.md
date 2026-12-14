# AgyClient

Нативный десктопный клиент Antigravity на **Rust + Flutter + Material Design 3 (`kequi`)**, работающий поверх немодифицированного локального `language_server` через ConnectRPC v1 (HTTPS/HTTP2).

## Архитектура

- `rust/` (`agy_core`, `cdylib` + `rlib`) — запуск и жизненный цикл `language_server`, генерация CSRF-токена, loopback HTTPS/HTTP2 ConnectRPC v1 клиент (unary JSON и server-streaming `application/connect+json`), буфер логов, настройки клиента и C-ABI FFI.
- `lib/` — Flutter desktop UI (Windows, Linux, macOS) на базе `packages/kequi`:
  - **Chat** — список бесед, стриминг шагов траектории (`StreamAgentStateUpdates`), сворачиваемые блоки размышлений, карточки инструментов, подтверждения действий, выбор модели и квоты, панель диффов, форк и экспорт в Markdown.
  - **Files & Git** — дерево файлов, поиск, просмотр/редактирование с сохранением, Git/VCS-статус, stage/unstage, генерация commit message и коммит.
  - **Terminal** — встроенные PTY-сессии через `language_server` (`CreateTerminal`, `StreamTerminalOutput`, `SendTerminalInput`).
  - **Tools** — управление MCP-серверами, плагинами, скиллами, правилами, воркфлоу, триггерами и sidecar-процессами.
  - **Settings & Diagnostics** — авторизация, управление процессом `language_server`, живые логи и настройки темы Material 3 / `kequi`.

## Сборка (Windows)

```powershell
# 1. Собрать Rust-ядро
cd rust
cargo +stable-x86_64-pc-windows-msvc test
cargo +stable-x86_64-pc-windows-msvc build --release

# 2. Проверить и собрать Flutter-приложение
cd ..
flutter pub get
flutter analyze
flutter test
flutter build windows
```

`windows/CMakeLists.txt` автоматически копирует `rust/target/release/agy_core.dll` рядом с `agy_client.exe`.
