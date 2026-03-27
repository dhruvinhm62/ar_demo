import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_ra_availability/flutter_ra_availability.dart';
import '../../models/ar_model.dart';
import '../../services/ar_service.dart';
import '../../services/permission_service.dart';
import 'ar_event.dart';
import 'ar_state.dart';

/// ArBloc orchestrates the AR experience.
///
/// It coordinates:
///  - Camera permission requests ([PermissionService])
///  - AR session operations ([ArService])
///  - UI state transitions via emitted [ArState]s
class ArBloc extends Bloc<ArEvent, ArState> {
  final ArService arService;
  final PermissionService permissionService;

  // Currently selected model – kept locally so all states can carry it
  ArModel _currentModel = ArModelCatalogue.defaultModel;

  ArBloc({
    required this.arService,
    required this.permissionService,
  }) : super(const ArInitialState()) {
    on<ArCheckPermissionEvent>(_onCheckPermission);
    on<ArCheckSupportEvent>(_onCheckSupport);
    on<ArSelectModelEvent>(_onSelectModel);
    on<ArObjectLoadedEvent>(_onObjectLoaded);
    on<ArResetSceneEvent>(_onResetScene);
    on<ArErrorEvent>(_onError);
  }

  // ── Handlers ──────────────────────────────────────────────────────────────

  Future<void> _onCheckPermission(
    ArCheckPermissionEvent event,
    Emitter<ArState> emit,
  ) async {
    // Pre-flight check: ensure AR is supported before even asking for permissions
    final isSupported = (await RaAvailability.isSupported) ?? false;
    if (!isSupported) {
      emit(ArUnsupportedState(
        message: 'This device does not support Augmented Reality features.',
        selectedModel: _currentModel,
      ));
      return;
    }

    final granted = await permissionService.requestCameraPermission();
    if (granted) {
      emit(ArPermissionGrantedState(selectedModel: _currentModel));
    } else {
      emit(const ArPermissionDeniedState());
    }
  }

  Future<void> _onCheckSupport(
    ArCheckSupportEvent event,
    Emitter<ArState> emit,
  ) async {
    final isSupported = (await RaAvailability.isSupported) ?? false;
    if (isSupported) {
      // If supported, transition to permission check
      add(const ArCheckPermissionEvent());
    } else {
      emit(ArUnsupportedState(
        message: 'Your device is not compatible with Google Play Services for AR or ARKit.',
        selectedModel: _currentModel,
      ));
    }
  }

  void _onSelectModel(
    ArSelectModelEvent event,
    Emitter<ArState> emit,
  ) {
    _currentModel = event.model;
    // Emit the appropriate state carrying the new model
    if (state is ArObjectPlacedState) {
      // Keep object placed view with updated selected model info
      emit(ArObjectPlacedState(placedModel: _currentModel));
    } else if (state is ArUnsupportedState) {
      // Allow switching models even in unsupported mode for the 3D viewer
      emit(ArUnsupportedState(
        message: (state as ArUnsupportedState).message,
        selectedModel: _currentModel,
      ));
    } else {
      emit(ArPermissionGrantedState(selectedModel: _currentModel));
    }
  }


  void _onObjectLoaded(
    ArObjectLoadedEvent event,
    Emitter<ArState> emit,
  ) {
    emit(ArObjectPlacedState(placedModel: _currentModel));
  }

  Future<void> _onResetScene(
    ArResetSceneEvent event,
    Emitter<ArState> emit,
  ) async {
    await arService.removeAllObjects();
    emit(ArResetState(selectedModel: _currentModel));
    // Immediately transition to ready state
    emit(ArPermissionGrantedState(selectedModel: _currentModel));
  }


  void _onError(
    ArErrorEvent event,
    Emitter<ArState> emit,
  ) {
    emit(ArErrorState(message: event.message, selectedModel: _currentModel));
  }

  @override
  Future<void> close() async {
    await arService.dispose();
    return super.close();
  }
}
