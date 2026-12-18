import 'package:agy_client/core/agy_ffi.dart';
import 'package:agy_client/core/models.dart';

class FakeNativeBackend extends MockAgyCoreBackend {
  FakeNativeBackend({
    this.nativeLoaded = true,
    this.alphaState = 'unpatched',
    this.canRestore = false,
    this.serverState = 'stopped',
    ClientSettings? initialSettings,
  }) : _storedSettings = initialSettings ?? const ClientSettings();

  final bool nativeLoaded;
  String alphaState;
  bool canRestore;
  String serverState;
  ClientSettings _storedSettings;
  int startServerCalls = 0;
  int stopServerCalls = 0;
  int stopServerAsyncCalls = 0;
  String? lastStartedBinaryPath;

  @override
  bool get isNativeLoaded => nativeLoaded;

  @override
  ClientSettings init({String? dataDir}) => _storedSettings;

  @override
  ClientSettings getClientSettings() => _storedSettings;

  @override
  ClientSettings saveClientSettings(ClientSettings settings) {
    _storedSettings = settings;
    return _storedSettings;
  }

  @override
  ServerStatus getServerStatus() => ServerStatus(
        state: serverState,
        port: serverState == 'running' ? 7671 : 0,
        pid: serverState == 'running' ? 4242 : null,
      );

  @override
  ServerStatus stopServer() {
    stopServerCalls++;
    serverState = 'stopped';
    return getServerStatus();
  }

  @override
  ServerStatus stopServerAsync() {
    stopServerAsyncCalls++;
    serverState = 'stopped';
    return getServerStatus();
  }

  @override
  void startServerAsync({
    String? binaryPath,
    String? appDataDir,
    String? profileId,
    bool isolated = false,
  }) {
    startServerCalls++;
    lastStartedBinaryPath = binaryPath;
    serverState = 'running';
  }

  @override
  Map<String, dynamic> getAlphaGateState() => {
        'state': alphaState,
        'canRestore': canRestore,
      };
}
