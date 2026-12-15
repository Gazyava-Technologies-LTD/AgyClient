import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'agy_ffi.dart';
import 'models.dart';

class AgyController extends ChangeNotifier {
  AgyController({AgyCoreBackend? backend})
      : _backend = backend ?? AgyCoreFfi.loadOrMock();

  final AgyCoreBackend _backend;

  Timer? _pollTimer;
  Timer? _followupTimer;
  Timer? _watchdogTimer;
  int _consecutiveHeartbeatFailures = 0;
  final List<DateTime> _recentCrashRestarts = [];
  bool _manualStop = false;
  bool _disposed = false;
  int _rpcSeq = 0;
  final Map<String, Completer<Map<String, dynamic>>> _pendingRpcs = {};

  // Server & settings
  ServerStatus _serverStatus = const ServerStatus();
  ClientSettings _settings = const ClientSettings();
  String? _discoveredBinaryPath;
  final List<String> _logs = [];

  // Auth, profile & models
  AuthStatus _authStatus = const AuthStatus();
  String? _loginUrl;
  bool _loginInProgress = false;
  bool _loginCancelledByUser = false;
  String? _autoLoginProfileId;
  List<ModelOption> _models = const [];
  List<ModelModeOption> _modelModes = const [];
  String _plannerMode = 'planning'; // planning | fast
  ProjectItem? _draftProject;
  String _globalPermissionPreset = 'AGENT_PERMISSION_PRESET_AUTO';
  String? _localPermissionPreset;
  Map<String, dynamic> _quotaRaw = const {};
  List<QuotaSummaryGroup> _quotaGroups = const [];
  Map<String, dynamic> _permissionSettingsRaw = const {};
  GeminiUserSettings _geminiUserSettings = const GeminiUserSettings();
  RemoteControlInfo _remoteControlInfo = const RemoteControlInfo();
  List<CloudEnvironmentInfo> _cloudEnvironments = const [];
  String? _cloudUnavailableReason;
  List<String> _wslDistros = const [];
  PatchStatusReport _patchStatus = const PatchStatusReport();
  BackendUpdateStatus _backendUpdateStatus = const BackendUpdateStatus();
  String? _inAppNotice;
  Timer? _noticeTimer;
  int _lastWaitingStepIndex = -1;

  // Conversations, projects & active trajectory
  List<ProjectItem> _projects = const [];
  List<ConversationSummary> _conversations = const [];
  final Map<String, ConversationSummary> _streamedSummaries = {};
  final Map<String, ConversationSummary> _sessionCloudConversations = {};
  String? _activeCascadeId;
  final Map<int, ChatStep> _activeSteps = {};
  final Map<int, StepTokenUsage> _stepTokenUsage = {};
  final Map<String, ({int maxStep, StepTokenUsage usage})> _genCallUsage = {};
  final Map<String, String> _draftTexts = {};
  final Map<String, List<PendingAttachment>> _draftAttachments = {};
  String _activeRunStatus = '';
  bool _activeFullyIdle = true;
  ContextUsage? _activeContextUsage;
  String _activeExecutionStatus = '';
  List<FileDiffItem> _activeDiffs = const [];
  List<SlashCommandItem> _slashCommands = const [];

  // Workspaces, files & VCS
  List<String> _trackedWorkspaces = const [];
  String? _currentDirUri;
  List<WorkspaceEntry> _dirEntries = const [];
  String? _openedFileUri;
  String _openedFileContent = '';
  bool _openedFileDirty = false;
  List<String> _searchResults = const [];
  VcsState _vcsState = const VcsState();

  // Terminals
  final Map<String, TerminalSession> _terminals = {};
  String? _activeTerminalId;

  // MCP, Customizations & Plugins
  List<McpServerItem> _mcpServers = const [];
  List<CustomizationItem> _skills = const [];
  List<CustomizationItem> _rules = const [];
  List<CustomizationItem> _workflows = const [];
  List<PluginItem> _plugins = const [];
  List<Map<String, dynamic>> _triggers = const [];
  List<Map<String, dynamic>> _sidecars = const [];

  // UI feedback
  String? _lastError;
  bool _busy = false;

  // Getters
  bool get isNativeLoaded => _backend.isNativeLoaded;
  String? get nativeLoadError => _backend.loadError;
  ServerStatus get serverStatus => _serverStatus;
  ClientSettings get settings => _settings;
  String? get discoveredBinaryPath => _discoveredBinaryPath;
  List<String> get logs => List.unmodifiable(_logs);
  AuthStatus get authStatus => _authStatus;
  String? get loginUrl => _loginUrl;
  bool get loginInProgress => _loginInProgress;

  List<AccountProfile> get accounts {
    AccountProfile? defaultProfile;
    final rawIsolated = <AccountProfile>[];
    final seenIds = <String>{};

    for (final a in _settings.accounts) {
      if (a.id == 'default' || !a.isolated) {
        defaultProfile ??= AccountProfile(
          id: 'default',
          appDataDir: 'antigravity',
          email: a.email,
          userName: a.userName,
          planName: a.planName,
          isPro: a.isPro,
          label: a.label.isNotEmpty ? a.label : 'Default',
          isolated: false,
        );
      } else if (a.isolated && seenIds.add(a.id)) {
        rawIsolated.add(a);
      }
    }

    defaultProfile ??= AccountProfile(
      id: 'default',
      appDataDir: 'antigravity',
      email: _settings.activeAccountId == 'default' ? _authStatus.userEmail : '',
      userName: _settings.activeAccountId == 'default' ? _authStatus.userName : '',
      planName: _settings.activeAccountId == 'default' ? _authStatus.planName : '',
      isPro: _settings.activeAccountId == 'default' ? _authStatus.isPro : false,
      label: 'Default',
      isolated: false,
    );

    // Deduplicate isolated profiles by email (preferring default or active profile)
    // and drop stale empty non-active isolated profiles.
    final seenEmails = <String>{};
    if (defaultProfile.email.trim().isNotEmpty) {
      seenEmails.add(defaultProfile.email.trim().toLowerCase());
    }

    final isolatedProfiles = <AccountProfile>[];
    for (final a in rawIsolated) {
      final emailKey = a.email.trim().toLowerCase();
      if (emailKey.isEmpty) {
        if (a.id == _settings.activeAccountId) {
          isolatedProfiles.add(a);
        }
        continue;
      }
      if (seenEmails.contains(emailKey)) {
        continue;
      }
      seenEmails.add(emailKey);
      isolatedProfiles.add(a);
    }

    return [defaultProfile, ...isolatedProfiles];
  }

  AccountProfile get activeAccount {
    final list = accounts;
    for (final a in list) {
      if (a.id == _settings.activeAccountId) return a;
    }
    return list.first;
  }

  List<AccountProfile> get sortedAccounts {
    final copy = List<AccountProfile>.from(accounts);
    final activeId = activeAccount.id;
    copy.sort((a, b) {
      if (a.isPro != b.isPro) return a.isPro ? -1 : 1;
      if (a.id == activeId) return -1;
      if (b.id == activeId) return 1;
      return a.displayTitle.toLowerCase().compareTo(b.displayTitle.toLowerCase());
    });
    return copy;
  }

  List<AccountProfile> get proAccounts =>
      accounts.where((a) => a.isPro).toList();
  List<ModelOption> get models => _models;
  List<ModelModeOption> get modelModes => _modelModes;
  String get plannerMode => _plannerMode;
  String get executionMode => _settings.executionMode;
  bool get isCloudMode => _settings.executionMode == 'cloud';
  bool get isKnowledgeLayout => _settings.interfaceLayout == 'knowledge';
  bool get cloudAvailable => true;
  List<CloudEnvironmentInfo> get cloudEnvironments => _cloudEnvironments;
  String? get cloudUnavailableReason => _cloudUnavailableReason;
  GeminiUserSettings get geminiUserSettings => _geminiUserSettings;
  RemoteControlInfo get remoteControlInfo => _remoteControlInfo;
  List<String> get wslDistros => _wslDistros;
  PatchStatusReport get patchStatus => _patchStatus;
  BackendUpdateStatus get backendUpdateStatus => _backendUpdateStatus;
  String? get inAppNotice => _inAppNotice;
  ProjectItem? get draftProject => _draftProject;
  String get globalPermissionPreset => _globalPermissionPreset;
  String get effectivePermissionPreset =>
      _localPermissionPreset ?? _globalPermissionPreset;
  Map<String, dynamic> get quotaRaw => _quotaRaw;
  List<QuotaSummaryGroup> get quotaGroups => _quotaGroups;
  Map<String, dynamic> get userSettingsRaw => _geminiUserSettings.toJsonPatch();
  Map<String, dynamic> get permissionSettingsRaw => _permissionSettingsRaw;
  List<ProjectItem> get projects => _projects;
  List<ProjectItem> get visibleProjects => _projects
      .where(
        (p) =>
            p.id != 'outside-of-project' &&
            p.name.toLowerCase() != 'outside of project',
      )
      .toList();
  List<ConversationSummary> get conversations => _conversations;
  String? get activeCascadeId => _activeCascadeId;
  List<ChatStep> get activeSteps {
    final keys = _activeSteps.keys.toList()..sort();
    return [for (final k in keys) _activeSteps[k]!];
  }

  String get activeRunStatus => _activeRunStatus;
  bool get activeIsRunning =>
      !_activeFullyIdle || _activeRunStatus.contains('RUNNING');
  ContextUsage? get activeContextUsage => _activeContextUsage;
  StepTokenUsage? tokenUsageForStep(int stepIndex) => _stepTokenUsage[stepIndex];

  /// Aggregates token usage across all LLM calls in the current turn
  /// (from the preceding `userInput` step up to [stepIndex] inclusive).
  StepTokenUsage? turnTokenUsageForStep(int stepIndex) {
    if (_genCallUsage.isEmpty) return _stepTokenUsage[stepIndex];

    var turnStart = -1;
    for (final entry in _activeSteps.entries) {
      if (entry.key < stepIndex &&
          entry.value.kind == ChatStepKind.userInput &&
          entry.key > turnStart) {
        turnStart = entry.key;
      }
    }

    StepTokenUsage? sum;
    for (final rec in _genCallUsage.values) {
      if (rec.maxStep > turnStart && rec.maxStep <= stepIndex) {
        sum = sum == null ? rec.usage : (sum + rec.usage);
      }
    }
    return sum ?? _stepTokenUsage[stepIndex];
  }

  String _draftKey(String? cascadeId) => cascadeId ?? '__new__';

  String getDraftText(String? cascadeId) => _draftTexts[_draftKey(cascadeId)] ?? '';

  void setDraftText(String? cascadeId, String text) {
    final key = _draftKey(cascadeId);
    if (text.isEmpty) {
      _draftTexts.remove(key);
    } else {
      _draftTexts[key] = text;
    }
  }

  List<PendingAttachment> getDraftAttachments(String? cascadeId) =>
      List<PendingAttachment>.from(_draftAttachments[_draftKey(cascadeId)] ?? const []);

  void setDraftAttachments(String? cascadeId, List<PendingAttachment> items) {
    final key = _draftKey(cascadeId);
    if (items.isEmpty) {
      _draftAttachments.remove(key);
    } else {
      _draftAttachments[key] = List<PendingAttachment>.from(items);
    }
  }

  void clearDraft(String? cascadeId) {
    final key = _draftKey(cascadeId);
    _draftTexts.remove(key);
    _draftAttachments.remove(key);
  }

