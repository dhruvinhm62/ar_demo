import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:ar_flutter_plugin_plus/datatypes/hittest_result_types.dart';
import 'package:ar_flutter_plugin_plus/datatypes/node_types.dart';
import 'package:ar_flutter_plugin_plus/managers/ar_anchor_manager.dart';
import 'package:ar_flutter_plugin_plus/managers/ar_location_manager.dart';
import 'package:ar_flutter_plugin_plus/managers/ar_object_manager.dart';
import 'package:ar_flutter_plugin_plus/managers/ar_session_manager.dart';
import 'package:ar_flutter_plugin_plus/models/ar_anchor.dart';
import 'package:ar_flutter_plugin_plus/models/ar_hittest_result.dart';
import 'package:ar_flutter_plugin_plus/models/ar_node.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:vector_math/vector_math_64.dart' as vm;
import '../models/ar_model.dart';

/// Callback fired when object placement finishes (success/failure).
typedef PlacementCallback = void Function(bool success, String? error);

/// ArService encapsulates all ARCore / ARKit session logic.
/// Bridges ar_flutter_plugin managers with the BLoC layer.
class ArService {
  // ── Manager references ────────────────────────────────────────────────────
  ARSessionManager? _sessionManager;
  ARObjectManager? _objectManager;
  ARAnchorManager? _anchorManager;

  final ValueNotifier<bool> isPositionConfirmedNotifier = ValueNotifier(true);

  /// All anchors and nodes currently placed in the session.
  final List<ARAnchor> _anchors = [];
  final List<ARNode> _nodes = [];

  /// Maps node name → its world-space anchor (for cleanup and re-anchoring).
  final Map<String, ARAnchor> _nodeNameToAnchor = {};

  /// Tracks the current rotation angle (degrees) for each node.
  final Map<String, double> _nodeRotations = {};

  /// Scale stored at pinch-start for relative scaling.
  double _initialScaleSetting = 0.2;
  double _currentScale = 0.2;
  double _currentRotation = 0.0; // in degrees
  vm.Vector3? _currentPosition;
  
  // Base rotation (identity)
  final vm.Quaternion _baseRotation = vm.Quaternion(0, 0, 0, 1);

  /// Tracks the last time a node was tapped to prevent simultaneous plane-tap placements.
  DateTime? _lastNodeTapTime;

  bool get hasObjects => _nodes.isNotEmpty;

  /// Currently selected node (null when nothing is selected).
  final ValueNotifier<ARNode?> selectedNodeNotifier = ValueNotifier(null);

  // ── Smooth movement state ─────────────────────────────────────────────────
  Timer? _poseUpdateTimer;
  Timer? _smoothingTimer;
  vm.Matrix4? _cachedCameraPose;
  vm.Vector3? _targetPosition;

  // ── Initialisation ────────────────────────────────────────────────────────

  Future<void> onARViewCreated(
    ARSessionManager sessionManager,
    ARObjectManager objectManager,
    ARAnchorManager anchorManager,
    ARLocationManager locationManager, {
    required void Function(List<ARHitTestResult>) onPlaneOrPointTap,
  }) async {
    _sessionManager = sessionManager;
    _objectManager = objectManager;
    _anchorManager = anchorManager;

    _sessionManager!.onPlaneOrPointTap = (hits) {
      debugPrint('AR: Plane/Point tap detected. Waiting to see if node tap fires...');
      
      // If we already have a model, ignore plane taps entirely.
      // This enforces "Only when the user taps directly on the model, it should become editable."
      if (hasObjects) {
        debugPrint('AR: Object already exists. Ignoring ground tap.');
        return;
      }

      Future.delayed(const Duration(milliseconds: 350), () {
        if (_lastNodeTapTime != null &&
            DateTime.now().difference(_lastNodeTapTime!) <
                const Duration(milliseconds: 800)) {
          debugPrint('AR: Node tap was detected recently. Cancelling plane placement.');
          return;
        }

        debugPrint('AR: No node tap detected within window. Proceeding with placement.');
        onPlaneOrPointTap(hits);
      });
    };

    _sessionManager!.onInitialize(
      showAnimatedGuide: true,
      showFeaturePoints: false,
      showPlanes: true,
      customPlaneTexturePath: null,
      showWorldOrigin: false,
      handleTaps: true,
      handlePans: false,
      handleRotation: false,
    );

    _objectManager!.onInitialize();
    _objectManager!.onNodeTap = (nodes) {
      debugPrint('AR: Node tap detected: $nodes');
      if (nodes.isNotEmpty) {
        _lastNodeTapTime = DateTime.now();
        final nodeName = nodes.first;
        final tapped = _nodes.firstWhere(
          (n) => n.name == nodeName,
          orElse: () => _nodes.first,
        );
        selectedNodeNotifier.value = tapped;
        isPositionConfirmedNotifier.value = false;
        
        // Sync local state from node properties
        _currentPosition = tapped.position.clone();
        _targetPosition = _currentPosition!.clone();
        _currentRotation = _nodeRotations[nodeName] ?? 0.0;
        _currentScale = tapped.scale.x;

        _startSmoothing();
        HapticFeedback.lightImpact();
      }
    };

    _startPoseUpdates();
  }

