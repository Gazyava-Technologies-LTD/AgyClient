import 'dart:convert';

class ServerStatus {
  const ServerStatus({
    this.state = 'stopped',
    this.port = 0,
    this.pid,
    this.binaryPath,
    this.baseUrl,
    this.lastError,
  });

  final String state; // stopped | starting | running | error
  final int port;
  final int? pid;
  final String? binaryPath;
  final String? baseUrl;
  final String? lastError;

  bool get isRunning => state == 'running' && port > 0;
  bool get isStarting => state == 'starting';
  bool get isError => state == 'error';

  factory ServerStatus.fromJson(Map<String, dynamic> json) => ServerStatus(
        state: json['state'] as String? ?? 'stopped',
        port: (json['port'] as num?)?.toInt() ?? 0,
        pid: (json['pid'] as num?)?.toInt(),
        binaryPath: json['binaryPath'] as String?,
        baseUrl: json['baseUrl'] as String?,
        lastError: json['lastError'] as String?,
      );
}

class ClientSettings {
  const ClientSettings({
    this.languageServerPath,
    this.themeMode = 'system',
    this.seedColorArgb = 0xFF1A73E8,
    this.useDynamicColor = true,
    this.activeWorkspaceUri,
    this.recentWorkspaces = const [],
    this.selectedModel,
    this.codeFontSize = 13.0,
    this.showThinking = true,
    this.showToolSteps = true,
    this.autoStartServer = true,
  });

  final String? languageServerPath;
  final String themeMode; // system | light | dark
  final int seedColorArgb;
  final bool useDynamicColor;
  final String? activeWorkspaceUri;
  final List<String> recentWorkspaces;
  final String? selectedModel;
  final double codeFontSize;
  final bool showThinking;
  final bool showToolSteps;
  final bool autoStartServer;

  ClientSettings copyWith({
    String? languageServerPath,
    bool clearLanguageServerPath = false,
    String? themeMode,
    int? seedColorArgb,
    bool? useDynamicColor,
    String? activeWorkspaceUri,
    bool clearActiveWorkspaceUri = false,
    List<String>? recentWorkspaces,
    String? selectedModel,
    double? codeFontSize,
    bool? showThinking,
    bool? showToolSteps,
    bool? autoStartServer,
  }) {
    return ClientSettings(
      languageServerPath: clearLanguageServerPath
          ? null
          : (languageServerPath ?? this.languageServerPath),
      themeMode: themeMode ?? this.themeMode,
      seedColorArgb: seedColorArgb ?? this.seedColorArgb,
      useDynamicColor: useDynamicColor ?? this.useDynamicColor,
      activeWorkspaceUri: clearActiveWorkspaceUri
          ? null
          : (activeWorkspaceUri ?? this.activeWorkspaceUri),
      recentWorkspaces: recentWorkspaces ?? this.recentWorkspaces,
      selectedModel: selectedModel ?? this.selectedModel,
      codeFontSize: codeFontSize ?? this.codeFontSize,
      showThinking: showThinking ?? this.showThinking,
      showToolSteps: showToolSteps ?? this.showToolSteps,
      autoStartServer: autoStartServer ?? this.autoStartServer,
    );
  }

  factory ClientSettings.fromJson(Map<String, dynamic> json) => ClientSettings(
        languageServerPath: json['languageServerPath'] as String?,
        themeMode: json['themeMode'] as String? ?? 'system',
        seedColorArgb: (json['seedColorArgb'] as num?)?.toInt() ?? 0xFF1A73E8,
        useDynamicColor: json['useDynamicColor'] as bool? ?? true,
        activeWorkspaceUri: json['activeWorkspaceUri'] as String?,
        recentWorkspaces: (json['recentWorkspaces'] as List<dynamic>? ?? const [])
            .map((e) => e.toString())
            .toList(),
        selectedModel: json['selectedModel'] as String?,
        codeFontSize: (json['codeFontSize'] as num?)?.toDouble() ?? 13.0,
        showThinking: json['showThinking'] as bool? ?? true,
        showToolSteps: json['showToolSteps'] as bool? ?? true,
        autoStartServer: json['autoStartServer'] as bool? ?? true,
      );

  Map<String, dynamic> toJson() => {
        'languageServerPath': languageServerPath,
        'themeMode': themeMode,
        'seedColorArgb': seedColorArgb,
        'useDynamicColor': useDynamicColor,
        'activeWorkspaceUri': activeWorkspaceUri,
        'recentWorkspaces': recentWorkspaces,
        'selectedModel': selectedModel,
        'codeFontSize': codeFontSize,
        'showThinking': showThinking,
        'showToolSteps': showToolSteps,
        'autoStartServer': autoStartServer,
      };
}