  String get activeExecutionStatus => _activeExecutionStatus;
  List<FileDiffItem> get activeDiffs => _activeDiffs;
  List<SlashCommandItem> get slashCommands => _slashCommands;
  List<String> get trackedWorkspaces => _trackedWorkspaces;
  String? get currentDirUri => _currentDirUri;
  List<WorkspaceEntry> get dirEntries => _dirEntries;
  String? get openedFileUri => _openedFileUri;
  String get openedFileContent => _openedFileContent;
  bool get openedFileDirty => _openedFileDirty;
  List<String> get searchResults => _searchResults;
  VcsState get vcsState => _vcsState;
  List<TerminalSession> get terminals => _terminals.values.toList();
  String? get activeTerminalId => _activeTerminalId;
  TerminalSession? get activeTerminal =>
      _activeTerminalId == null ? null : _terminals[_activeTerminalId];
  List<McpServerItem> get mcpServers => _mcpServers;
  List<CustomizationItem> get skills => _skills;
  List<CustomizationItem> get rules => _rules;
  List<CustomizationItem> get workflows => _workflows;
  List<PluginItem> get plugins => _plugins;
  List<Map<String, dynamic>> get triggers => _triggers;
  List<Map<String, dynamic>> get sidecars => _sidecars;
  String? get lastError => _lastError;
  bool get busy => _busy;

  ModelOption? get selectedModelOption {
    if (_models.isEmpty) return null;
    final sel = _settings.selectedModel;
    if (sel != null && sel.isNotEmpty) {
      for (final m in _models) {
        if (m.id == sel || m.label == sel) return m;
      }
    }
    for (final m in _models) {
      if (m.isRecommended && !m.disabled) return m;
    }
    return _models.firstWhere((m) => !m.disabled, orElse: () => _models.first);
  }

  Map<String, dynamic> readClipboardMediaSync() => _backend.readClipboardMedia();

  void refreshPatchStatus() {
    try {
      final raw = _backend.getPatchStatus();
      if (raw.isNotEmpty) {
        _patchStatus = PatchStatusReport.fromJson(raw);
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<({int count, int bytes})> scanTaskLogs() async {
    var count = 0;
    var bytes = 0;
    final home = Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'];
    if (home == null || home.isEmpty) return (count: 0, bytes: 0);
    final sep = Platform.pathSeparator;
    final brainDir = Directory('$home$sep.gemini${sep}antigravity${sep}brain');
    if (!await brainDir.exists()) return (count: 0, bytes: 0);
    try {
      await for (final conv in brainDir.list()) {
        if (conv is! Directory) continue;
        final tasksDir = Directory('${conv.path}$sep.system_generated${sep}tasks');
        if (!await tasksDir.exists()) continue;
        await for (final f in tasksDir.list()) {
          if (f is File &&
              f.uri.pathSegments.last.startsWith('task-') &&
              f.uri.pathSegments.last.endsWith('.log')) {
            count++;
            try {
              bytes += await f.length();
            } catch (_) {}
          }
        }
      }
    } catch (_) {}
    return (count: count, bytes: bytes);
  }

  Future<({int count, int bytes})> cleanTaskLogs() async {
    var count = 0;
    var bytes = 0;
    final home = Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'];
    if (home == null || home.isEmpty) return (count: 0, bytes: 0);
    final sep = Platform.pathSeparator;
    final brainDir = Directory('$home$sep.gemini${sep}antigravity${sep}brain');
    if (!await brainDir.exists()) return (count: 0, bytes: 0);
    try {
      await for (final conv in brainDir.list()) {
        if (conv is! Directory) continue;
        final tasksDir = Directory('${conv.path}$sep.system_generated${sep}tasks');
        if (!await tasksDir.exists()) continue;
        await for (final f in tasksDir.list()) {
          if (f is File &&
              f.uri.pathSegments.last.startsWith('task-') &&
              f.uri.pathSegments.last.endsWith('.log')) {
            try {
              final len = await f.length();
              await f.delete();
              count++;
              bytes += len;
            } catch (_) {}
          }
        }
      }
    } catch (_) {}
    return (count: count, bytes: bytes);
  }

  Future<void> _checkServerHealth() async {
    if (_disposed || _manualStop || !_serverStatus.isRunning) return;
    try {
      await rpc(
        'Heartbeat',
        const {},
        kLanguageServerService,
        const Duration(seconds: 5),
      );
      _consecutiveHeartbeatFailures = 0;
    } catch (_) {
      if (_disposed || _manualStop || !_serverStatus.isRunning) return;
      _consecutiveHeartbeatFailures++;
      if (_consecutiveHeartbeatFailures >= 2 && _settings.autoRestartOnCrash) {
        _consecutiveHeartbeatFailures = 0;
        final now = DateTime.now();
        _recentCrashRestarts.removeWhere(
          (t) => now.difference(t) > const Duration(minutes: 2),
        );
        if (_recentCrashRestarts.length < 3) {
          _recentCrashRestarts.add(now);
          _inAppNotice = 'language_server stopped responding — restarting automatically…';
          notifyListeners();
          startServer();
        } else {
          _lastError =
              'language_server crashed repeatedly (3 times in 2 minutes). Restart manually in Settings.';
          notifyListeners();
        }
      }
    }
  }

  Future<void> checkBackendUpdates() async {
    if (!_serverStatus.isRunning) return;
    try {
      final resp = await rpc(
        'GetUpdateStatus',
        const {},
        kLanguageServerService,
        const Duration(seconds: 10),
      );
      _backendUpdateStatus = BackendUpdateStatus.fromJson(resp);
    } catch (e) {
      _backendUpdateStatus = BackendUpdateStatus(
        checked: true,
        message: 'Update check unavailable on this build ($e)',
      );
    }
    notifyListeners();
  }

  Future<void> applyBackendUpdate() async {
    if (!_serverStatus.isRunning) return;
    try {
      await rpc(
        'ApplyUpdate',
        const {},
        kLanguageServerService,
        const Duration(seconds: 30),
      );
      _inAppNotice = 'Backend update triggered — restarting with active patches…';
      notifyListeners();
      await Future<void>.delayed(const Duration(seconds: 1));
      startServer();
    } catch (e) {
      _lastError = 'ApplyUpdate failed: $e';
      notifyListeners();
    }
  }

  void clearError() {
    _lastError = null;
    notifyListeners();
  }

  void clearInAppNotice() {
    _noticeTimer?.cancel();
    _inAppNotice = null;
    notifyListeners();
  }

  void _triggerNotification({
    required bool isPermission,
    required String message,
  }) {
    final enabled = isPermission
        ? _settings.notifyPermissionPrompt
        : _settings.notifyTaskComplete;
    if (!enabled) return;

    if (_settings.notifySound || _geminiUserSettings.enableSoundsForSpecialEvents) {
      unawaited(SystemSound.play(SystemSoundType.alert));
    }
    _inAppNotice = message;
    _noticeTimer?.cancel();
    _noticeTimer = Timer(const Duration(seconds: 6), () {
      if (!_disposed) {
        _inAppNotice = null;
        notifyListeners();
      }
    });
    notifyListeners();
  }

  void triggerTestNotification() {
    if (_settings.notifySound || _geminiUserSettings.enableSoundsForSpecialEvents) {
      unawaited(SystemSound.play(SystemSoundType.alert));
    }
    _inAppNotice = 'Notifications are active';
    _noticeTimer?.cancel();
    _noticeTimer = Timer(const Duration(seconds: 4), () {
      if (!_disposed) {
        _inAppNotice = null;
        notifyListeners();
      }
    });
    notifyListeners();
  }

  File? _geminiConfigFile() {
    final home = Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'];
    if (home == null || home.isEmpty) return null;
    final sep = Platform.pathSeparator;
    return File('$home$sep.gemini${sep}config${sep}config.json');
  }

  Future<void> loadGeminiUserSettings() async {
    try {
      final file = _geminiConfigFile();
      if (file == null || !await file.exists()) return;
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        final us = decoded['userSettings'];
        if (us is Map<String, dynamic>) {
          _geminiUserSettings = GeminiUserSettings.fromJson(us);
          notifyListeners();
        }
      }
    } catch (_) {}
  }

  Future<void> updateGeminiUserSettings(GeminiUserSettings next) async {
    _geminiUserSettings = next;
    notifyListeners();
    try {
      final file = _geminiConfigFile();
      if (file == null) return;
      await file.parent.create(recursive: true);
      Map<String, dynamic> root = {};
      if (await file.exists()) {
        try {
          final decoded = jsonDecode(await file.readAsString());
          if (decoded is Map<String, dynamic>) {
            root = Map<String, dynamic>.from(decoded);
          }
        } catch (_) {}
      }
      final existingUs = root['userSettings'] is Map<String, dynamic>
          ? Map<String, dynamic>.from(root['userSettings'] as Map<String, dynamic>)
          : <String, dynamic>{};
      existingUs.addAll(next.toJsonPatch());
      root['userSettings'] = existingUs;
      const encoder = JsonEncoder.withIndent('  ');
      await file.writeAsString(encoder.convert(root));
    } catch (e) {
      _lastError = 'Failed to save ~/.gemini/config/config.json: $e';
      notifyListeners();
    }
  }

  Future<void> refreshWslDistros() async {
    if (!Platform.isWindows) return;
    try {
      final res = await Process.run(
        'wsl.exe',
        ['--list', '--quiet'],
        stdoutEncoding: null,
        stderrEncoding: null,
      );
      if (res.exitCode != 0) return;
      final bytes = res.stdout is List<int> ? res.stdout as List<int> : const <int>[];
      if (bytes.isEmpty) return;
      // wsl.exe outputs UTF-16LE on Windows; decode cleanly by stripping null bytes.
      final decoded = String.fromCharCodes(bytes.where((b) => b != 0));
      final distros = decoded
          .split(RegExp(r'[\r\n]+'))
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();
      _wslDistros = distros;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> openWslTerminal(String distro) async {
    if (!Platform.isWindows || distro.isEmpty) return;
    try {
      await Process.start('wt.exe', ['wsl.exe', '-d', distro]);
    } catch (_) {
      try {
        await Process.start('cmd.exe', ['/c', 'start', 'wsl.exe', '-d', distro]);
      } catch (e) {
        _lastError = 'Could not launch WSL terminal for $distro: $e';
        notifyListeners();
      }
    }
  }

  Future<void> openWslFiles(String distro) async {
    if (!Platform.isWindows || distro.isEmpty) return;
    try {
      await Process.start('explorer.exe', ['\\\\wsl.localhost\\$distro']);
    } catch (e) {
      _lastError = 'Could not open WSL folder for $distro: $e';
      notifyListeners();
    }
  }

  Future<void> openSystemNotificationSettings() async {
    try {
      if (Platform.isWindows) {
        await Process.start('explorer.exe', ['ms-settings:notifications']);
      } else if (Platform.isMacOS) {
        await Process.start('open', ['x-apple.systempreferences:com.apple.preference.notifications']);
      } else {
        await Process.start('xdg-open', ['settings://notifications']);
      }
    } catch (_) {}
  }

  Future<void> initialize({String? dataDir}) async {
    try {
      _settings = _backend.init(dataDir: dataDir);
      _discoveredBinaryPath = _backend.discoverBinary();
      _serverStatus = _backend.getServerStatus();
      _logs
        ..clear()
        ..addAll(_backend.getServerLogs());
    } catch (e) {
      _lastError = e.toString();
    }

    unawaited(loadGeminiUserSettings());
    unawaited(refreshWslDistros());

    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(
      const Duration(milliseconds: 33),
      (_) => _pollEvents(),
    );
    _watchdogTimer?.cancel();
    _watchdogTimer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => unawaited(_checkServerHealth()),
    );
    notifyListeners();

    if (_backend.isNativeLoaded && _settings.autoStartServer && !_serverStatus.isRunning) {
      startServer();
    } else if (_serverStatus.isRunning) {
      unawaited(_bootstrapAfterConnect());
    }
  }

  void startServer({String? binaryPath}) {
    _manualStop = false;
    _consecutiveHeartbeatFailures = 0;
    _lastError = null;
    final active = activeAccount;
    try {
      _backend.startServerAsync(
        binaryPath: binaryPath ?? _settings.languageServerPath,
        appDataDir: 'antigravity',
        profileId: active.id,
        isolated: active.isolated,
      );
      _serverStatus = _backend.getServerStatus();
    } catch (e) {
      _lastError = e.toString();
    }
    notifyListeners();
  }

  void stopServer() {
    _manualStop = true;
    try {
      _serverStatus = _backend.stopServer();
      _clearPendingRpcs('Server stopped');
    } catch (e) {
      _lastError = e.toString();
    }
    notifyListeners();
  }

  void updateClientSettings(ClientSettings next) {
    try {
      _settings = _backend.saveClientSettings(next);
      _discoveredBinaryPath = _backend.discoverBinary();
    } catch (e) {
      _lastError = e.toString();
    }
    notifyListeners();
  }

  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic> body = const {},
    String service = kLanguageServerService,
    Duration timeout = const Duration(seconds: 60),
  ]) {
    final rid = 'req_${++_rpcSeq}';
    final completer = Completer<Map<String, dynamic>>();
    _pendingRpcs[rid] = completer;

    try {
      _backend.rpcAsync(rid, service, method, body);
    } catch (e) {
      _pendingRpcs.remove(rid);
      completer.completeError(e);
      return completer.future;
    }

    return completer.future.timeout(
      timeout,
      onTimeout: () {
        _pendingRpcs.remove(rid);
        throw TimeoutException('RPC $method timed out');
      },
    );
  }

  void _pollEvents() {
    final events = _backend.pollEvents();
    if (events.isEmpty) return;

    var shouldNotify = false;
    for (final ev in events) {
      switch (ev.type) {
        case 'serverStatus':
          final rawStatus = ev.raw['status'] as Map<String, dynamic>? ?? const {};
          final prevRunning = _serverStatus.isRunning;
          _serverStatus = ServerStatus.fromJson(rawStatus);
          if (_serverStatus.lastError != null && _serverStatus.lastError!.isNotEmpty) {
            _lastError = _serverStatus.lastError;
          }
          if (!prevRunning && _serverStatus.isRunning) {
            unawaited(_bootstrapAfterConnect());
          }
          shouldNotify = true;

        case 'rpcResult':
          final rid = ev.raw['requestId']?.toString() ?? '';
          final completer = _pendingRpcs.remove(rid);
          if (completer != null && !completer.isCompleted) {
            if (ev.raw['ok'] == true) {
              final data = ev.raw['data'];
              completer.complete(
                data is Map<String, dynamic> ? data : <String, dynamic>{'value': data},
              );
            } else {
              completer.completeError(
                StateError(ev.raw['error']?.toString() ?? 'RPC failed'),
              );
            }
          }

        case 'streamMessage':
          final streamId = ev.raw['streamId']?.toString() ?? '';
          final payload = ev.raw['payload'];
          if (payload is Map<String, dynamic>) {
            _handleStreamMessage(streamId, payload);
            shouldNotify = true;
          }

        case 'streamClosed':
          final streamId = ev.raw['streamId']?.toString() ?? '';
          final err = ev.raw['error']?.toString();
          if (err != null && err.isNotEmpty && streamId == 'agent_state') {
            _lastError = 'Stream $streamId closed: $err';
            shouldNotify = true;
          }

        case 'openExternalUrl':
          final url = ev.raw['url']?.toString() ?? '';
          if (url.isNotEmpty) {
            _loginUrl = url;
            unawaited(_launchExternalUrl(url));
            shouldNotify = true;
          }

        case 'logLine':
          final line = ev.raw['line']?.toString() ?? '';
          if (line.isNotEmpty) {
            if (_logs.length >= 600) {
              _logs.removeAt(0);
            }
            _logs.add(line);
            shouldNotify = true;
          }
      }
    }

    if (shouldNotify) {
      notifyListeners();
    }
  }

  Future<void> _launchExternalUrl(String rawUrl) async {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null) return;
    try {
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (opened) return;
    } catch (_) {}
    try {
      if (Platform.isWindows) {
        await Process.start('rundll32.exe', ['url.dll,FileProtocolHandler', rawUrl]);
      } else if (Platform.isMacOS) {
        await Process.start('open', [rawUrl]);
      } else {
        await Process.start('xdg-open', [rawUrl]);
      }
    } catch (_) {}
  }