  // ── Smoothing Lifecycle ────────────────────────────────────────────────────

  void _startPoseUpdates() {
    _poseUpdateTimer?.cancel();
    _poseUpdateTimer = Timer.periodic(const Duration(milliseconds: 33), (_) async {
      if (_sessionManager != null) {
        _cachedCameraPose = await _sessionManager!.getCameraPose();
      }
    });
  }

  bool _isTransformDirty = false;

  void _startSmoothing() {
    if (_smoothingTimer != null && _smoothingTimer!.isActive) return;
    _smoothingTimer = Timer.periodic(const Duration(milliseconds: 16), (_) {
      final node = selectedNodeNotifier.value;
      if (node == null || _targetPosition == null) {
        _smoothingTimer?.cancel();
        return;
      }

      bool positionChanged = false;
      
      // Smoothly move the node position towards the target position
      // Using a lerp factor of 0.2 for natural feel
      if (_currentPosition != null) {
        final diff = _targetPosition! - _currentPosition!;
        
        if (diff.length > 0.001) {
          _currentPosition = _currentPosition! + (diff * 0.2);
          positionChanged = true;
        } else if (diff.length > 0.0) {
          _currentPosition = _targetPosition!.clone();
          positionChanged = true;
        }
      }

      if (positionChanged || _isTransformDirty) {
        _syncNode(node);
        _isTransformDirty = false;
      } else {
        // If nothing is moving or dirty, we can pause the timer
        _smoothingTimer?.cancel();
      }
    });
  }

  void _syncNode(ARNode node) {
    final pos = _currentPosition ?? node.position;
    final scale = vm.Vector3(_currentScale, _currentScale, _currentScale);
    
    // Always use a fresh, orthonormal rotation from the absolute angle.
    // Build the Matrix4 directly to avoid floating point drift and sign flips
    // caused by repeated decomposition in ARNode's individual property setters.
    final radians = _currentRotation * math.pi / 180;
    final rotation = vm.Quaternion.axisAngle(vm.Vector3(0, 1, 0), radians);
    
    node.transform = vm.Matrix4.compose(pos, rotation, scale);
  }

  // ── Placement ─────────────────────────────────────────────────────────────

