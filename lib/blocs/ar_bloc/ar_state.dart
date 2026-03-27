import 'package:equatable/equatable.dart';
import '../../models/ar_model.dart';

// ─────────────────────────────────────────────────────────────
// AR BLoC States
// Each state represents a distinct phase of the AR experience.
// ─────────────────────────────────────────────────────────────

abstract class ArState extends Equatable {
  const ArState();

  @override
  List<Object?> get props => [];
}

/// Initial state – waiting for permission check.
class ArInitialState extends ArState {
  const ArInitialState();
}

/// Camera permission is granted; AR session is ready.
/// [selectedModel] is the model currently chosen for placement.
class ArPermissionGrantedState extends ArState {
  final ArModel selectedModel;
  const ArPermissionGrantedState({required this.selectedModel});

  @override
  List<Object?> get props => [selectedModel];
}

/// Camera permission was denied by the user.
class ArPermissionDeniedState extends ArState {
  const ArPermissionDeniedState();
}

/// AR is not supported on this device.
class ArUnsupportedState extends ArState {
  final String message;
  final ArModel selectedModel;
  const ArUnsupportedState({
    required this.message,
    required this.selectedModel,
  });

  @override
  List<Object?> get props => [message, selectedModel];
}

/// A model placement is in progress (downloading / rendering).
class ArLoadingState extends ArState {
  final ArModel selectedModel;
  const ArLoadingState({required this.selectedModel});

  @override
  List<Object?> get props => [selectedModel];
}

/// A 3D object is currently placed in the scene.
class ArObjectPlacedState extends ArState {
  final ArModel placedModel;
  const ArObjectPlacedState({required this.placedModel});

  @override
  List<Object?> get props => [placedModel];
}

/// The scene was reset – all objects removed.
class ArResetState extends ArState {
  final ArModel selectedModel;
  const ArResetState({required this.selectedModel});

  @override
  List<Object?> get props => [selectedModel];
}

/// An error occurred in the AR session.
class ArErrorState extends ArState {
  final String message;
  final ArModel selectedModel;
  const ArErrorState({required this.message, required this.selectedModel});

  @override
  List<Object?> get props => [message, selectedModel];
}