  Future<void> _bootstrapAfterConnect() async {
    _busy = true;
    notifyListeners();
    try {
      await Future.wait([
        refreshAuthAndProfile(),
        refreshModels(),
        refreshConversations(),
        refreshWorkspaces(),
        refreshMcpServers(),
        refreshCustomizations(),
        refreshPlugins(),
        refreshTerminals(),
        refreshTriggersAndSidecars(),
        refreshServerSettings(),
      ]);

      // Start live subscriptions for summaries (local + Cloud), MCP, and plugins.
      _backend.startStream(
        'summaries_local',
        kLanguageServerService,
        'JetboxSubscribeToSummaries',
        const {},
      );
      _backend.startStream(
        'summaries_cloud',
        kLanguageServerService,
        'JetboxSubscribeToSummaries',
        const {'backend': 'BACKEND_TYPE_REMOTE_AICODE'},
      );
      _backend.startStream('mcp_states', kLanguageServerService, 'SubscribeToMcpServerStates', {});
      _backend.startStream('plugins', kLanguageServerService, 'SubscribeToPlugins', {});

      // Follow-up refresh after cold-start background hydration in language_server.
      _followupTimer?.cancel();
      _followupTimer = Timer(const Duration(seconds: 3), () {
        if (!_disposed && _serverStatus.isRunning) {
          unawaited(refreshConversations());
          unawaited(refreshMcpServers());
          unawaited(refreshCustomizations());
          unawaited(refreshPlugins());
        }
      });

      // Open active workspace if available.
      final ws = _settings.activeWorkspaceUri ??
          (_trackedWorkspaces.isNotEmpty ? _trackedWorkspaces.first : null);
      if (ws != null && ws.isNotEmpty) {
        unawaited(openWorkspace(ws));
      }
    } catch (e) {
      _lastError = e.toString();
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  // ---------------------------------------------------------------------------
  // Auth, Profile & Quotas
  // ---------------------------------------------------------------------------

  Future<void> refreshAuthAndProfile() async {
    if (!_serverStatus.isRunning) return;
    try {
      final authResp = await rpc('GetAuthStatus');
      String email = '';
      String name = '';
      String plan = '';
      bool isPro = false;
      try {
        final userResp = await rpc('GetUserStatus');
        final us = userResp['userStatus'] as Map<String, dynamic>?;
        email = us?['email']?.toString() ?? '';
        name = us?['name']?.toString() ?? '';
        final planInfo =
            (us?['planStatus']?['planInfo'] as Map<String, dynamic>?) ??
            (us?['planInfo'] as Map<String, dynamic>?) ??
            (userResp['planInfo'] as Map<String, dynamic>?);
        final tier = us?['userTier'] as Map<String, dynamic>?;
        plan = planInfo?['planName']?.toString() ?? '';
        if (plan.isEmpty) {
          plan = tier?['name']?.toString() ?? '';
        }
        final g1Tier = us?['g1Tier']?.toString() ?? '';
        final planLower = '${plan.toLowerCase()} ${g1Tier.toLowerCase()}';
        isPro = us?['pro'] == true ||
            g1Tier.isNotEmpty ||
            planLower.contains('pro') ||
            planLower.contains('ultra') ||
            planLower.contains('enterprise') ||
            planLower.contains('team');
      } catch (_) {}
      _authStatus = AuthStatus.fromAuthResult(
        authResp,
        userEmail: email,
        userName: name,
        planName: plan,
        isPro: isPro,
      );
      _syncActiveAccountProfile();
      try {
        _quotaRaw = await rpc('RetrieveUserQuotaSummary');
        final inner = (_quotaRaw['response'] as Map<String, dynamic>?) ?? _quotaRaw;
        final rawGroups = inner['groups'] as List<dynamic>? ?? const [];
        _quotaGroups = rawGroups
            .whereType<Map<String, dynamic>>()
            .map(QuotaSummaryGroup.fromJson)
            .toList();
      } catch (_) {}
      notifyListeners();

      if (_autoLoginProfileId == activeAccount.id) {
        _autoLoginProfileId = null;
        if (!_authStatus.hasValidAuth && !_loginInProgress) {
          unawaited(startLogin());
        }
      }
    } catch (_) {}
  }

  void _syncActiveAccountProfile() {
    if (!_authStatus.hasValidAuth && _authStatus.userEmail.isEmpty) return;
    final list = List<AccountProfile>.from(accounts);
    var activeId = activeAccount.id;
    final idx = list.indexWhere((a) => a.id == activeId);
    if (idx < 0) return;

    final existing = list[idx];
    final resolvedEmail =
        _authStatus.userEmail.isNotEmpty ? _authStatus.userEmail : existing.email;
    final updated = existing.copyWith(
      email: resolvedEmail,
      userName: _authStatus.userName.isNotEmpty ? _authStatus.userName : existing.userName,
      planName: _authStatus.planName.isNotEmpty ? _authStatus.planName : existing.planName,
      isPro: _authStatus.isPro,
    );
    list[idx] = updated;

    // Deduplicate if the user signed into an email that already belongs to another profile.
    final emailKey = resolvedEmail.trim().toLowerCase();
    if (emailKey.isNotEmpty) {
      final dupIdx = list.indexWhere(
        (a) => a.id != activeId && a.email.trim().toLowerCase() == emailKey,
      );
      if (dupIdx >= 0) {
        final dup = list[dupIdx];
        if (dup.id == 'default') {
          list[dupIdx] = dup.copyWith(
            userName: updated.userName,
            planName: updated.planName,
            isPro: updated.isPro,
          );
          list.removeAt(idx);
          activeId = 'default';
        } else {
          list.removeAt(dupIdx);
        }
      }
    }

    final changed = list.length != _settings.accounts.length ||
        _settings.activeAccountId != activeId ||
        updated.email != existing.email ||
        updated.userName != existing.userName ||
        updated.planName != existing.planName ||
        updated.isPro != existing.isPro;

    if (changed) {
      try {
        _settings = _backend.saveClientSettings(
          _settings.copyWith(
            activeAccountId: activeId,
            accounts: list,
          ),
        );
      } catch (_) {}
    }
  }

  /// Locally switches to a saved account profile without reopening the browser
  /// (each non-default profile stores its own isolated OAuth token file via
  /// `--gemini_dir` + `AGY_CLI_FORCE_FILE_TOKEN_STORAGE=1`).
  Future<void> switchAccount(String accountId) async {
    final list = List<AccountProfile>.from(accounts);
    final target = list.where((a) => a.id == accountId).firstOrNull;
    if (target == null) return;
    if (target.id == activeAccount.id &&
        _serverStatus.isRunning &&
        _autoLoginProfileId != target.id) {
      return;
    }

    _backend.stopStream('agent_state');
    _backend.stopStream('summaries_local');
    _backend.stopStream('summaries_cloud');
    _backend.stopStream('mcp_states');
    _backend.stopStream('plugins');
    _backend.stopStream('vcs_state');
    _clearPendingRpcs('Switching account');

    _authStatus = const AuthStatus();
    _loginUrl = null;
    _loginInProgress = false;
    _models = const [];
    _quotaGroups = const [];
    _quotaRaw = const {};
    _projects = const [];
    _conversations = const [];
    _streamedSummaries.clear();
    _sessionCloudConversations.clear();
    _activeCascadeId = null;
    _activeSteps.clear();
    _stepTokenUsage.clear();
    _genCallUsage.clear();
    _activeDiffs = const [];
    _activeContextUsage = null;
    _activeExecutionStatus = '';
    _localPermissionPreset = null;

    updateClientSettings(
      _settings.copyWith(
        activeAccountId: target.id,
        accounts: list,
      ),
    );
    startServer();
  }

  /// Creates a new isolated local account profile and opens Google OAuth once
  /// so future switches to/from this account happen locally in 1 click.
  Future<void> addAccount({String label = ''}) async {
    final ts = DateTime.now().millisecondsSinceEpoch;
    final id = 'profile_$ts';
    final profile = AccountProfile(
      id: id,
      appDataDir: 'antigravity',
      label: label.isNotEmpty ? label : 'Account ${accounts.length + 1}',
      isolated: true,
    );
    final nextList = [...accounts, profile];
    _autoLoginProfileId = id;
    updateClientSettings(
      _settings.copyWith(
        activeAccountId: id,
        accounts: nextList,
      ),
    );
    await switchAccount(id);
  }

  Future<void> switchToProAccount() async {
    final otherPro = proAccounts
        .where((a) => a.id != activeAccount.id)
        .firstOrNull;
    if (otherPro != null) {
      await switchAccount(otherPro.id);
    } else if (!activeAccount.isPro && !_authStatus.isPro) {
      await addAccount(label: 'Pro');
    }
  }

  Future<void> removeAccount(String accountId) async {
    if (accountId == 'default') return;
    final wasActive = activeAccount.id == accountId;
    final nextList = accounts.where((a) => a.id != accountId).toList();
    final nextActive = wasActive
        ? (nextList.isNotEmpty ? nextList.first.id : 'default')
        : activeAccount.id;
    updateClientSettings(
      _settings.copyWith(
        activeAccountId: nextActive,
        accounts: nextList,
      ),
    );
    if (wasActive) {
      await switchAccount(nextActive);
    }
  }

  Future<void> startLogin({String? loginHintEmail}) async {
    if (!_serverStatus.isRunning) {
      _lastError = 'Start language_server first before signing in.';
      notifyListeners();
      return;
    }
    if (_loginInProgress) {
      _loginCancelledByUser = true;
      try {
        await rpc('CancelLogin');
      } catch (_) {}
    }
    _loginCancelledByUser = false;
    _loginInProgress = true;
    _loginUrl = null;
    _lastError = null;
    notifyListeners();

    try {
      unawaited(
        rpc(
          'Login',
          {'unified': true},
          kLanguageServerService,
          const Duration(minutes: 10),
        ).then((resp) async {
          _authStatus = AuthStatus.fromAuthResult(resp);
          _loginInProgress = false;
          _loginUrl = null;
          notifyListeners();
          await Future.wait([
            refreshAuthAndProfile(),
            refreshModels(),
            refreshConversations(),
          ]);
        }).catchError((Object e) {
          final wasCancelled = _loginCancelledByUser;
          _loginInProgress = false;
          _loginUrl = null;
          final msg = e.toString();
          if (!wasCancelled && !msg.toLowerCase().contains('cancel')) {
            _lastError = msg;
          }
          unawaited(refreshAuthAndProfile());
          notifyListeners();
        }),
      );

      // Poll GetLoginSession to obtain the loopback OAuth URL and open the browser.
      for (var i = 0; i < 25; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 150));
        if (!_loginInProgress || _disposed) break;
        try {
          final sess = await rpc('GetLoginSession');
          final rawUrl = sess['authUrl']?.toString() ?? '';
          if (rawUrl.isNotEmpty) {
            var finalUrl = rawUrl;
            final parsed = Uri.tryParse(rawUrl);
            if (parsed != null) {
              final nextParams = Map<String, String>.from(parsed.queryParameters);
              if (loginHintEmail != null && loginHintEmail.trim().isNotEmpty) {
                nextParams['login_hint'] = loginHintEmail.trim();
              } else {
                nextParams['prompt'] = 'select_account consent';
              }
              finalUrl = parsed.replace(queryParameters: nextParams).toString();
            }
            _loginUrl = finalUrl;
            notifyListeners();
            await _launchExternalUrl(finalUrl);
            break;
          }
        } catch (_) {}
      }
    } catch (e) {
      _loginInProgress = false;
      _lastError = e.toString();
      notifyListeners();
    }
  }

