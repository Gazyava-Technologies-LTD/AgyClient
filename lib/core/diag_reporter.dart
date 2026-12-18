typedef DiagLogSink = void Function(String level, String tag, String message);

DiagLogSink? _diagSink;
final Map<String, DateTime> _recentErrors = <String, DateTime>{};
const Duration _kErrorDedupeWindow = Duration(seconds: 5);
const int _kMaxRecentErrors = 64;

void registerDiagLogSink(DiagLogSink? sink) {
  _diagSink = sink;
}

void unregisterDiagLogSink(DiagLogSink sink) {
  if (identical(_diagSink, sink)) {
    _diagSink = null;
  }
}

/// Records a caught, non-fatal error to the persistent diagnostic log without
/// letting it fail silently. Repeated identical errors within 5 seconds are
/// deduplicated to prevent flooding the log file.
void reportCaughtError(
  String scope,
  Object error, [
  StackTrace? stack,
  String level = 'WARN',
]) {
  final sink = _diagSink;
  if (sink == null) return;
  final errText = error.toString();
  final key = '$level|$scope|$errText';
  final now = DateTime.now();
  final last = _recentErrors[key];
  if (last != null && now.difference(last) < _kErrorDedupeWindow) {
    return;
  }
  if (_recentErrors.length >= _kMaxRecentErrors) {
    _recentErrors.remove(_recentErrors.keys.first);
  }
  _recentErrors[key] = now;
  final message = stack != null ? '$errText\n$stack' : errText;
  sink(level, scope, message);
}