class AuthStatus {
  const AuthStatus({
    this.hasValidAuth = false,
    this.uiMessage = '',
    this.projectId = '',
    this.organizationName = '',
    this.userEmail = '',
    this.userName = '',
    this.planName = '',
    this.failureSummary,
  });

  final bool hasValidAuth;
  final String uiMessage;
  final String projectId;
  final String organizationName;
  final String userEmail;
  final String userName;
  final String planName;
  final String? failureSummary;

  factory AuthStatus.fromAuthResult(
    Map<String, dynamic> raw, {
    String userEmail = '',
    String userName = '',
    String planName = '',
  }) {
    final ar = (raw['authResult'] as Map<String, dynamic>?) ?? raw;
    String? failure;
    if (ar['generalError'] is Map) {
      failure = (ar['generalError']['message'] ?? ar['generalError']).toString();
    } else if (ar['ineligible'] is Map) {
      failure = (ar['ineligible']['message'] ?? 'Account ineligible').toString();
    } else if (ar['tosViolation'] is Map) {
      failure = (ar['tosViolation']['message'] ?? 'Terms of Service required').toString();
    } else if (ar['verificationRequired'] is Map) {
      failure = 'Account verification required';
    }
    return AuthStatus(
      hasValidAuth: ar['hasValidAuth'] == true,
      uiMessage: ar['uiMessage']?.toString() ?? '',
      projectId: ar['projectId']?.toString() ?? '',
      organizationName: ar['organizationName']?.toString() ?? '',
      userEmail: userEmail,
      userName: userName,
      planName: planName,
      failureSummary: failure,
    );
  }
}

class ModelOption {
  const ModelOption({
    required this.label,
    required this.id,
    this.modelEnum,
    this.alias,
    this.provider = '',
    this.description = '',
    this.tagTitle = '',
    this.isRecommended = false,
    this.isBeta = false,
    this.isPremium = false,
    this.disabled = false,
    this.supportsImages = false,
    this.quotaRemainingFraction,
    this.quotaResetTime,
  });

  final String label;
  final String id;
  final Object? modelEnum;
  final Object? alias;
  final String provider;
  final String description;
  final String tagTitle;
  final bool isRecommended;
  final bool isBeta;
  final bool isPremium;
  final bool disabled;
  final bool supportsImages;
  final double? quotaRemainingFraction;
  final String? quotaResetTime;

  /// Splits e.g. `"Gemini 4 Neon (High)"` into `("Gemini 4 Neon", "High")`.
  (String family, String variant) get familyAndVariant {
    final m = RegExp(r'^(.+?)\s*\(([^)]+)\)\s*$').firstMatch(label.trim());
    if (m != null) {
      return (m.group(1)!.trim(), m.group(2)!.trim());
    }
    return (label.trim(), '');
  }

  String get familyName => familyAndVariant.$1;
  String get variantLabel => familyAndVariant.$2;

  Map<String, dynamic> toModelOrAliasJson() {
    if (modelEnum != null) {
      return {'model': modelEnum};
    }
    if (alias != null) {
      return {'alias': alias};
    }
    return {'model': id};
  }

  factory ModelOption.fromJson(Map<String, dynamic> json) {
    final moa = json['modelOrAlias'] as Map<String, dynamic>?;
    final modelEnum = moa?['model'];
    final alias = moa?['alias'];
    final modelId = (json['modelId'] as String?)?.isNotEmpty == true
        ? json['modelId'] as String
        : (modelEnum?.toString() ?? alias?.toString() ?? json['label']?.toString() ?? '');
    final quota = json['quotaInfo'] as Map<String, dynamic>?;
    return ModelOption(
      label: json['label']?.toString() ?? modelId,
      id: modelId,
      modelEnum: modelEnum,
      alias: alias,
      provider: json['provider']?.toString() ?? '',
      description: json['description']?.toString() ?? '',
      tagTitle: json['tagTitle']?.toString() ?? '',
      isRecommended: json['isRecommended'] == true,
      isBeta: json['isBeta'] == true,
      isPremium: json['isPremium'] == true,
      disabled: json['disabled'] == true,
      supportsImages: json['supportsImages'] == true,
      quotaRemainingFraction: (quota?['remainingFraction'] as num?)?.toDouble(),
      quotaResetTime: quota?['resetTime']?.toString(),
    );
  }
}