  Future<void> reopenLoginUrl() async {
    final url = _loginUrl;
    if (url != null && url.isNotEmpty) {
      await _launchExternalUrl(url);
    }
  }

  Future<void> cancelLogin() async {
    _loginCancelledByUser = true;
    _autoLoginProfileId = null;
    _loginInProgress = false;
    _loginUrl = null;
    notifyListeners();
    if (_serverStatus.isRunning) {
      try {
        await rpc('CancelLogin');
      } catch (_) {}
    }
    final active = activeAccount;
    if (active.isolated && active.email.isEmpty && !_authStatus.hasValidAuth) {
      await removeAccount(active.id);
    }
  }

  Future<void> submitAuthCode(String code) async {
    if (!_serverStatus.isRunning) return;
    try {
      await rpc('SubmitLoginAuthCode', {'authCode': code.trim()});
      await refreshAuthAndProfile();
      await refreshModels();
    } catch (e) {
      _lastError = e.toString();
      notifyListeners();
    }
  }

  Future<void> logout() async {
    if (!_serverStatus.isRunning) return;
    try {
      await rpc('AuthLogout');
      _authStatus = const AuthStatus();
      notifyListeners();
    } catch (e) {
      _lastError = e.toString();
      notifyListeners();
    }
  }

  // ---------------------------------------------------------------------------
  // Models
  // ---------------------------------------------------------------------------

  Future<void> refreshModels() async {
    if (!_serverStatus.isRunning) return;
    try {
      final resp = await rpc('GetCascadeModelConfigData');
      final list = resp['clientModelConfigs'] as List<dynamic>? ?? const [];
      _models = list
          .whereType<Map<String, dynamic>>()
          .map(ModelOption.fromJson)
          .toList();
      final modes = resp['modelModes'] as List<dynamic>? ?? const [];
      _modelModes = modes
          .whereType<Map<String, dynamic>>()
          .map(ModelModeOption.fromJson)
          .toList();
      notifyListeners();
    } catch (_) {
      try {
        final fallback = await rpc('GetCascadeModelConfigs');
        final list = fallback['clientModelConfigs'] as List<dynamic>? ?? const [];
        _models = list
            .whereType<Map<String, dynamic>>()
            .map(ModelOption.fromJson)
            .toList();
        notifyListeners();
      } catch (_) {}
    }
  }

  void setPlannerMode(String mode) {
    _plannerMode = mode;
    notifyListeners();
  }

  void setExecutionMode(String mode) {
    if (mode != 'local' && mode != 'cloud') return;
    updateClientSettings(_settings.copyWith(executionMode: mode));
  }

  void setDraftProject(ProjectItem? proj) {
    _draftProject = proj;
    if (proj != null && proj.workspaceUris.isNotEmpty) {
      unawaited(openWorkspace(proj.workspaceUris.first));
    }
    notifyListeners();
  }

  Future<void> createProjectFromFolder(String folderPathOrUri, {String? name}) async {
    if (!_serverStatus.isRunning) return;
    final uri = folderPathOrUri.startsWith('file://')
        ? folderPathOrUri
        : pathToFileUri(folderPathOrUri);
    final fsPath = fileUriToPath(uri).replaceAll('\\', '/');
    final derivedName = fsPath
        .split('/')
        .where((s) => s.isNotEmpty)
        .lastOrNull ??
        'Project';
    final projectName = (name != null && name.trim().isNotEmpty)
        ? name.trim()
        : derivedName;

    try {
      await rpc('CreateProject', {
        'project': {
          'name': projectName,
          'projectResources': {
            'resources': [
              {'folderUri': uri},
            ],
          },
        },
      });
    } catch (_) {
      // Fallback: at least register workspace so it is tracked.
    }
    await openWorkspace(uri);
    await refreshConversations();
    final created = visibleProjects
        .where((p) =>
            p.name.toLowerCase() == projectName.toLowerCase() ||
            p.workspaceUris.any((u) => u.toLowerCase() == uri.toLowerCase()))
        .firstOrNull;
    if (created != null) {
      startNewConversationInProject(created);
    }
  }

  Future<void> deleteProject(String projectId) async {
    if (!_serverStatus.isRunning || projectId.isEmpty) return;
    try {
      await rpc('DeleteProject', {'id': projectId});
      if (_draftProject?.id == projectId) {
        _draftProject = null;
      }
      await refreshConversations();
    } catch (e) {
      _lastError = e.toString();
      notifyListeners();
    }
  }

  Future<void> setPermissionPreset(
    String preset, {
    bool saveAsGlobal = false,
  }) async {
    _localPermissionPreset = preset;
    if (saveAsGlobal) {
      _globalPermissionPreset = preset;
    }
    notifyListeners();
    if (saveAsGlobal && _serverStatus.isRunning) {
      try {
        await rpc('UpdatePermissionSettings', {'preset': preset});
        await refreshServerSettings();
      } catch (e) {
        _lastError = e.toString();
        notifyListeners();
      }
    }
  }

  void startNewConversationInProject(ProjectItem proj) {
    setExecutionMode(proj.isCloud ? 'cloud' : 'local');
    if (!proj.isCloud && proj.workspaceUris.isNotEmpty) {
      unawaited(openWorkspace(proj.workspaceUris.first));
    }
    startNewDraft(project: proj);
  }

  void selectModel(ModelOption option) {
    updateClientSettings(_settings.copyWith(selectedModel: option.id));
  }

  // ---------------------------------------------------------------------------
  // Conversations & Live Cascade Streaming
  // ---------------------------------------------------------------------------

