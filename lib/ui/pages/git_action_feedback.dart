import '../../core/agy_controller.dart';

/// Returns null on success, otherwise a message for the current Git action.
/// The caller checks that the original workspace is still visible.
Future<String?> runGitActionForFeedback(
  AgyController controller,
  String label,
  Future<bool> Function() run,
) async {
  final previous = controller.lastError;
  try {
    final pending = run();
    // Commit clears the previous error before sending the RPC. A new failure
    // can then legitimately have the same message as the previous attempt.
    final cleared = controller.lastError == null;
    if (await pending) return null;
    final error = controller.lastError;
    if (error != null &&
        error.trim().isNotEmpty &&
        (cleared || error != previous)) {
      return '$label failed: $error';
    }
    return '$label failed';
  } catch (error) {
    return '$label failed: $error';
  }
}