class ModelFamilyGroup {
  const ModelFamilyGroup({
    required this.familyName,
    required this.provider,
    required this.variants,
    this.tagTitle = '',
    this.description = '',
    this.quotaRemainingFraction,
    this.quotaResetTime,
  });

  final String familyName;
  final String provider;
  final List<ModelOption> variants;
  final String tagTitle;
  final String description;
  final double? quotaRemainingFraction;
  final String? quotaResetTime;

  ModelOption get defaultVariant {
    for (final v in variants) {
      if (v.isRecommended && !v.disabled) return v;
    }
    for (final v in variants) {
      if (v.variantLabel.toLowerCase() == 'medium' && !v.disabled) return v;
    }
    for (final v in variants) {
      if (v.variantLabel.toLowerCase() == 'high' && !v.disabled) return v;
    }
    return variants.first;
  }

  static List<ModelFamilyGroup> fromModels(List<ModelOption> models) {
    final map = <String, List<ModelOption>>{};
    final order = <String>[];
    for (final m in models) {
      final fam = m.familyName;
      if (!map.containsKey(fam)) {
        order.add(fam);
        map[fam] = [];
      }
      map[fam]!.add(m);
    }

    const tierRank = {'low': 0, 'medium': 1, 'high': 2, 'xhigh': 3};
    return [
      for (final fam in order)
        () {
          final list = List<ModelOption>.from(map[fam]!);
          list.sort((a, b) {
            final ra = tierRank[a.variantLabel.toLowerCase()] ?? 99;
            final rb = tierRank[b.variantLabel.toLowerCase()] ?? 99;
            return ra.compareTo(rb);
          });
          final first = list.first;
          final tag = list
              .map((v) => v.tagTitle)
              .firstWhere((t) => t.isNotEmpty, orElse: () => '');
          final desc = list
              .map((v) => v.description)
              .firstWhere((d) => d.isNotEmpty, orElse: () => '');
          final quota = list
              .map((v) => v.quotaRemainingFraction)
              .firstWhere((q) => q != null, orElse: () => null);
          final reset = list
              .map((v) => v.quotaResetTime)
              .firstWhere((r) => r != null && r.isNotEmpty, orElse: () => null);
          return ModelFamilyGroup(
            familyName: fam,
            provider: first.provider,
            variants: list,
            tagTitle: tag,
            description: desc,
            quotaRemainingFraction: quota,
            quotaResetTime: reset,
          );
        }(),
    ];
  }
}

class ProjectItem {
  const ProjectItem({
    required this.id,
    required this.name,
    this.conversationIds = const [],
    this.workspaceUris = const [],
    this.archived = false,
    this.updatedAt,
  });

  final String id;
  final String name;
  final List<String> conversationIds;
  final List<String> workspaceUris;
  final bool archived;
  final DateTime? updatedAt;

  factory ProjectItem.fromJson(Map<String, dynamic> json) {
    final convs = <String>[];
    final pc = json['projectConversations'] as Map<String, dynamic>?;
    final rawConvs = pc?['conversations'] as List<dynamic>? ?? const [];
    for (final c in rawConvs) {
      if (c is Map<String, dynamic>) {
        final cid = c['conversationId']?.toString() ?? '';
        if (cid.isNotEmpty) convs.add(cid);
      }
    }

    final ws = <String>[];
    final resources = json['projectResources'] as Map<String, dynamic>?;
    if (resources != null) {
      _collectUris(resources, ws);
    }

    final rawName = json['name']?.toString().trim() ?? '';
    final id = json['id']?.toString() ?? '';
    final displayName = rawName.isNotEmpty
        ? rawName
        : (ws.isNotEmpty
            ? _shortFileName(ws.first)
            : (id == 'outside-of-project' ? 'General' : id));

    return ProjectItem(
      id: id,
      name: displayName,
      conversationIds: convs,
      workspaceUris: ws,
      archived: json['archived'] == true,
      updatedAt: _parseTimestamp(json['updatedAt']),
    );
  }
}

void _collectUris(Object node, List<String> out) {
  if (node is Map) {
    for (final entry in node.entries) {
      final k = entry.key.toString().toLowerCase();
      final v = entry.value;
      if (v is String && (k.contains('uri') || k.contains('path')) && v.isNotEmpty) {
        final uri = v.startsWith('file://') ? v : pathToFileUri(v);
        if (!out.contains(uri)) out.add(uri);
      } else if (v != null) {
        _collectUris(v, out);
      }
    }
  } else if (node is List) {
    for (final item in node) {
      if (item != null) _collectUris(item, out);
    }
  }
}

