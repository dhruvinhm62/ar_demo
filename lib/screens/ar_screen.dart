import 'package:ar_demo/blocs/ar_bloc/ar_bloc.dart';
import 'package:ar_flutter_plugin_plus/ar_flutter_plugin.dart';
import 'package:ar_flutter_plugin_plus/datatypes/config_planedetection.dart';
import 'package:ar_flutter_plugin_plus/managers/ar_anchor_manager.dart';
import 'package:ar_flutter_plugin_plus/managers/ar_location_manager.dart';
import 'package:ar_flutter_plugin_plus/managers/ar_object_manager.dart';
import 'package:ar_flutter_plugin_plus/managers/ar_session_manager.dart';
import 'package:ar_flutter_plugin_plus/models/ar_hittest_result.dart';
import 'package:ar_flutter_plugin_plus/models/ar_node.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../blocs/ar_bloc/ar_event.dart';
import '../blocs/ar_bloc/ar_state.dart';
import '../models/ar_model.dart';
import '../services/ar_service.dart';
import '../widgets/ar_controls_overlay.dart';
import '../widgets/ar_unsupported_view.dart';
import '../widgets/model_selector_sheet.dart';

/// ArScreen – the main Augmented Reality experience screen.
///
/// Hosts the ARView fullscreen and overlays the controls on top.
/// Delegates AR operations to [ArService] and state to [ArBloc].
class ArScreen extends StatefulWidget {
  const ArScreen({super.key});

  @override
  State<ArScreen> createState() => _ArScreenState();
}

class _ArScreenState extends State<ArScreen> {
  late final ArService _arService;

  bool _isPlacing = false;
  
  @override
  void initState() {
    super.initState();
    _arService = context.read<ArBloc>().arService;
    // Trigger the AR support check on entry
    context.read<ArBloc>().add(const ArCheckSupportEvent());
  }

  // ── AR Manager wiring ──────────────────────────────────────────────────────

  /// Called by ARView once the native AR view is ready.
  void _onARViewCreated(
    ARSessionManager sessionManager,
    ARObjectManager objectManager,
    ARAnchorManager anchorManager,
    ARLocationManager locationManager,
  ) {
    // Wire up the service – pass the plane-tap handler so we get callbacks
    _arService.onARViewCreated(
      sessionManager,
      objectManager,
      anchorManager,
      locationManager,
      onPlaneOrPointTap: _onPlaneTap,
    );
  }

  /// Fires when the user taps on a detected plane or feature point.
  void _onPlaneTap(List<ARHitTestResult> hits) {
    if (hits.isEmpty) return;
    
    // Once a model is placed, ignore further ground taps.
    // The user must tap the model directly to edit it.
    if (_arService.hasObjects) {
      debugPrint('AR: Object already exists. Ignoring ground tap.');
      return;
    }

    final state = context.read<ArBloc>().state;

    // Don't stack placements while one is loading
    if (state is ArLoadingState) return;

    // Pick the currently selected model from state
    ArModel model = ArModelCatalogue.defaultModel;
    if (state is ArPermissionGrantedState) model = state.selectedModel;
    if (state is ArObjectPlacedState) model = state.placedModel;
    if (state is ArResetState) model = state.selectedModel;
    if (state is ArErrorState) model = state.selectedModel;

    // Show non-blocking loading
    setState(() => _isPlacing = true);

    // Actually place the object
    _arService.placeObjectAt(hits.first, model, (success, error) {
      if (!mounted) return;
      setState(() => _isPlacing = false);
      
      if (success) {
        context.read<ArBloc>().add(const ArObjectLoadedEvent());
      } else {
        context.read<ArBloc>().add(ArErrorEvent(error ?? 'Placement failed'));
      }
    });
  }

  // ── Image capture ──────────────────────────────────────────────────────────


  // ── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return BlocListener<ArBloc, ArState>(
      listener: (context, state) {
        if (state is ArPermissionDeniedState) _showPermissionDeniedDialog();
        if (state is ArErrorState) _showErrorSnackBar(state.message);
      },
      child: PopScope(
        onPopInvokedWithResult: (didPop, result) {
          if (didPop) {
            // Reset the AR session and UI state whenever we leave the screen.
            // This ensures that when we return, we start with a clean slate
            // and no persistent manipulation controls from the previous session.
            context.read<ArBloc>().add(const ArResetSceneEvent());
          }
        },
        child: Scaffold(
          backgroundColor: Colors.black,
          extendBodyBehindAppBar: true,
          appBar: _buildAppBar(),
          body: Stack(
          children: [
            // ── Full-screen AR view ──────────────────────────────────────
            // NOTE: onPlaneOrPointTap is set on ARSessionManager, not ARView
            BlocBuilder<ArBloc, ArState>(
              buildWhen: (prev, curr) =>
                  curr is ArUnsupportedState ||
                  curr is ArPermissionGrantedState ||
                  curr is ArInitialState,
              builder: (context, state) {
                if (state is ArUnsupportedState) {
                  return ArUnsupportedView(
                    message: state.message,
                    model: state.selectedModel,
                  );
                }
                if (state is ArInitialState) {
                  return const Scaffold(backgroundColor: Colors.black);
                }

                // ── AR View + Gesture Layer ──────────────────────────────
                return ValueListenableBuilder<ARNode?>(
                  valueListenable: _arService.selectedNodeNotifier,
                  builder: (context, selectedNode, _) {
                    return ValueListenableBuilder<bool>(
                      valueListenable: _arService.isPositionConfirmedNotifier,
                      builder: (context, isConfirmed, _) {
                        final inEditMode =
                            selectedNode != null && !isConfirmed;

                        return Stack(
                          children: [
                            // ── Native ARView ──────────────────────────
                            // GestureDetector only intercepts during edit mode.
                            // When NOT in edit mode, touches pass through to
                            // the native AR layer for plane hit-testing.
                            GestureDetector(
                                behavior: inEditMode
                                    ? HitTestBehavior.opaque
                                    : HitTestBehavior.translucent,
                                onScaleStart: inEditMode
                                    ? (_) => _arService.storeInitialScale()
                                    : null,
                              onScaleUpdate: inEditMode
                                  ? (details) {
                                      if (details.pointerCount >= 2) {
                                        // Two-finger pinch → scale
                                        _arService
                                            .scaleSelectedNode(details.scale);
                                      } else if (details.pointerCount == 1) {
                                        // Single-finger drag → move
                                        _arService.moveSelectedNodeWorld(
                                          details.focalPointDelta.dx,
                                          details.focalPointDelta.dy,
                                        );
                                      }
                                    }
                                  : null,
                              child: ARView(
                                onARViewCreated: _onARViewCreated,
                                planeDetectionConfig:
                                    PlaneDetectionConfig.horizontalAndVertical,
                              ),
                            ),

                            // ── Center Reticle ─────────────────────────
                            // Shown only when no model is selected
                            if (selectedNode == null)
                              IgnorePointer(
                                child: Center(
                                  child: Stack(
                                    alignment: Alignment.center,
                                    children: [
                                      Container(
                                        width: 44,
                                        height: 44,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: Colors.white
                                                .withValues(alpha: 0.6),
                                            width: 2,
                                          ),
                                          boxShadow: [
                                            BoxShadow(
                                              color: Colors.black
                                                  .withValues(alpha: 0.2),
                                              blurRadius: 10,
                                            ),
                                          ],
                                        ),
                                      ),
                                      Container(
                                          width: 2,
                                          height: 12,
                                          color: Colors.white70),
                                      Container(
                                          width: 12,
                                          height: 2,
                                          color: Colors.white70),
                                      Container(
                                        width: 6,
                                        height: 6,
                                        decoration: const BoxDecoration(
                                          color: Color(0xFF00E5CC),
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),

                            // ── Edit-mode hint ─────────────────────────
                            if (inEditMode)
                              Positioned(
                                top: MediaQuery.of(context).padding.top + 60,
                                left: 0,
                                right: 0,
                                child: IgnorePointer(
                                  child: Center(
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 14, vertical: 6),
                                      decoration: BoxDecoration(
                                        color: Colors.black.withValues(
                                            alpha: 0.55),
                                        borderRadius: BorderRadius.circular(20),
                                      ),
                                      child: const Text(
                                        'Drag to move  •  Pinch to scale',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        );
                      },
                    );
                  },
                );
              },
            ),

            // ── Non-blocking Loading Indicator ───────────────────────────
            if (_isPlacing)
              Positioned(
                top: MediaQuery.of(context).padding.top + 56,
                left: 0,
                right: 0,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Color(0xFF00E5CC),
                          ),
                        ),
                        SizedBox(width: 10),
                        Text(
                          'Placing model...',
                          style: TextStyle(color: Colors.white, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

            // ── Controls overlay ─────────────────────────────────────────
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: BlocBuilder<ArBloc, ArState>(
                builder: (context, state) {
                  final isUnsupported = state is ArUnsupportedState;
                  return ArControlsOverlay(
                    arService: _arService,
                    onReset: () =>
                        context.read<ArBloc>().add(const ArResetSceneEvent()),
                    onChangeModel: () => _showModelSelector(context),
                    isUnsupportedMode: isUnsupported,
                  );
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

  // ── Helpers ────────────────────────────────────────────────────────────────

  PreferredSizeWidget _buildAppBar() {
    return AppBar(
      backgroundColor: Colors.transparent,
      elevation: 0,
      leading: IconButton(
        icon: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.45),
            shape: BoxShape.circle,
          ),
          child: const Icon(Icons.arrow_back_ios_new_rounded,
              color: Colors.white, size: 18),
        ),
        onPressed: () => Navigator.of(context).pop(),
      ),
      title: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(20),
        ),
        child: BlocBuilder<ArBloc, ArState>(
          builder: (context, state) {
            String label = 'Point at a flat surface';
            if (state is ArLoadingState) label = 'Loading model…';
            if (state is ArObjectPlacedState) label = 'Object placed! ✓';
            if (state is ArUnsupportedState) label = '3D Model Viewer';
            return Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            );
          },
        ),
      ),
      centerTitle: true,
    );
  }

  void _showModelSelector(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => BlocProvider.value(
        value: context.read<ArBloc>(),
        child: const ModelSelectorSheet(),
      ),
    );
  }

  void _showPermissionDeniedDialog() {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: const Color(0xFF1C2128),
        title: const Text('Camera Access Required',
            style: TextStyle(color: Colors.white)),
        content: const Text(
          'Please grant camera permission in Settings to use AR.',
          style: TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child:
                const Text('Cancel', style: TextStyle(color: Colors.white54)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('OK',
                style: TextStyle(color: Color(0xFF00E5CC))),
          ),
        ],
      ),
    );
  }

  void _showErrorSnackBar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: const Color(0xFFEF4444),
        behavior: SnackBarBehavior.floating,
        shape:
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        margin: const EdgeInsets.all(16),
      ),
    );
  }
}

// ── Image Source picker sheet ─────────────────────────────────────────────────