  Future<void> refreshConversations() async {
    if (!_serverStatus.isRunning) return;
    try {
      final resp = await rpc(
        'GetAllCascadeTrajectories',
        {'excludeSubtrajectories': true},
      );
      final summaries = resp['trajectorySummaries'];
      final byId = <String, ConversationSummary>{
        ..._streamedSummaries,
      };
      if (summaries is Map<String, dynamic>) {
        summaries.forEach((id, val) {
          if (val is Map<String, dynamic>) {
            final parsed = ConversationSummary.fromMapEntry(id, val);
            final prev = byId[id];
            byId[id] = prev != null && prev.isCloud && !parsed.isCloud
                ? ConversationSummary(
                    cascadeId: parsed.cascadeId,
                    trajectoryId: parsed.trajectoryId,
                    title: parsed.title,
                    snippet: parsed.snippet,
                    workspaceName: parsed.workspaceName,
                    stepCount: parsed.stepCount,
                    status: parsed.status,
                    lastModifiedTime: parsed.lastModifiedTime,
                    createdTime: parsed.createdTime,
                    workspaceUris: parsed.workspaceUris,
                    notFullyIdle: parsed.notFullyIdle,
                    waitingStepCount: parsed.waitingStepCount,
                    backgroundTaskCount: parsed.backgroundTaskCount,
                    hasRunningSubagents: parsed.hasRunningSubagents,
                    pinned: parsed.pinned,
                    starred: parsed.starred,
                    archived: parsed.archived,
                    isCloud: true,
                    projectId: parsed.projectId.isNotEmpty
                        ? parsed.projectId
                        : prev.projectId,
                  )
                : parsed;
          }
        });
      }

      // Load full conversation index (all historical on-disk conversations + workspaceName).
      try {
        final searchResp = await rpc('SearchConversations', {
          'query': '',
          'limit': 200,
        });
        final results = searchResp['results'] as List<dynamic>? ?? const [];
        for (final r in results.whereType<Map<String, dynamic>>()) {
          final item = ConversationSummary.fromSearchResult(r);
          if (item.cascadeId.isEmpty) continue;
          final existing = byId[item.cascadeId];
          if (existing == null) {
            byId[item.cascadeId] = item;
          } else if (existing.workspaceName.isEmpty && item.workspaceName.isNotEmpty) {
            byId[item.cascadeId] = ConversationSummary(
              cascadeId: existing.cascadeId,
              trajectoryId: existing.trajectoryId,
              title: existing.title != 'New Conversation' ? existing.title : item.title,
              snippet: item.snippet,
              workspaceName: item.workspaceName,
              stepCount: existing.stepCount,
              status: existing.status,
              lastModifiedTime: existing.lastModifiedTime ?? item.lastModifiedTime,
              createdTime: existing.createdTime,
              workspaceUris: existing.workspaceUris,
              notFullyIdle: existing.notFullyIdle,
              waitingStepCount: existing.waitingStepCount,
              backgroundTaskCount: existing.backgroundTaskCount,
              hasRunningSubagents: existing.hasRunningSubagents,
              pinned: existing.pinned,
              starred: existing.starred,
              archived: existing.archived,
              isCloud: existing.isCloud || item.isCloud,
            );
          }
        }
      } catch (_) {}

      // Also load projects from Antigravity 2.0 Hub (both local and Cloud)
      // and link conversations by workspaceName / cloud conversationIds.
      try {
        final localIds = <String>{};
        final cloudIds = <String>{};
        try {
          final listResp = await rpc('ListProjects');
          for (final e in (listResp['projectIds'] as List<dynamic>? ?? const [])) {
            final s = e.toString();
            if (s.isNotEmpty) localIds.add(s);
          }
        } catch (_) {}
        try {
          final cloudListResp = await rpc(
            'ListProjects',
            {'backend': 'BACKEND_TYPE_REMOTE_AICODE'},
            kLanguageServerService,
            const Duration(seconds: 8),
          );
          for (final e in (cloudListResp['projectIds'] as List<dynamic>? ?? const [])) {
            final s = e.toString();
            if (s.isNotEmpty) cloudIds.add(s);
          }
        } catch (_) {}

        final ids = {...localIds, ...cloudIds}.toList();
        if (ids.isNotEmpty) {
          final readResp = await rpc('ReadProjects', {'ids': ids});
          final rawProjects = readResp['projects'] as List<dynamic>? ?? const [];
          final parsedProjects = <ProjectItem>[];
          for (final raw in rawProjects.whereType<Map<String, dynamic>>()) {
            final proj = ProjectItem.fromJson(raw);
            final isCloudProj =
                proj.isCloud || (cloudIds.contains(proj.id) && !localIds.contains(proj.id));
            if (isCloudProj) {
              for (final cid in proj.conversationIds) {
                if (cid.isEmpty) continue;
                final ex = byId[cid];
                if (ex == null) {
                  byId[cid] = ConversationSummary(
                    cascadeId: cid,
                    trajectoryId: cid,
                    title: 'Cloud Conversation',
                    lastModifiedTime: proj.updatedAt,
                    isCloud: true,
                    projectId: proj.id,
                  );
                } else if (!ex.isCloud || ex.projectId.isEmpty) {
                  byId[cid] = ConversationSummary(
                    cascadeId: ex.cascadeId,
                    trajectoryId: ex.trajectoryId,
                    title: ex.title,
                    snippet: ex.snippet,
                    workspaceName: ex.workspaceName,
                    stepCount: ex.stepCount,
                    status: ex.status,
                    lastModifiedTime: ex.lastModifiedTime,
                    createdTime: ex.createdTime,
                    workspaceUris: ex.workspaceUris,
                    notFullyIdle: ex.notFullyIdle,
                    waitingStepCount: ex.waitingStepCount,
                    backgroundTaskCount: ex.backgroundTaskCount,
                    hasRunningSubagents: ex.hasRunningSubagents,
                    pinned: ex.pinned,
                    starred: ex.starred,
                    archived: ex.archived,
                    isCloud: true,
                    projectId: ex.projectId.isNotEmpty ? ex.projectId : proj.id,
                  );
                }
              }
            }
            if (proj.archived) continue;
            final matchedIds = <String>[...proj.conversationIds];
            final projKeys = <String>{
              proj.name.toLowerCase(),
              for (final u in proj.workspaceUris)
                Uri.decodeFull(u)
                    .replaceAll('\\', '/')
                    .split('/')
                    .where((s) => s.isNotEmpty)
                    .last
                    .toLowerCase(),
            };
            for (final conv in byId.values) {
              final wn = conv.workspaceName.toLowerCase();
              final matchesByProject =
                  conv.projectId.isNotEmpty && conv.projectId == proj.id;
              final matchesByWorkspace =
                  !isCloudProj && wn.isNotEmpty && projKeys.contains(wn);
              if ((matchesByProject || matchesByWorkspace) &&
                  !matchedIds.contains(conv.cascadeId)) {
                matchedIds.add(conv.cascadeId);
              }
            }
            // Sort conversations within each project by recency.
            matchedIds.sort((a, b) {
              final ta = byId[a]?.lastModifiedTime ?? DateTime(1970);
              final tb = byId[b]?.lastModifiedTime ?? DateTime(1970);
              return tb.compareTo(ta);
            });
            parsedProjects.add(ProjectItem(
              id: proj.id,
              name: proj.name,
              conversationIds: matchedIds,
              workspaceUris: proj.workspaceUris,
              archived: proj.archived,
              isCloud: isCloudProj,
              updatedAt: matchedIds.isNotEmpty
                  ? (byId[matchedIds.first]?.lastModifiedTime ?? proj.updatedAt)
                  : proj.updatedAt,
            ));
          }
          parsedProjects.sort((a, b) {
            final ta = a.updatedAt ?? DateTime(1970);
            final tb = b.updatedAt ?? DateTime(1970);
            return tb.compareTo(ta);
          });
          _projects = parsedProjects;
        }
      } catch (_) {}

      // Keep cloud conversations created in this session visible with the cloud badge
      // even if the remote backend has not indexed them yet or ended in an error.
      for (final entry in _sessionCloudConversations.entries) {
        final existing = byId[entry.key];
        if (existing == null) {
          byId[entry.key] = entry.value;
        } else if (!existing.isCloud) {
          byId[entry.key] = ConversationSummary(
            cascadeId: existing.cascadeId,
            trajectoryId: existing.trajectoryId,
            title: existing.title != 'New Conversation'
                ? existing.title
                : entry.value.title,
            snippet: existing.snippet,
            workspaceName: existing.workspaceName,
            stepCount: existing.stepCount,
            status: existing.status,
            lastModifiedTime: existing.lastModifiedTime ?? entry.value.lastModifiedTime,
            createdTime: existing.createdTime ?? entry.value.createdTime,
            workspaceUris: existing.workspaceUris,
            notFullyIdle: existing.notFullyIdle,
            waitingStepCount: existing.waitingStepCount,
            backgroundTaskCount: existing.backgroundTaskCount,
            hasRunningSubagents: existing.hasRunningSubagents,
            pinned: existing.pinned,
            starred: existing.starred,
            archived: existing.archived,
            isCloud: true,
          );
        }
      }

      final parsed = byId.values.toList()
        ..sort((a, b) {
          final ta = a.lastModifiedTime ?? a.createdTime ?? DateTime(1970);
          final tb = b.lastModifiedTime ?? b.createdTime ?? DateTime(1970);
          return tb.compareTo(ta);
        });
      _conversations = parsed;
      notifyListeners();
    } catch (e) {
      _lastError = e.toString();
      notifyListeners();
    }
  }

  Future<void> selectConversation(String cascadeId) async {
    if (!_serverStatus.isRunning) return;
    _activeCascadeId = cascadeId;
    _activeSteps.clear();
    _stepTokenUsage.clear();
    _genCallUsage.clear();
    _activeDiffs = const [];
    _activeRunStatus = '';
    _activeFullyIdle = true;
    _activeContextUsage = null;
    _activeExecutionStatus = '';
    _lastWaitingStepIndex = -1;
    notifyListeners();

    // Subscribe to live agent state stream.
    _backend.startStream(
      'agent_state',
      kLanguageServerService,
      'StreamAgentStateUpdates',
      {
        'conversationId': cascadeId,
        'subscriberId': 'agy_client_flutter',
      },
    );

    // Hydrate historical conversation via LoadTrajectory if not yet in LS memory.
    try {
      var stepsResp = await rpc('GetCascadeTrajectorySteps', {
        'cascadeId': cascadeId,
      });
      var rawSteps = stepsResp['steps'] as List<dynamic>? ?? const [];
      if (rawSteps.isEmpty) {
        try {
          await rpc('LoadTrajectory', {'cascadeId': cascadeId});
          stepsResp = await rpc('GetCascadeTrajectorySteps', {
            'cascadeId': cascadeId,
          });
          rawSteps = stepsResp['steps'] as List<dynamic>? ?? const [];
        } catch (_) {}
      }
      for (var i = 0; i < rawSteps.length; i++) {
        final item = rawSteps[i];
        if (item is Map<String, dynamic>) {
          _activeSteps[i] = ChatStep.fromJson(i, item);
        }
      }
    } catch (_) {}

    await refreshActiveDiffs();
    unawaited(_loadGeneratorMetadata(cascadeId));
    notifyListeners();
  }

  Future<void> _loadGeneratorMetadata(String cascadeId) async {
    if (!_serverStatus.isRunning) return;
    try {
      final resp = await rpc(
        'GetCascadeTrajectoryGeneratorMetadata',
        {'cascadeId': cascadeId},
        kLanguageServerService,
        const Duration(seconds: 15),
      );
      if (_activeCascadeId != cascadeId) return;
      final list = resp['generatorMetadata'] as List<dynamic>? ?? const [];
      _ingestGeneratorMetadatas(list);
      notifyListeners();
    } catch (_) {}
  }