class ConversationSummary {
  const ConversationSummary({
    required this.cascadeId,
    required this.trajectoryId,
    required this.title,
    this.stepCount = 0,
    this.status = '',
    this.lastModifiedTime,
    this.createdTime,
    this.workspaceUris = const [],
    this.notFullyIdle = false,
    this.waitingStepCount = 0,
    this.backgroundTaskCount = 0,
    this.hasRunningSubagents = false,
  });

  final String cascadeId;
  final String trajectoryId;
  final String title;
  final int stepCount;
  final String status;
  final DateTime? lastModifiedTime;
  final DateTime? createdTime;
  final List<String> workspaceUris;
  final bool notFullyIdle;
  final int waitingStepCount;
  final int backgroundTaskCount;
  final bool hasRunningSubagents;

  bool get isRunning =>
      status.contains('RUNNING') || notFullyIdle || hasRunningSubagents;

  bool get isWaitingForUser =>
      status.contains('WAITING') || waitingStepCount > 0;

  factory ConversationSummary.fromMapEntry(String id, Map<String, dynamic> json) {
    final workspaces = <String>[];
    final rawWs = json['workspaces'] as List<dynamic>? ?? const [];
    for (final w in rawWs) {
      if (w is Map<String, dynamic>) {
        final uri = w['workspaceFolderAbsoluteUri'] ??
            w['uri'] ??
            w['gitRootAbsoluteUri'];
        if (uri != null && uri.toString().isNotEmpty) {
          workspaces.add(uri.toString());
        }
      }
    }
    final summary = (json['summary'] as String?)?.trim() ?? '';
    return ConversationSummary(
      cascadeId: id,
      trajectoryId: json['trajectoryId']?.toString() ?? id,
      title: summary.isNotEmpty ? summary : 'New Conversation',
      stepCount: (json['stepCount'] as num?)?.toInt() ?? 0,
      status: json['status']?.toString() ?? '',
      lastModifiedTime: _parseTimestamp(json['lastModifiedTime']),
      createdTime: _parseTimestamp(json['createdTime']),
      workspaceUris: workspaces,
      notFullyIdle: json['notFullyIdle'] == true,
      waitingStepCount: (json['waitingSteps'] as List<dynamic>? ?? const []).length,
      backgroundTaskCount: (json['backgroundTaskCount'] as num?)?.toInt() ?? 0,
      hasRunningSubagents: json['hasRunningSubagents'] == true,
    );
  }
}

enum ChatStepKind {
  userInput,
  plannerResponse,
  runCommand,
  viewFile,
  codeAction,
  search,
  mcpTool,
  notifyUser,
  taskBoundary,
  error,
  other,
}

class ChatStep {
  const ChatStep({
    required this.index,
    required this.kind,
    required this.rawType,
    required this.status,
    this.text = '',
    this.thinking = '',
    this.title = '',
    this.subtitle = '',
    this.codeOrOutput = '',
    this.fileUri,
    this.exitCode,
    this.isArtifact = false,
    this.waitingForInteraction = false,
    this.requestedInteraction,
    this.raw = const {},
  });

  final int index;
  final ChatStepKind kind;
  final String rawType;
  final String status;
  final String text;
  final String thinking;
  final String title;
  final String subtitle;
  final String codeOrOutput;
  final String? fileUri;
  final int? exitCode;
  final bool isArtifact;
  final bool waitingForInteraction;
  final Map<String, dynamic>? requestedInteraction;
  final Map<String, dynamic> raw;

  bool get isRunning =>
      status.contains('RUNNING') ||
      status.contains('GENERATING') ||
      status.contains('PENDING');

