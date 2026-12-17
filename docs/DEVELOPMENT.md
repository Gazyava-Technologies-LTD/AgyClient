# Разработка и сборка

## Необходимые инструменты

### Общие
- [Flutter SDK](https://docs.flutter.dev/get-started/install) (в CI используется Flutter 3.50.3 с Dart 3.14.3)
- [Rust](https://rustup.rs/) (`rustup` + `cargo` + `clippy`)
- Git

### Windows
- Visual Studio 2022 или Build Tools for Visual Studio с рабочей нагрузкой **Desktop development with C++** (включая MSVC и CMake).
- Для сборки Rust-ядра используется toolchain `stable-x86_64-pc-windows-msvc`:
  ```powershell
  rustup toolchain install stable-x86_64-pc-windows-msvc
  ```

### Linux / macOS
- Стандартный C/C++ тулчейн (`clang`, `cmake`, `ninja-build`, `pkg-config`, GTK3 dev-пакеты на Linux; Xcode Command Line Tools на macOS).

### Опционально (для панели Sidecars)
- `adb` и `emulator` (Android SDK Platform-Tools / Emulator) в `PATH` — для **Android Device Hub**.
- `android` CLI в `PATH` — для рендера **Compose Preview**.

## Сборка и запуск в режиме разработки

1. Соберите нативную библиотеку Rust:
   ```powershell
   cd rust
   cargo +stable-x86_64-pc-windows-msvc build --release
   cd ..
   ```
2. Установите зависимости Dart/Flutter и запустите приложение:
   ```powershell
   flutter pub get
   flutter run -d windows
   ```

## Локальный `language_server`

Для работы клиента требуется совместимый бинарник `language_server` (или установленный официальный Antigravity, или скачанный через встроенный менеджер версий в `Settings → Application → Language Server`).

При первом запуске клиент автоматически ищет бинарник в стандартных путях установки и в каталоге, указанном в `Settings → Application → Backends folder`. Для работы с отдельным воркспейсом из CLI можно передать:

```powershell
agy_client.exe --workspace file:///path/to/project
```

## Проверки качества

Перед отправкой изменений в репозиторий выполните:

```powershell
# Rust
cd rust
cargo +stable-x86_64-pc-windows-msvc clippy --all-targets -- -D warnings
cargo +stable-x86_64-pc-windows-msvc test --lib
cargo +stable-x86_64-pc-windows-msvc build --release
cd ..

# Flutter / Dart
flutter analyze
flutter test -r expanded
cd packages/kequi
flutter pub get
flutter analyze
flutter test
cd ../..
```

Если в релизной сборке под Windows добавлялись или менялись иконки Material, перед `flutter build windows` удалите кэш `build/flutter_assets`, чтобы `--tree-shake-icons` пересобрал шрифт иконок.