  void _ingestGeneratorMetadatas(List<dynamic> list) {
    for (var i = 0; i < list.length; i++) {
      final item = list[i];
      if (item is! Map<String, dynamic>) continue;
      final chatModel = item['chatModel'] as Map<String, dynamic>?;
      final usageMap = chatModel?['usage'] as Map<String, dynamic>?;
      if (usageMap == null) continue;
      final usage = StepTokenUsage.fromUsageJson(usageMap);
      if (!usage.hasData) continue;
      final indices = item['stepIndices'] as List<dynamic>? ?? const [];
      var maxIdx = -1;
      for (final rawIdx in indices) {
        final idx = rawIdx is num
            ? rawIdx.toInt()
            : int.tryParse(rawIdx.toString());
        if (idx != null) {
          _stepTokenUsage[idx] = usage;
          if (idx > maxIdx) maxIdx = idx;
        }
      }
      if (maxIdx >= 0) {
        final execId = item['executionId']?.toString() ?? '';
        final msgId = usageMap['messageId']?.toString() ?? '';
        final key = execId.isNotEmpty
            ? execId
            : (msgId.isNotEmpty ? msgId : 'step_$maxIdx');
        _genCallUsage[key] = (maxStep: maxIdx, usage: usage);
      }
    }
  }

  void startNewDraft({ProjectItem? project}) {
    _backend.stopStream('agent_state');
    _activeCascadeId = null;
    _draftProject = project;
    _localPermissionPreset = null;
    _activeSteps.clear();
    _stepTokenUsage.clear();
    _genCallUsage.clear();
    _activeDiffs = const [];
    _activeRunStatus = '';
    _activeFullyIdle = true;
    _activeContextUsage = null;
    _activeExecutionStatus = '';
    _lastWaitingStepIndex = -1;
    notifyListeners();
  }

  Future<String?> createNewConversation({String? workspaceUri}) async {
    if (!_serverStatus.isRunning) return null;
    try {
      final isCloud = _settings.executionMode == 'cloud';
      final CloudEnvironmentInfo? selectedCapsule =
          isCloud && _cloudEnvironments.isNotEmpty
              ? _cloudEnvironments.firstWhere(
                  (e) => e.isDefault,
                  orElse: () => _cloudEnvironments.first,
                )
              : null;

      final proj = _draftProject;
      final ws = workspaceUri ??
          (proj != null && proj.workspaceUris.isNotEmpty
              ? proj.workspaceUris.first
              : null);
      final selModel = selectedModelOption;
      final body = <String, dynamic>{
        'source': 'CORTEX_TRAJECTORY_SOURCE_CASCADE_CLIENT',
        'trajectoryType': 'CORTEX_TRAJECTORY_TYPE_CASCADE',
        if (selModel?.modelEnum != null) 'requestedModel': selModel!.modelEnum,
        if (!isCloud && ws != null && ws.isNotEmpty) 'workspaceUris': [ws],
        if (proj != null &&
            proj.id.isNotEmpty &&
            proj.id != 'outside-of-project' &&
            proj.isCloud == isCloud)
          'projectEnvConfig': {'projectId': proj.id},
        if (isCloud) ...{
          'backend': 'BACKEND_TYPE_REMOTE_AICODE',
          if (selectedCapsule != null)
            'cloudOptions': {
              'environmentType': 'ENVIRONMENT_TYPE_CAPSULE',
              'capsuleId': selectedCapsule.capsuleId,
            },
        },
      };
      final resp = await rpc('StartCascade', body);
      final id = resp['cascadeId']?.toString();
      if (id != null && id.isNotEmpty) {
        if (isCloud) {
          final now = DateTime.now();
          _sessionCloudConversations[id] = ConversationSummary(
            cascadeId: id,
            trajectoryId: id,
            title: 'Cloud Conversation',
            lastModifiedTime: now,
            createdTime: now,
            isCloud: true,
          );
          unawaited(
            rpc('WarmUpEnvironment', {'cascadeId': id}).catchError((_) => const <String, dynamic>{}),
          );
        }
        await refreshConversations();
        await selectConversation(id);
      }
      return id;
    } catch (e) {
      _lastError = e.toString();
      notifyListeners();
      return null;
    }
  }

  Future<void> sendMessage(
    String text, {
    List<PendingAttachment> attachments = const [],
  }) async {
    final trimmed = text.trim();
    if ((trimmed.isEmpty && attachments.isEmpty) || !_serverStatus.isRunning) return;

    var cascadeId = _activeCascadeId;
    cascadeId ??= await createNewConversation();
    if (cascadeId == null) return;

    final activeConv = _conversations
        .where((c) => c.cascadeId == cascadeId)
        .firstOrNull;
    final isCloudConv =
        activeConv?.isCloud == true ||
        _sessionCloudConversations.containsKey(cascadeId) ||
        (_activeCascadeId == null && isCloudMode);
    if (isCloudConv && trimmed.isNotEmpty) {
      final cached = _sessionCloudConversations[cascadeId];
      if (cached != null && cached.title == 'Cloud Conversation') {
        final shortTitle = trimmed.length > 48
            ? '${trimmed.substring(0, 48)}…'
            : trimmed;
        _sessionCloudConversations[cascadeId] = ConversationSummary(
          cascadeId: cached.cascadeId,
          trajectoryId: cached.trajectoryId,
          title: shortTitle,
          snippet: trimmed,
          lastModifiedTime: DateTime.now(),
          createdTime: cached.createdTime,
          isCloud: true,
        );
      }
    }
    final model = selectedModelOption;
    final plannerConfig = <String, dynamic>{
      if (model != null) 'requestedModel': model.toModelOrAliasJson(),
      'supportsLatexRendering': true,
      'conversational': {
        'plannerMode': 'CONVERSATIONAL_PLANNER_MODE_DEFAULT',
        'agenticMode': _plannerMode != 'fast',
      },
      if (!isCloudConv)
        'toolConfig': {
          'permissionConfig': {
            'effectivePermissionPreset': effectivePermissionPreset,
          },
        },
    };
    final deliveryStrategy = _settings.queuedMessageDelivery == 'immediate'
        ? 'MESSAGE_DELIVERY_STRATEGY_NEXT_INVOCATION'
        : 'MESSAGE_DELIVERY_STRATEGY_WHEN_IDLE';
    final body = <String, dynamic>{
      'cascadeId': cascadeId,
      'deliveryStrategy': deliveryStrategy,
      'items': [
        if (trimmed.isNotEmpty) {'text': trimmed},
      ],
      if (attachments.isNotEmpty)
        'media': [for (final a in attachments) a.toMediaJson()],
      'cascadeConfig': {
        'plannerConfig': plannerConfig,
      },
    };

    try {
      _activeFullyIdle = false;
      notifyListeners();
      await rpc('SendUserCascadeMessage', body);
      unawaited(refreshConversations());
    } catch (e) {
      _lastError = e.toString();
      notifyListeners();
    }
  }

  Future<void> revertToStep(int stepIndex, {bool conversationOnly = false}) async {
    final id = _activeCascadeId;
    if (id == null || !_serverStatus.isRunning) return;
    try {
      await rpc('RevertToCascadeStep', {
        'cascadeId': id,
        'stepIndex': stepIndex,
        'conversationOnly': conversationOnly,
      });
      await selectConversation(id);
    } catch (e) {
      _lastError = e.toString();
      notifyListeners();
    }
  }

  Future<void> sendFeedback(String messageId, {required bool positive}) async {
    if (messageId.isEmpty || !_serverStatus.isRunning) return;
    try {
      await rpc('RecordChatFeedback', {
        'messageId': messageId,
        'feedback': positive ? 'CHAT_FEEDBACK_TYPE_ACCEPT' : 'CHAT_FEEDBACK_TYPE_REJECT',
      });
    } catch (_) {}
  }

  Future<void> updateConversationAnnotations(
    String cascadeId, {
    String? title,
    bool? pinned,
    bool? starred,
    bool? archived,
  }) async {
    if (!_serverStatus.isRunning) return;
    try {
      await rpc('UpdateConversationAnnotations', {
        'cascadeId': cascadeId,
        'mergeAnnotations': true,
        'annotations': {
          'title': ?title,
          'pinned': ?pinned,
          'starred': ?starred,
          'archived': ?archived,
        },
      });
      await refreshConversations();
    } catch (e) {
      _lastError = e.toString();
      notifyListeners();
    }
  }

  Future<void> submitAskQuestion(
    int stepIndex,
    List<Map<String, dynamic>> responses, {
    bool cancelled = false,
  }) async {
    await respondToInteraction(
      stepIndex: stepIndex,
      interactionPayload: {
        'askQuestion': {
          'responses': responses,
          'cancelled': cancelled,
        },
      },
    );
  }

  Future<void> cancelActiveCascade() async {
    final id = _activeCascadeId;
    if (id == null || !_serverStatus.isRunning) return;
    try {
      await rpc('CancelCascadeInvocation', {'cascadeId': id});
    } catch (e) {
      _lastError = e.toString();
      notifyListeners();
    }
  }

  Future<void> deleteConversation(String cascadeId) async {
    if (!_serverStatus.isRunning) return;
    try {
      await rpc('DeleteCascadeTrajectory', {'cascadeId': cascadeId});
      _streamedSummaries.remove(cascadeId);
      _sessionCloudConversations.remove(cascadeId);
      if (_activeCascadeId == cascadeId) {
        _backend.stopStream('agent_state');
        _activeCascadeId = null;
        _activeSteps.clear();
        _activeDiffs = const [];
      }
      await refreshConversations();
    } catch (e) {
      _lastError = e.toString();
      notifyListeners();
    }
  }

  Future<void> forkActiveConversation() async {
    final id = _activeCascadeId;
    if (id == null) return;
    await forkConversation(id);
  }

  Future<void> forkConversation(String cascadeId) async {
    if (!_serverStatus.isRunning) return;
    try {
      final resp = await rpc('ForkConversation', {'cascadeId': cascadeId});
      final newId = resp['cascadeId']?.toString() ?? resp['newCascadeId']?.toString();
      await refreshConversations();
      if (newId != null && newId.isNotEmpty) {
        await selectConversation(newId);
      }
    } catch (e) {
      _lastError = e.toString();
      notifyListeners();
    }
  }

  Future<String?> exportActiveMarkdown() async {
    final id = _activeCascadeId;
    if (id == null) return null;
    return exportConversationMarkdown(id);
  }

  Future<String?> exportConversationMarkdown(String cascadeId) async {
    if (!_serverStatus.isRunning) return null;
    try {
      final resp = await rpc('ConvertTrajectoryToMarkdown', {'cascadeId': cascadeId});
      return resp['markdown']?.toString();
    } catch (e) {
      _lastError = e.toString();
      notifyListeners();
      return null;
    }
  }

  Future<void> respondToInteraction({
    required int stepIndex,
    required Map<String, dynamic> interactionPayload,
  }) async {
    final id = _activeCascadeId;
    if (id == null || !_serverStatus.isRunning) return;
    try {
      await rpc('HandleCascadeUserInteraction', {
        'cascadeId': id,
        'interaction': {
          'trajectoryId': id,
          'stepIndex': stepIndex,
          ...interactionPayload,
        },
      });
    } catch (e) {
      _lastError = e.toString();
      notifyListeners();
    }
  }

  Future<void> refreshActiveDiffs() async {
    final id = _activeCascadeId;
    if (id == null || !_serverStatus.isRunning) return;
    try {
      final resp = await rpc('GetTrajectoryFileDiffs', {'conversationId': id});
      final raw = resp['diffs'] as List<dynamic>? ?? const [];
      _activeDiffs = raw
          .whereType<Map<String, dynamic>>()
          .map(FileDiffItem.fromJson)
          .where((d) => !d.isNoop)
          .toList();
      notifyListeners();
    } catch (_) {}
  }

  // ---------------------------------------------------------------------------
  // Workspaces, Files & VCS
  // ---------------------------------------------------------------------------