  factory ChatStep.fromJson(int index, Map<String, dynamic> json) {
    final rawType = json['type']?.toString() ?? '';
    final status = json['status']?.toString() ?? '';
    final reqInteraction = json['requestedInteraction'] as Map<String, dynamic>?;
    final waiting =
        status.contains('WAITING') || (reqInteraction != null && reqInteraction.isNotEmpty);

    if (json['userInput'] is Map<String, dynamic>) {
      final ui = json['userInput'] as Map<String, dynamic>;
      final items = ui['items'] as List<dynamic>? ?? const [];
      final buf = StringBuffer();
      for (final item in items) {
        if (item is Map<String, dynamic> && item['text'] != null) {
          buf.write(item['text']);
        }
      }
      final text = buf.isNotEmpty
          ? buf.toString()
          : (ui['userResponse']?.toString() ?? ui['query']?.toString() ?? '');
      return ChatStep(
        index: index,
        kind: ChatStepKind.userInput,
        rawType: rawType,
        status: status,
        text: text,
        title: 'You',
        raw: json,
      );
    }

    if (json['plannerResponse'] is Map<String, dynamic>) {
      final pr = json['plannerResponse'] as Map<String, dynamic>;
      final resp = (pr['modifiedResponse'] as String?)?.isNotEmpty == true
          ? pr['modifiedResponse'] as String
          : (pr['response']?.toString() ?? '');
      final thinking = pr['thinking']?.toString() ?? pr['rawThinking']?.toString() ?? '';
      return ChatStep(
        index: index,
        kind: ChatStepKind.plannerResponse,
        rawType: rawType,
        status: status,
        text: resp,
        thinking: thinking,
        title: 'Assistant',
        waitingForInteraction: waiting,
        requestedInteraction: reqInteraction,
        raw: json,
      );
    }

    if (json['notifyUser'] is Map<String, dynamic>) {
      final nu = json['notifyUser'] as Map<String, dynamic>;
      final uris = (nu['reviewAbsoluteUris'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList();
      return ChatStep(
        index: index,
        kind: ChatStepKind.notifyUser,
        rawType: rawType,
        status: status,
        text: nu['notificationContent']?.toString() ?? '',
        title: 'Update',
        subtitle: uris.isNotEmpty ? uris.join(', ') : '',
        fileUri: uris.isNotEmpty ? uris.first : null,
        waitingForInteraction: waiting,
        requestedInteraction: reqInteraction,
        raw: json,
      );
    }

    if (json['runCommand'] is Map<String, dynamic>) {
      final rc = json['runCommand'] as Map<String, dynamic>;
      final cmd = rc['commandLine']?.toString() ??
          rc['proposedCommandLine']?.toString() ??
          rc['command']?.toString() ??
          '';
      final cwd = rc['cwd']?.toString() ?? '';
      final combined = rc['combinedOutput'] is Map
          ? (rc['combinedOutput']['full'] ?? rc['combinedOutput']['text'] ?? '').toString()
          : '';
      final out = combined.isNotEmpty
          ? combined
          : [rc['stdout']?.toString() ?? '', rc['stderr']?.toString() ?? '']
              .where((s) => s.isNotEmpty)
              .join('\n');
      return ChatStep(
        index: index,
        kind: ChatStepKind.runCommand,
        rawType: rawType,
        status: status,
        title: 'Run Command',
        subtitle: cwd,
        text: cmd,
        codeOrOutput: out,
        exitCode: (rc['exitCode'] as num?)?.toInt(),
        waitingForInteraction: waiting,
        requestedInteraction: reqInteraction,
        raw: json,
      );
    }

    if (json['viewFile'] is Map<String, dynamic>) {
      final vf = json['viewFile'] as Map<String, dynamic>;
      final uri = vf['absolutePathUri']?.toString() ?? '';
      final start = (vf['startLine'] as num?)?.toInt();
      final end = (vf['endLine'] as num?)?.toInt();
      final range = (start != null && end != null && end > 0) ? 'L$start–$end' : '';
      return ChatStep(
        index: index,
        kind: ChatStepKind.viewFile,
        rawType: rawType,
        status: status,
        title: 'Read File',
        subtitle: range,
        fileUri: uri,
        text: _shortFileName(uri),
        codeOrOutput: vf['content']?.toString() ?? '',
        waitingForInteraction: waiting,
        requestedInteraction: reqInteraction,
        raw: json,
      );
    }

    if (json['codeAction'] is Map<String, dynamic>) {
      final ca = json['codeAction'] as Map<String, dynamic>;
      final spec = ca['actionSpec'] as Map<String, dynamic>?;
      final uri = spec?['targetFileUri']?.toString() ??
          spec?['createFile']?['path']?['absoluteUri']?.toString() ??
          spec?['command']?['targetFileUri']?.toString() ??
          '';
      final desc = ca['description']?.toString() ?? ca['codeInstruction']?.toString() ?? '';
      final stats = ca['diffStats'] as Map<String, dynamic>?;
      final added = (stats?['linesAdded'] as num?)?.toInt();
      final removed = (stats?['linesRemoved'] as num?)?.toInt();
      final statStr = (added != null || removed != null)
          ? '+${added ?? 0} / -${removed ?? 0}'
          : '';
      return ChatStep(
        index: index,
        kind: ChatStepKind.codeAction,
        rawType: rawType,
        status: status,
        title: ca['isArtifactFile'] == true ? 'Artifact Edit' : 'Edit File',
        subtitle: statStr,
        text: desc.isNotEmpty ? desc : _shortFileName(uri),
        fileUri: uri.isNotEmpty ? uri : null,
        isArtifact: ca['isArtifactFile'] == true,
        waitingForInteraction: waiting,
        requestedInteraction: reqInteraction,
        raw: json,
      );
    }

    if (json['mcpTool'] is Map<String, dynamic>) {
      final mt = json['mcpTool'] as Map<String, dynamic>;
      final tool = mt['toolCall'] is Map
          ? '${mt['toolCall']['serverName'] ?? ''}:${mt['toolCall']['name'] ?? ''}'
          : (mt['toolName']?.toString() ?? 'MCP Tool');
      return ChatStep(
        index: index,
        kind: ChatStepKind.mcpTool,
        rawType: rawType,
        status: status,
        title: 'MCP Tool',
        text: tool,
        codeOrOutput: mt['resultString']?.toString() ?? '',
        waitingForInteraction: waiting,
        requestedInteraction: reqInteraction,
        raw: json,
      );
    }

    if (json['taskBoundary'] is Map<String, dynamic>) {
      final tb = json['taskBoundary'] as Map<String, dynamic>;
      return ChatStep(
        index: index,
        kind: ChatStepKind.taskBoundary,
        rawType: rawType,
        status: status,
        title: tb['taskName']?.toString() ?? 'Task',
        subtitle: tb['taskStatus']?.toString() ?? '',
        text: tb['taskSummary']?.toString() ?? '',
        raw: json,
      );
    }

    if (json['errorMessage'] is Map<String, dynamic> || json['error'] is Map<String, dynamic>) {
      final err = (json['errorMessage']?['error'] ?? json['error']) as Map<String, dynamic>?;
      final msg = err?['userErrorMessage']?.toString() ??
          err?['shortError']?.toString() ??
          err?['fullError']?.toString() ??
          'Error';
      return ChatStep(
        index: index,
        kind: ChatStepKind.error,
        rawType: rawType,
        status: status,
        title: 'Error',
        text: msg,
        raw: json,
      );
    }

    if (json['grepSearch'] is Map<String, dynamic> ||
        json['find'] is Map<String, dynamic> ||
        json['codeSearch'] is Map<String, dynamic> ||
        json['searchWeb'] is Map<String, dynamic>) {
      final payload = (json['grepSearch'] ??
          json['find'] ??
          json['codeSearch'] ??
          json['searchWeb']) as Map<String, dynamic>;
      final query = payload['query']?.toString() ??
          payload['pattern']?.toString() ??
          payload['searchPathUri']?.toString() ??
          '';
      return ChatStep(
        index: index,
        kind: ChatStepKind.search,
        rawType: rawType,
        status: status,
        title: _prettyStepType(rawType),
        text: query,
        raw: json,
      );
    }

    return ChatStep(
      index: index,
      kind: ChatStepKind.other,
      rawType: rawType,
      status: status,
      title: _prettyStepType(rawType),
      waitingForInteraction: waiting,
      requestedInteraction: reqInteraction,
      raw: json,
    );
  }
}

class FileDiffItem {
  const FileDiffItem({
    required this.uri,
    this.originalContent = '',
    this.modifiedContent = '',
    this.isArtifactFile = false,
    this.isNoop = false,
    this.hasModelEdited = false,
  });

  final String uri;
  final String originalContent;
  final String modifiedContent;
  final bool isArtifactFile;
  final bool isNoop;
  final bool hasModelEdited;

  String get displayName => _shortFileName(uri);

  factory FileDiffItem.fromJson(Map<String, dynamic> json) => FileDiffItem(
        uri: json['uri']?.toString() ?? '',
        originalContent: json['originalContent']?.toString() ?? '',
        modifiedContent: json['modifiedContent']?.toString() ?? '',
        isArtifactFile: json['isArtifactFile'] == true,
        isNoop: json['isNoop'] == true,
        hasModelEdited: json['hasModelEdited'] == true,
      );
}

class WorkspaceEntry {
  const WorkspaceEntry({
    required this.uri,
    required this.name,
    required this.isDirectory,
  });

  final String uri;
  final String name;
  final bool isDirectory;

  factory WorkspaceEntry.fromJson(Map<String, dynamic> json) {
    final uri = json['uri']?.toString() ?? '';
    final ft = json['fileType']?.toString() ?? '';
    final isDir = ft.contains('DIRECTORY') || ft == '2';
    return WorkspaceEntry(
      uri: uri,
      name: _shortFileName(uri),
      isDirectory: isDir,
    );
  }
}

class VcsChangeItem {
  const VcsChangeItem({
    required this.path,
    required this.status,
    this.staged = false,
  });

  final String path;
  final String status;
  final bool staged;

  factory VcsChangeItem.fromJson(Map<String, dynamic> json, {bool staged = false}) =>
      VcsChangeItem(
        path: json['path']?.toString() ??
            json['uri']?.toString() ??
            json['relativePath']?.toString() ??
            '',
        status: json['status']?.toString() ?? json['changeType']?.toString() ?? 'M',
        staged: staged,
      );
}

class VcsState {
  const VcsState({
    this.vcsType = '',
    this.currentRef = '',
    this.repoPath = '',
    this.commitsAhead = 0,
    this.commitsBehind = 0,
    this.stagedChanges = const [],
    this.workingChanges = const [],
  });

  final String vcsType;
  final String currentRef;
  final String repoPath;
  final int commitsAhead;
  final int commitsBehind;
  final List<VcsChangeItem> stagedChanges;
  final List<VcsChangeItem> workingChanges;

  factory VcsState.fromJson(Map<String, dynamic> json) {
    final st = (json['state'] as Map<String, dynamic>?) ?? json;
    final staged = (st['stagedChanges'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map((e) => VcsChangeItem.fromJson(e, staged: true))
        .toList();
    final working = (st['workingDirectoryChanges'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map((e) => VcsChangeItem.fromJson(e))
        .toList();
    return VcsState(
      vcsType: st['vcsType']?.toString() ?? '',
      currentRef: st['currentRef']?.toString() ?? '',
      repoPath: st['repoPath']?.toString() ?? '',
      commitsAhead: (st['commitsAhead'] as num?)?.toInt() ?? 0,
      commitsBehind: (st['commitsBehind'] as num?)?.toInt() ?? 0,
      stagedChanges: staged,
      workingChanges: working,
    );
  }
}

class TerminalSession {
  const TerminalSession({
    required this.terminalId,
    this.pid,
    this.title = 'Terminal',
    this.cwd = '',
    this.workspaceUri = '',
    this.output = '',
    this.exitCode,
  });

  final String terminalId;
  final int? pid;
  final String title;
  final String cwd;
  final String workspaceUri;
  final String output;
  final int? exitCode;

  TerminalSession copyWith({
    String? title,
    String? cwd,
    String? output,
    int? exitCode,
  }) =>
      TerminalSession(
        terminalId: terminalId,
        pid: pid,
        title: title ?? this.title,
        cwd: cwd ?? this.cwd,
        workspaceUri: workspaceUri,
        output: output ?? this.output,
        exitCode: exitCode ?? this.exitCode,
      );

  factory TerminalSession.fromJson(Map<String, dynamic> json) => TerminalSession(
        terminalId: json['terminalId']?.toString() ?? '',
        pid: (json['pid'] as num?)?.toInt(),
        title: (json['title'] as String?)?.isNotEmpty == true
            ? json['title'] as String
            : 'Terminal',
        cwd: json['cwd']?.toString() ?? '',
        workspaceUri: json['workspaceUri']?.toString() ?? '',
      );
}

class McpServerItem {
  const McpServerItem({
    required this.name,
    required this.status,
    this.error = '',
    this.tools = const [],
    this.authUrl = '',
    this.hasAuthToken = false,
    this.needsPluginSignIn = false,
    this.disabled = false,
  });

  final String name;
  final String status;
  final String error;
  final List<String> tools;
  final String authUrl;
  final bool hasAuthToken;
  final bool needsPluginSignIn;
  final bool disabled;

  factory McpServerItem.fromJson(Map<String, dynamic> json) {
    final spec = json['spec'] as Map<String, dynamic>? ?? const {};
    final info = json['serverInfo'] as Map<String, dynamic>? ?? const {};
    final rawTools = json['tools'] as List<dynamic>? ?? const [];
    final toolNames = rawTools
        .whereType<Map<String, dynamic>>()
        .map((t) => t['name']?.toString() ?? '')
        .where((s) => s.isNotEmpty)
        .toList();
    return McpServerItem(
      name: spec['serverName']?.toString() ??
          info['name']?.toString() ??
          spec['name']?.toString() ??
          'MCP Server',
      status: json['status']?.toString() ?? 'UNKNOWN',
      error: json['error']?.toString() ?? '',
      tools: toolNames,
      authUrl: json['authUrl']?.toString() ?? '',
      hasAuthToken: json['hasAuthToken'] == true,
      needsPluginSignIn: json['needsPluginSignIn'] == true,
      disabled: spec['disabled'] == true,
    );
  }
}

class CustomizationItem {
  const CustomizationItem({
    required this.kind,
    required this.name,
    this.description = '',
    this.path = '',
    this.scope = '',
    this.content = '',
    this.isBuiltin = false,
  });

  final String kind; // skill | rule | workflow
  final String name;
  final String description;
  final String path;
  final String scope;
  final String content;
  final bool isBuiltin;

  factory CustomizationItem.fromWorkflowSpec(String kind, Map<String, dynamic> json) =>
      CustomizationItem(
        kind: kind,
        name: (json['displayName'] as String?)?.isNotEmpty == true
            ? json['displayName'] as String
            : (json['name']?.toString() ?? 'Unnamed'),
        description: json['description']?.toString() ?? '',
        path: json['path']?.toString() ?? '',
        scope: json['scope']?.toString() ?? '',
        content: json['content']?.toString() ?? '',
        isBuiltin: json['isBuiltin'] == true,
      );

  factory CustomizationItem.fromRule(Map<String, dynamic> json) => CustomizationItem(
        kind: 'rule',
        name: json['title']?.toString() ?? json['memoryId']?.toString() ?? 'Rule',
        path: json['absolutePath']?.toString() ?? '',
        scope: json['scope']?.toString() ?? '',
        content: json['textMemory']?['content']?.toString() ?? '',
      );
}

class PluginItem {
  const PluginItem({
    required this.id,
    required this.name,
    this.description = '',
    this.version = '',
    this.enabled = true,
    this.homepage = '',
    this.accountsCount = 0,
  });

  final String id;
  final String name;
  final String description;
  final String version;
  final bool enabled;
  final String homepage;
  final int accountsCount;

  factory PluginItem.fromJson(Map<String, dynamic> json) => PluginItem(
        id: json['id']?.toString() ?? json['name']?.toString() ?? '',
        name: (json['displayName'] as String?)?.isNotEmpty == true
            ? json['displayName'] as String
            : (json['name']?.toString() ?? 'Plugin'),
        description: json['description']?.toString() ?? '',
        version: json['version']?.toString() ?? json['runtimeVersion']?.toString() ?? '',
        enabled: json['disabled'] != true,
        homepage: json['homepage']?.toString() ?? '',
        accountsCount: (json['accounts'] as List<dynamic>? ?? const []).length,
      );
}

class CoreEvent {
  const CoreEvent({required this.type, required this.raw});

  final String type;
  final Map<String, dynamic> raw;

  factory CoreEvent.fromJson(Map<String, dynamic> json) => CoreEvent(
        type: json['type']?.toString() ?? 'unknown',
        raw: json,
      );
}

DateTime? _parseTimestamp(Object? value) {
  if (value == null) return null;
  if (value is String && value.isNotEmpty) {
    return DateTime.tryParse(value);
  }
  if (value is Map<String, dynamic>) {
    final secs = int.tryParse(value['seconds']?.toString() ?? '');
    if (secs != null) {
      return DateTime.fromMillisecondsSinceEpoch(secs * 1000, isUtc: true);
    }
  }
  return null;
}

String _shortFileName(String uri) {
  if (uri.isEmpty) return '';
  final decoded = Uri.decodeFull(uri);
  final normalized = decoded.replaceAll('\\', '/');
  final parts = normalized.split('/').where((p) => p.isNotEmpty).toList();
  return parts.isEmpty ? uri : parts.last;
}

String _prettyStepType(String raw) {
  final cleaned = raw
      .replaceFirst('CORTEX_STEP_TYPE_', '')
      .replaceAll('_', ' ')
      .toLowerCase();
  if (cleaned.isEmpty) return 'Step';
  return cleaned
      .split(' ')
      .map((w) => w.isEmpty ? '' : '${w[0].toUpperCase()}${w.substring(1)}')
      .join(' ');
}

String decodeBase64Utf8(String b64) {
  try {
    return utf8.decode(base64Decode(b64), allowMalformed: true);
  } catch (_) {
    return b64;
  }
}

String pathToFileUri(String fsPath) {
  if (fsPath.startsWith('file://')) return fsPath;
  return Uri.file(fsPath).toString();
}

String fileUriToPath(String uri) {
  if (!uri.startsWith('file://')) return uri;
  try {
    return Uri.parse(uri).toFilePath();
  } catch (_) {
    return uri;
  }
}
