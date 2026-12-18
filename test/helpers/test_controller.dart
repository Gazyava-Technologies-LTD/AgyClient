import 'package:agy_client/core/agy_controller.dart';
import 'package:agy_client/core/agy_ffi.dart';

AgyController createTestController() =>
    AgyController(backend: MockAgyCoreBackend());