  /// Places [model] at the location indicated by [hitResult].
  ///
  /// Uses [ARPlaneAnchor] to lock the node to the real-world surface so
  /// it remains fixed when the user moves the device.
  Future<void> placeObjectAt(
    ARHitTestResult hitResult,
    ArModel model,
    PlacementCallback onPlaced,
  ) async {
    if (_objectManager == null || _anchorManager == null) {
      onPlaced(false, 'AR session not ready');
      return;
    }

    try {
      if (hitResult.type != ARHitTestResultType.plane &&
          hitResult.type != ARHitTestResultType.point) {
        onPlaced(false, 'No plane detected – aim at a flat surface');
        return;
      }

      // ── Prepare GLB asset ─────────────────────────────────────────────
      final docDir = await getApplicationDocumentsDirectory();
      final filename = model.glbUrl.split('/').last;
      final file = File('${docDir.path}/$filename');

      if (!await file.exists()) {
        final byteData = await rootBundle.load(model.glbUrl);
        await file.writeAsBytes(
          byteData.buffer.asUint8List(
            byteData.offsetInBytes,
            byteData.lengthInBytes,
          ),
        );
      }

      // ── Single Model Enforcement ────────────────────────────────────────
      await removeAllObjects();

      final anchor = ARPlaneAnchor(transformation: hitResult.worldTransform);
      final anchorAdded = await _anchorManager!.addAnchor(anchor) ?? false;

      if (!anchorAdded) {
        await _placeNodeWithoutAnchor(file.path, hitResult, onPlaced);
        return;
      }

      _anchors.add(anchor);

      final node = ARNode(
        name: DateTime.now().millisecondsSinceEpoch.toString(),
        type: NodeType.fileSystemAppFolderGLB,
        uri: file.path,
        scale: vm.Vector3(0.2, 0.2, 0.2),
        position: vm.Vector3.zero(),
        rotation: vm.Vector4(1.0, 0.0, 0.0, 0.0),
      );

      final nodeAdded =
          await _objectManager!.addNode(node, planeAnchor: anchor) ?? false;

      if (nodeAdded) {
        _nodes.add(node);
        _nodeNameToAnchor[node.name] = anchor;
        selectedNodeNotifier.value = node;
        isPositionConfirmedNotifier.value = false;
        
        // Reset manipulation state for the newly placed node
        _currentPosition = node.position.clone();
        _targetPosition = _currentPosition!.clone();
        _currentRotation = 0.0;
        _currentScale = 0.2;
        _nodeRotations[node.name] = 0.0;

        _startSmoothing();
        HapticFeedback.mediumImpact();
        onPlaced(true, null);
      } else {
        await _anchorManager!.removeAnchor(anchor);
        _anchors.removeLast();
        await _placeNodeWithoutAnchor(file.path, hitResult, onPlaced);
      }
    } catch (e) {
      onPlaced(false, e.toString());
    }
  }

  /// Fallback placement: adds node directly to the world without an anchor.
  Future<void> _placeNodeWithoutAnchor(
    String filePath,
    ARHitTestResult hitResult,
    PlacementCallback onPlaced,
  ) async {
    // Enforce single model
    await removeAllObjects();

    final node = ARNode(
      name: DateTime.now().millisecondsSinceEpoch.toString(),
      type: NodeType.fileSystemAppFolderGLB,
      uri: filePath,
      scale: vm.Vector3(0.2, 0.2, 0.2),
      position: hitResult.worldTransform.getTranslation(),
      rotation: vm.Vector4(1.0, 0.0, 0.0, 0.0),
    );

    final nodeAdded = await _objectManager!.addNode(node) ?? false;
    if (nodeAdded) {
      _nodes.add(node);
      selectedNodeNotifier.value = node;
      isPositionConfirmedNotifier.value = false;
      _currentPosition = node.position.clone();
      _targetPosition = _currentPosition!.clone();
      _currentRotation = 0.0;
      _currentScale = 0.2;
      _nodeRotations[node.name] = 0.0;
      _startSmoothing();
      HapticFeedback.mediumImpact();
      onPlaced(true, null);
    } else {
      onPlaced(false, 'Failed to render 3D model');
    }
  }

  // ── Node manipulation ─────────────────────────────────────────────────────

  /// Moves the currently selected node in world space relative to camera orientation.
  /// dx/dy are screen-space pixel deltas from the gesture.
  void moveSelectedNodeWorld(double dx, double dy) {
    final node = selectedNodeNotifier.value;
    if (node == null || _cachedCameraPose == null || _targetPosition == null) return;

    final cameraPose = _cachedCameraPose!;
    
    // Extract right and forward vectors from camera pose
    // Row 0 = Right, Row 2 = Backward (so -Row 2 = Forward)
    final right = vm.Vector3(cameraPose.storage[0], cameraPose.storage[1], cameraPose.storage[2]);
    final forward = vm.Vector3(-cameraPose.storage[8], -cameraPose.storage[9], -cameraPose.storage[10]);

    // Flatten to horizontal plane to keep furniture on the floor
    right.y = 0;
    forward.y = 0;

    if (right.length > 0) right.normalize();
    if (forward.length > 0) forward.normalize();

    // Sensitivity maps screen pixels to meters roughly
    const double sensitivity = 0.0012;
    
    // dx maps to camera-right, dy maps to camera-backward
    // Inverted signs based on user feedback to match drag direction intuitively
    final delta = right * (-dx * sensitivity) + forward * (dy * sensitivity);
    
    _targetPosition = _targetPosition! + delta;
    _startSmoothing();
  }