  Future<void> refreshWorkspaces() async {
    if (!_serverStatus.isRunning) return;
    try {
      final resp = await rpc('GetWorkspaceInfos');
      final infos = resp['workspaceInfos'] as List<dynamic>? ?? const [];
      final uris = <String>[];
      for (final info in infos) {
        if (info is Map<String, dynamic>) {
          final uri = info['workspaceUri']?.toString() ?? '';
          if (uri.isNotEmpty) uris.add(uri);
        }
      }
      for (final r in _settings.recentWorkspaces) {
        if (!uris.contains(r)) uris.add(r);
      }
      _trackedWorkspaces = uris;

      try {
        final cmds = await rpc('GetSlashCommands');
        final rawCmds = cmds['commands'] as List<dynamic>? ?? const [];
        _slashCommands = rawCmds
            .whereType<Map<String, dynamic>>()
            .map(SlashCommandItem.fromJson)
            .where((c) => c.name.length > 1)
            .toList();
      } catch (_) {}
      notifyListeners();
    } catch (_) {}
  }

  Future<void> openWorkspace(String fsPathOrUri) async {
    final uri = pathToFileUri(fsPathOrUri);
    final recent = [
      uri,
      ..._settings.recentWorkspaces.where((w) => w != uri),
    ].take(12).toList();
    updateClientSettings(
      _settings.copyWith(activeWorkspaceUri: uri, recentWorkspaces: recent),
    );
    if (!_trackedWorkspaces.contains(uri)) {
      _trackedWorkspaces = [uri, ..._trackedWorkspaces];
    }

    if (_serverStatus.isRunning) {
      unawaited(
        rpc('AddTrackedWorkspace', {'workspace': uri}).catchError((_) => <String, dynamic>{}),
      );
      await loadDirectory(uri);
      _backend.startStream(
        'vcs_state',
        kLanguageServerService,
        'WatchVersionControlState',
        {'workspaceUri': uri},
      );
    }
    notifyListeners();
  }

