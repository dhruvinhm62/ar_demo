import 'package:equatable/equatable.dart';
import '../../models/ar_model.dart';

// ─────────────────────────────────────────────────────────────
// AR BLoC Events
// Each event corresponds to a user action or system trigger.
// ─────────────────────────────────────────────────────────────

abstract class ArEvent extends Equatable {
  const ArEvent();

  @override
  List<Object?> get props => [];
}

/// Request (or re-check) camera permission on app startup.
class ArCheckPermissionEvent extends ArEvent {
  const ArCheckPermissionEvent();
}

/// Check if the device supports AR.
class ArCheckSupportEvent extends ArEvent {
  const ArCheckSupportEvent();
}

/// User selected a different 3D model from the catalogue.
class ArSelectModelEvent extends ArEvent {
  final ArModel model;
  const ArSelectModelEvent(this.model);

  @override
  List<Object?> get props => [model];
}


/// User tapped the "Reset / Remove All" button.
class ArResetSceneEvent extends ArEvent {
  const ArResetSceneEvent();
}


/// Internal: model has finished loading (called from AR service callback).
class ArObjectLoadedEvent extends ArEvent {
  const ArObjectLoadedEvent();
}

/// Internal: an error occurred during an AR operation.
class ArErrorEvent extends ArEvent {
  final String message;
  const ArErrorEvent(this.message);

  @override
  List<Object?> get props => [message];
}