  /// Rotates the currently selected node by a delta angle in radians (Y-axis).
  void rotateSelectedNode(double deltaRadians) {
    final node = selectedNodeNotifier.value;
    if (node == null) return;

    _currentRotation = (_currentRotation + (deltaRadians * 180 / math.pi)) % 360;
    _nodeRotations[node.name] = _currentRotation;
    _isTransformDirty = true;
    _startSmoothing();
  }

  /// Sets the absolute Y-axis rotation of the selected node (in degrees).
  void setNodeRotation(double degrees) {
    final node = selectedNodeNotifier.value;
    if (node == null) return;

    _currentRotation = degrees;
    _nodeRotations[node.name] = degrees;
    _isTransformDirty = true;
    _startSmoothing();
  }

  double get selectedNodeRotation =>
      selectedNodeNotifier.value != null
          ? (_nodeRotations[selectedNodeNotifier.value!.name] ?? 0.0)
          : 0.0;

  double get selectedNodeScale =>
      selectedNodeNotifier.value?.scale.x ?? 0.2;

  /// Stores current scale at pinch-start for relative scaling.
  void storeInitialScale() {
    _initialScaleSetting = selectedNodeNotifier.value?.scale.x ?? 0.2;
  }

  /// Scales the selected node by [factor] relative to scale at pinch-start.
  void scaleSelectedNode(double factor) {
    final node = selectedNodeNotifier.value;
    if (node == null) return;

    _currentScale = (_initialScaleSetting * factor).clamp(0.02, 5.0);
    _isTransformDirty = true;
    _startSmoothing();
  }

  // ── Confirm / Edit mode ───────────────────────────────────────────────────

  /// Confirms the current node's position and deselects it.
  /// The node remains anchored in world space.
  void confirmPosition() {
    isPositionConfirmedNotifier.value = true;
  }

  /// Re-enters edit mode for the selected node.
  void enterEditMode() {
    isPositionConfirmedNotifier.value = false;
  }

  // ── Removal ───────────────────────────────────────────────────────────────

  /// Removes the currently selected node and its anchor.
  Future<void> removeSelectedNode() async {
    final node = selectedNodeNotifier.value;
    if (node == null) return;

    await _objectManager?.removeNode(node);
    _nodes.removeWhere((n) => n.name == node.name);

    final anchor = _nodeNameToAnchor.remove(node.name);
    if (anchor != null) {
      await _anchorManager?.removeAnchor(anchor);
      _anchors.removeWhere((a) => a.name == anchor.name);
    }

    _nodeRotations.remove(node.name);
    _targetPosition = null;
    selectedNodeNotifier.value = null;
    isPositionConfirmedNotifier.value = true;
  }

  /// Removes every node and anchor from the scene.
  Future<void> removeAllObjects() async {
    for (final node in List.of(_nodes)) {
      await _objectManager?.removeNode(node);
    }
    for (final anchor in List.of(_anchors)) {
      await _anchorManager?.removeAnchor(anchor);
    }
    _nodes.clear();
    _anchors.clear();
    _nodeNameToAnchor.clear();
    _nodeRotations.clear();
    _currentRotation = 0.0;
    _currentScale = 0.2;
    _isTransformDirty = false;
    _targetPosition = null;
    selectedNodeNotifier.value = null;
    isPositionConfirmedNotifier.value = true;
  }

  // ── Disposal ──────────────────────────────────────────────────────────────

  Future<void> dispose() async {
    _poseUpdateTimer?.cancel();
    _smoothingTimer?.cancel();
    await removeAllObjects();
    await _sessionManager?.dispose();
    selectedNodeNotifier.dispose();
    isPositionConfirmedNotifier.dispose();
  }

  static double toRad(double deg) => deg * math.pi / 180;
}