  Future<void> loadDirectory(String dirUri) async {
    if (!_serverStatus.isRunning) return;
    _currentDirUri = dirUri;
    try {
      final resp = await rpc('ReadDir', {
        'uri': dirUri,
        'userInitiated': true,
      });
      final entries = (resp['entries'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(WorkspaceEntry.fromJson)
          .toList()
        ..sort((a, b) {
          if (a.isDirectory != b.isDirectory) return a.isDirectory ? -1 : 1;
          return a.name.toLowerCase().compareTo(b.name.toLowerCase());
        });
      _dirEntries = entries;
      notifyListeners();
    } catch (e) {
      _lastError = e.toString();
      notifyListeners();
    }
  }

  Future<void> openFile(String fileUri) async {
    if (!_serverStatus.isRunning) return;
    try {
      final resp = await rpc('ReadFile', {
        'uri': fileUri,
        'userInitiated': true,
      });
      final rawContent = resp['content']?.toString() ?? '';
      _openedFileUri = fileUri;
      _openedFileContent = decodeBase64Utf8(rawContent);
      _openedFileDirty = false;
      notifyListeners();
    } catch (e) {
      _lastError = e.toString();
      notifyListeners();
    }
  }

  void updateOpenedFileContent(String next) {
    _openedFileContent = next;
    _openedFileDirty = true;
    notifyListeners();
  }

  Future<void> saveOpenedFile() async {
    final uri = _openedFileUri;
    if (uri == null || !_serverStatus.isRunning) return;
    try {
      await rpc('WriteFile', {
        'uri': uri,
        'content': _openedFileContent,
      });
      _openedFileDirty = false;
      notifyListeners();
    } catch (e) {
      _lastError = e.toString();
      notifyListeners();
    }
  }

  Future<void> searchFilesInWorkspace(String query) async {
    final ws = _settings.activeWorkspaceUri;
    if (ws == null || query.trim().isEmpty || !_serverStatus.isRunning) {
      _searchResults = const [];
      notifyListeners();
      return;
    }
    try {
      final resp = await rpc('SearchFiles', {
        'workspaceUri': ws,
        'query': query.trim(),
      });
      final raw = (resp['files'] ?? resp['uris'] ?? resp['results']) as List<dynamic>? ?? const [];
      _searchResults = raw
          .map((e) => e is Map ? (e['uri'] ?? e['path'] ?? '').toString() : e.toString())
          .where((s) => s.isNotEmpty)
          .toList();
      notifyListeners();
    } catch (_) {}
  }

  Future<void> gitStage(String path) async {
    final ws = _settings.activeWorkspaceUri;
    if (ws == null || !_serverStatus.isRunning) return;
    await rpc('GitStage', {
      'workspaceUri': ws,
      'paths': [path],
    });
  }

  Future<void> gitUnstage(String path) async {
    final ws = _settings.activeWorkspaceUri;
    if (ws == null || !_serverStatus.isRunning) return;
    await rpc('GitUnstage', {
      'workspaceUri': ws,
      'paths': [path],
    });
  }

  Future<void> gitCommit(String message) async {
    final ws = _settings.activeWorkspaceUri;
    if (ws == null || message.trim().isEmpty || !_serverStatus.isRunning) return;
    await rpc('GitCommit', {
      'workspaceUri': ws,
      'message': message.trim(),
    });
  }

  Future<String?> generateCommitMessage() async {
    final ws = _settings.activeWorkspaceUri;
    if (ws == null || !_serverStatus.isRunning) return null;
    try {
      final resp = await rpc('GenerateCommitMessage', {'workspaceUri': ws});
      return resp['message']?.toString() ?? resp['commitMessage']?.toString();
    } catch (e) {
      _lastError = e.toString();
      notifyListeners();
      return null;
    }
  }

  // ---------------------------------------------------------------------------
  // Built-in Terminal (PTY via language_server)
  // ---------------------------------------------------------------------------

  Future<void> refreshTerminals() async {
    if (!_serverStatus.isRunning) return;
    try {
      final resp = await rpc('ListTerminals');
      final list = resp['terminals'] as List<dynamic>? ?? const [];
      for (final raw in list) {
        if (raw is Map<String, dynamic>) {
          final t = TerminalSession.fromJson(raw);
          if (t.terminalId.isNotEmpty) {
            _terminals.putIfAbsent(t.terminalId, () => t);
          }
        }
      }
      if (_activeTerminalId == null && _terminals.isNotEmpty) {
        _activeTerminalId = _terminals.keys.first;
      }
      notifyListeners();
    } catch (_) {}
  }

  Future<void> createTerminal() async {
    if (!_serverStatus.isRunning) return;
    try {
      final resp = await rpc('CreateTerminal', {
        if (_settings.activeWorkspaceUri != null)
          'workspaceUri': _settings.activeWorkspaceUri,
        if (_activeCascadeId != null) 'conversationId': _activeCascadeId,
      });
      final info = resp['terminal'] as Map<String, dynamic>?;
      if (info != null) {
        final session = TerminalSession.fromJson(info);
        if (session.terminalId.isNotEmpty) {
          _terminals[session.terminalId] = session;
          _activeTerminalId = session.terminalId;
          _backend.startStream(
            'term_${session.terminalId}',
            kLanguageServerService,
            'StreamTerminalOutput',
            {'terminalId': session.terminalId},
          );
          notifyListeners();
        }
      }
    } catch (e) {
      _lastError = e.toString();
      notifyListeners();
    }
  }

  void selectTerminal(String terminalId) {
    _activeTerminalId = terminalId;
    _backend.startStream(
      'term_$terminalId',
      kLanguageServerService,
      'StreamTerminalOutput',
      {'terminalId': terminalId},
    );
    notifyListeners();
  }

  Future<void> sendTerminalInput(String terminalId, String input) async {
    if (!_serverStatus.isRunning) return;
    try {
      await rpc('SendTerminalInput', {
        'terminalId': terminalId,
        'input': input,
      });
    } catch (e) {
      _lastError = e.toString();
      notifyListeners();
    }
  }

  Future<void> closeTerminal(String terminalId) async {
    if (!_serverStatus.isRunning) return;
    _backend.stopStream('term_$terminalId');
    try {
      await rpc('CloseTerminal', {'terminalId': terminalId, 'force': true});
    } catch (_) {}
    _terminals.remove(terminalId);
    if (_activeTerminalId == terminalId) {
      _activeTerminalId = _terminals.isEmpty ? null : _terminals.keys.first;
    }
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // MCP, Skills, Rules, Workflows, Plugins, Triggers, Sidecars & Settings
  // ---------------------------------------------------------------------------

  Future<void> refreshMcpServers() async {
    if (!_serverStatus.isRunning) return;
    try {
      final resp = await rpc('GetMcpServerStates');
      final states = resp['states'] as List<dynamic>? ?? const [];
      _mcpServers = states
          .whereType<Map<String, dynamic>>()
          .map(McpServerItem.fromJson)
          .toList();
      notifyListeners();
    } catch (_) {}
  }

  Future<void> reloadMcpServers() async {
    if (!_serverStatus.isRunning) return;
    try {
      await rpc('RefreshMcpServers');
      await refreshMcpServers();
    } catch (e) {
      _lastError = e.toString();
      notifyListeners();
    }
  }

  Future<void> toggleMcpServer(String serverName, bool enable) async {
    if (!_serverStatus.isRunning) return;
    try {
      await rpc('ToggleMcpServer', {
        'serverName': serverName,
        'enable': enable,
      });
      await refreshMcpServers();
    } catch (e) {
      _lastError = e.toString();
      notifyListeners();
    }
  }

  Future<void> refreshCustomizations() async {
    if (!_serverStatus.isRunning) return;
    try {
      final sResp = await rpc('GetAllSkills');
      _skills = (sResp['skills'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map((e) => CustomizationItem.fromWorkflowSpec('skill', e))
          .toList();
    } catch (_) {}
    try {
      final rResp = await rpc('GetAllRules');
      _rules = (rResp['memories'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(CustomizationItem.fromRule)
          .toList();
    } catch (_) {}
    try {
      final wResp = await rpc('GetAllWorkflows');
      _workflows = (wResp['workflows'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map((e) => CustomizationItem.fromWorkflowSpec('workflow', e))
          .toList();
    } catch (_) {}
    notifyListeners();
  }

  Future<void> refreshPlugins() async {
    if (!_serverStatus.isRunning) return;
    try {
      final resp = await rpc('GetAllPlugins');
      _plugins = (resp['plugins'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(PluginItem.fromJson)
          .toList();
      notifyListeners();
    } catch (_) {}
  }

  Future<void> refreshTriggersAndSidecars() async {
    if (!_serverStatus.isRunning) return;
    try {
      final tResp = await rpc('ListTriggers');
      _triggers = (tResp['triggers'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .toList();
    } catch (_) {}
    try {
      final sResp = await rpc('GetSidecars');
      _sidecars = (sResp['sidecars'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .toList();
    } catch (_) {}
    notifyListeners();
  }

  Future<void> refreshCloudEnvironments() async {
    if (!_serverStatus.isRunning) return;
    try {
      final resp = await rpc(
        'ListEnvironments',
        {'backend': 'BACKEND_TYPE_REMOTE_AICODE'},
        kLanguageServerService,
        const Duration(seconds: 10),
      );
      final list = (resp['environments'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(CloudEnvironmentInfo.fromJson)
          .where((e) => e.capsuleId.isNotEmpty)
          .toList();
      _cloudEnvironments = list;
      _cloudUnavailableReason = list.isEmpty
          ? 'No active Cloud sandbox (Capsule) environments returned for this account.'
          : null;
    } catch (e) {
      _cloudEnvironments = const [];
      final msg = e.toString().toLowerCase();
      if (msg.contains('unimplemented')) {
        _cloudUnavailableReason =
            'Cloud sandboxes are not supported by standalone local language_server (local backend only).';
      } else {
        _cloudUnavailableReason = 'Cloud environments unavailable: $e';
      }
    }
    notifyListeners();
  }

  Future<void> refreshServerSettings() async {
    if (!_serverStatus.isRunning) return;
    unawaited(loadGeminiUserSettings());
    try {
      _permissionSettingsRaw = await rpc('GetPermissionSettings');
      final gp = _permissionSettingsRaw['globalPreset']?.toString() ?? '';
      if (gp.isNotEmpty && gp != 'AGENT_PERMISSION_PRESET_UNSPECIFIED') {
        _globalPermissionPreset = gp;
      }
    } catch (_) {}
    try {
      final rc = await rpc(
        'GetRemoteControlInfo',
        const {},
        kLanguageServerService,
        const Duration(seconds: 8),
      );
      _remoteControlInfo = RemoteControlInfo.fromJson(rc);
    } catch (_) {}
    unawaited(refreshCloudEnvironments());
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Stream Message Handlers
  // ---------------------------------------------------------------------------

  void _handleStreamMessage(String streamId, Map<String, dynamic> payload) {
    if (streamId == 'agent_state') {
      final update = payload['update'] as Map<String, dynamic>?;
      if (update == null) return;
      final cid = update['conversationId']?.toString();
      if (cid != null && _activeCascadeId != null && cid != _activeCascadeId) {
        return;
      }
      if (update['status'] != null) {
        _activeRunStatus = update['status'].toString();
      }
      if (update['fullyIdle'] is bool) {
        final wasRunning = !_activeFullyIdle;
        _activeFullyIdle = update['fullyIdle'] == true;
        if (wasRunning && _activeFullyIdle) {
          unawaited(refreshConversations());
          _triggerNotification(
            isPermission: false,
            message: 'Agent completed response',
          );
        }
      }
      if (update['contextWindowUsage'] is Map<String, dynamic>) {
        _activeContextUsage = ContextUsage.fromJson(
          update['contextWindowUsage'] as Map<String, dynamic>,
        );
      }
      if (update['executionStatus'] is Map<String, dynamic>) {
        final es = update['executionStatus'] as Map<String, dynamic>;
        final initText = es['initialization']?.toString() ?? '';
        if (initText.isNotEmpty) {
          _activeExecutionStatus = initText;
        } else if (es['modelRequest'] != null) {
          _activeExecutionStatus = 'Generating response…';
        }
      } else if (_activeFullyIdle) {
        _activeExecutionStatus = '';
      }

      final mainUpd = update['mainTrajectoryUpdate'] as Map<String, dynamic>?;
      if (mainUpd != null) {
        if (mainUpd['status'] != null) {
          _activeRunStatus = mainUpd['status'].toString();
        }
        if (mainUpd['fullyIdle'] is bool) {
          _activeFullyIdle = mainUpd['fullyIdle'] == true;
        }
        final stepsUpd = mainUpd['stepsUpdate'] as Map<String, dynamic>?;
        if (stepsUpd != null) {
          final indices = (stepsUpd['indices'] as List<dynamic>? ?? const [])
              .map((e) => (e as num).toInt())
              .toList();
          final steps = stepsUpd['steps'] as List<dynamic>? ?? const [];
          for (var i = 0; i < steps.length; i++) {
            final stepMap = steps[i];
            if (stepMap is Map<String, dynamic>) {
              final stepIdx = i < indices.length ? indices[i] : i;
              final parsedStep = ChatStep.fromJson(stepIdx, stepMap);
              _activeSteps[stepIdx] = parsedStep;
              if (parsedStep.waitingForInteraction && stepIdx > _lastWaitingStepIndex) {
                _lastWaitingStepIndex = stepIdx;
                _triggerNotification(
                  isPermission: true,
                  message: 'Agent is waiting for your confirmation',
                );
              }
            }
          }
        }
        final genUpd =
            mainUpd['generatorMetadatasUpdate'] as Map<String, dynamic>?;
        if (genUpd != null && genUpd['generatorMetadatas'] is List) {
          _ingestGeneratorMetadatas(
            genUpd['generatorMetadatas'] as List<dynamic>,
          );
        }
      }

      final diffsUpd = update['trajectoryFileDiffsUpdate'] as Map<String, dynamic>?;
      if (diffsUpd != null && diffsUpd['diffs'] is List) {
        _activeDiffs = (diffsUpd['diffs'] as List<dynamic>)
            .whereType<Map<String, dynamic>>()
            .map(FileDiffItem.fromJson)
            .where((d) => !d.isNoop)
            .toList();
      }
      return;
    }

    if (streamId == 'summaries_local' || streamId == 'summaries_cloud') {
      final isCloudStream = streamId == 'summaries_cloud';
      final updates = payload['updates'];
      final deletes = payload['deletes'] as List<dynamic>? ?? const [];
      var changed = false;

      if (updates is Map<String, dynamic>) {
        updates.forEach((id, val) {
          if (val is Map<String, dynamic>) {
            final parsed = ConversationSummary.fromMapEntry(id, val);
            _streamedSummaries[id] = isCloudStream && !parsed.isCloud
                ? ConversationSummary(
                    cascadeId: parsed.cascadeId,
                    trajectoryId: parsed.trajectoryId,
                    title: parsed.title,
                    snippet: parsed.snippet,
                    workspaceName: parsed.workspaceName,
                    stepCount: parsed.stepCount,
                    status: parsed.status,
                    lastModifiedTime: parsed.lastModifiedTime,
                    createdTime: parsed.createdTime,
                    workspaceUris: parsed.workspaceUris,
                    notFullyIdle: parsed.notFullyIdle,
                    waitingStepCount: parsed.waitingStepCount,
                    backgroundTaskCount: parsed.backgroundTaskCount,
                    hasRunningSubagents: parsed.hasRunningSubagents,
                    pinned: parsed.pinned,
                    starred: parsed.starred,
                    archived: parsed.archived,
                    isCloud: true,
                    projectId: parsed.projectId,
                  )
                : parsed;
            changed = true;
          }
        });
      }

      for (final d in deletes) {
        final id = d.toString();
        if (_streamedSummaries.remove(id) != null) {
          changed = true;
        }
        _sessionCloudConversations.remove(id);
      }

      if (changed) {
        _mergeStreamedSummariesIntoState();
      }
      return;
    }

    if (streamId == 'vcs_state') {
      _vcsState = VcsState.fromJson(payload);
      return;
    }

    if (streamId == 'mcp_states') {
      final states = payload['states'] as List<dynamic>?;
      if (states != null) {
        _mcpServers = states
            .whereType<Map<String, dynamic>>()
            .map(McpServerItem.fromJson)
            .toList();
      }
      return;
    }

    if (streamId == 'plugins') {
      final list = payload['plugins'] as List<dynamic>?;
      if (list != null) {
        _plugins = list
            .whereType<Map<String, dynamic>>()
            .map(PluginItem.fromJson)
            .toList();
      }
      return;
    }

    if (streamId.startsWith('term_')) {
      final tid = streamId.substring(5);
      final existing = _terminals[tid];
      if (existing == null) return;
      var next = existing;
      if (payload['output'] is String) {
        final decoded = decodeBase64Utf8(payload['output'] as String);
        final combined = next.output + decoded;
        next = next.copyWith(
          output: combined.length > 100000
              ? combined.substring(combined.length - 80000)
              : combined,
        );
      }
      if (payload['title'] is String && (payload['title'] as String).isNotEmpty) {
        next = next.copyWith(title: payload['title'] as String);
      }
      if (payload['cwd'] is String && (payload['cwd'] as String).isNotEmpty) {
        next = next.copyWith(cwd: payload['cwd'] as String);
      }
      if (payload['exitCode'] is num) {
        next = next.copyWith(exitCode: (payload['exitCode'] as num).toInt());
      }
      _terminals[tid] = next;
    }
  }

  void _mergeStreamedSummariesIntoState() {
    final byId = <String, ConversationSummary>{
      for (final c in _conversations) c.cascadeId: c,
    };
    for (final entry in _streamedSummaries.entries) {
      final prev = byId[entry.key];
      final next = entry.value;
      if (prev != null && prev.workspaceName.isNotEmpty && next.workspaceName.isEmpty) {
        byId[entry.key] = ConversationSummary(
          cascadeId: next.cascadeId,
          trajectoryId: next.trajectoryId,
          title: next.title != 'New Conversation' ? next.title : prev.title,
          snippet: next.snippet.isNotEmpty ? next.snippet : prev.snippet,
          workspaceName: prev.workspaceName,
          stepCount: next.stepCount,
          status: next.status,
          lastModifiedTime: next.lastModifiedTime ?? prev.lastModifiedTime,
          createdTime: next.createdTime ?? prev.createdTime,
          workspaceUris: next.workspaceUris.isNotEmpty
              ? next.workspaceUris
              : prev.workspaceUris,
          notFullyIdle: next.notFullyIdle,
          waitingStepCount: next.waitingStepCount,
          backgroundTaskCount: next.backgroundTaskCount,
          hasRunningSubagents: next.hasRunningSubagents,
          pinned: next.pinned,
          starred: next.starred,
          archived: next.archived,
          isCloud: next.isCloud || prev.isCloud,
          projectId: next.projectId.isNotEmpty ? next.projectId : prev.projectId,
        );
      } else {
        byId[entry.key] = next;
      }
    }

    // Re-link newly arrived cloud/local conversations into existing projects by projectId.
    if (_projects.isNotEmpty) {
      final updatedProjects = <ProjectItem>[];
      for (final proj in _projects) {
        final matched = List<String>.from(proj.conversationIds);
        for (final conv in byId.values) {
          if (conv.projectId.isNotEmpty &&
              conv.projectId == proj.id &&
              !matched.contains(conv.cascadeId)) {
            matched.add(conv.cascadeId);
          }
        }
        matched.sort((a, b) {
          final ta = byId[a]?.lastModifiedTime ?? DateTime(1970);
          final tb = byId[b]?.lastModifiedTime ?? DateTime(1970);
          return tb.compareTo(ta);
        });
        updatedProjects.add(ProjectItem(
          id: proj.id,
          name: proj.name,
          conversationIds: matched,
          workspaceUris: proj.workspaceUris,
          archived: proj.archived,
          isCloud: proj.isCloud,
          updatedAt: matched.isNotEmpty
              ? (byId[matched.first]?.lastModifiedTime ?? proj.updatedAt)
              : proj.updatedAt,
        ));
      }
      _projects = updatedProjects;
    }

    _conversations = byId.values.toList()
      ..sort((a, b) {
        final ta = a.lastModifiedTime ?? a.createdTime ?? DateTime(1970);
        final tb = b.lastModifiedTime ?? b.createdTime ?? DateTime(1970);
        return tb.compareTo(ta);
      });
  }

  void _clearPendingRpcs(String reason) {
    for (final c in _pendingRpcs.values) {
      if (!c.isCompleted) {
        c.completeError(StateError(reason));
      }
    }
    _pendingRpcs.clear();
  }

  @override
  void dispose() {
    _disposed = true;
    _pollTimer?.cancel();
    _followupTimer?.cancel();
    _watchdogTimer?.cancel();
    _noticeTimer?.cancel();
    _clearPendingRpcs('Controller disposed');
    _backend.shutdown();
    super.dispose();
  }
}
