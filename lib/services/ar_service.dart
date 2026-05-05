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
  double _initialScaleSetting = 0.1;

  /// Tracks the last time a node was tapped to prevent simultaneous plane-tap placements.
  DateTime? _lastNodeTapTime;

  bool get hasObjects => _nodes.isNotEmpty;

  /// Currently selected node (null when nothing is selected).
  final ValueNotifier<ARNode?> selectedNodeNotifier = ValueNotifier(null);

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
      // Small delay to allow onNodeTap to be processed first if it occurs simultaneously.
      // This prevents placing a new model when the intention was to select an existing one.
      Future.delayed(const Duration(milliseconds: 150), () {
        if (_lastNodeTapTime != null &&
            DateTime.now().difference(_lastNodeTapTime!) <
                const Duration(milliseconds: 500)) {
          return;
        }

        // On plane tap: if no node is selected, forward for placement.
        // If a node IS selected in edit mode, tapping the plane deselects it.
        if (selectedNodeNotifier.value != null &&
            !isPositionConfirmedNotifier.value) {
          // User is in edit mode – don't place a second model, just deselect
          selectedNodeNotifier.value = null;
          isPositionConfirmedNotifier.value = true;
          return;
        }
        onPlaneOrPointTap(hits);
      });
    };

    _sessionManager!.onInitialize(
      showAnimatedGuide: true,
      showFeaturePoints: false,
      showPlanes: true,
      customPlaneTexturePath: null,
      showWorldOrigin: false,
      // CRITICAL: Set to false. When true, the native plugin moves nodes
      // in camera-relative space on drag, which causes the "anchored to screen"
      // appearance. We handle all gestures in Flutter ourselves.
      handlePans: false,
      handleRotation: false,
    );

    _objectManager!.onInitialize();
    _objectManager!.onNodeTap = (nodes) {
      if (nodes.isNotEmpty) {
        _lastNodeTapTime = DateTime.now();
        final nodeName = nodes.first;
        final tapped = _nodes.firstWhere(
          (n) => n.name == nodeName,
          orElse: () => _nodes.first,
        );
        selectedNodeNotifier.value = tapped;
        isPositionConfirmedNotifier.value = false;
        HapticFeedback.lightImpact();
      }
    };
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

      // ── Copy GLB asset to documents directory ─────────────────────────────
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

      // ── Create world-space anchor ─────────────────────────────────────────
      // The anchor transformation comes directly from ARCore/ARKit hit-testing
      // and is expressed in WORLD coordinates (meters from origin).
      // Attaching a node to this anchor pins it to the real-world surface.
      final anchor = ARPlaneAnchor(transformation: hitResult.worldTransform);
      final anchorAdded = await _anchorManager!.addAnchor(anchor) ?? false;

      if (!anchorAdded) {
        // Fallback: place WITHOUT anchor using world-space position.
        // The node's world position will still be correct; it just won't
        // be re-tracked if ARCore refines the surface map.
        await _placeNodeWithoutAnchor(file.path, hitResult, onPlaced);
        return;
      }

      _anchors.add(anchor);

      // ── Node with ZERO local position ────────────────────────────────────
      // Position (0,0,0) = sits exactly at the anchor origin in world space.
      final node = ARNode(
        name: DateTime.now().millisecondsSinceEpoch.toString(),
        type: NodeType.fileSystemAppFolderGLB,
        uri: file.path,
        scale: vm.Vector3(0.1, 0.1, 0.1),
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
        HapticFeedback.mediumImpact();
        onPlaced(true, null);
      } else {
        // Clean up the orphaned anchor
        await _anchorManager!.removeAnchor(anchor);
        _anchors.removeLast();
        // Try without anchor as last resort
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
    final node = ARNode(
      name: DateTime.now().millisecondsSinceEpoch.toString(),
      type: NodeType.fileSystemAppFolderGLB,
      uri: filePath,
      scale: vm.Vector3(0.1, 0.1, 0.1),
      position: hitResult.worldTransform.getTranslation(),
      rotation: vm.Vector4(1.0, 0.0, 0.0, 0.0),
    );

    final nodeAdded = await _objectManager!.addNode(node) ?? false;
    if (nodeAdded) {
      _nodes.add(node);
      selectedNodeNotifier.value = node;
      isPositionConfirmedNotifier.value = false;
      HapticFeedback.mediumImpact();
      onPlaced(true, null);
    } else {
      onPlaced(false, 'Failed to render 3D model');
    }
  }

  // ── Node manipulation ─────────────────────────────────────────────────────

  /// Moves the currently selected node in world space relative to camera orientation.
  /// dx/dy are screen-space pixel deltas from the gesture.
  Future<void> moveSelectedNodeWorld(double dx, double dy) async {
    final node = selectedNodeNotifier.value;
    if (node == null || _sessionManager == null) return;

    // Get the camera's orientation in world space
    final cameraPose = await _sessionManager!.getCameraPose();
    if (cameraPose == null) return;
    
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
    
    node.position = node.position + delta;
  }

  /// Rotates the currently selected node by a delta angle in radians (Y-axis).
  void rotateSelectedNode(double deltaRadians) {
    final node = selectedNodeNotifier.value;
    if (node == null) return;

    final deltaRotation = vm.Matrix3.rotationY(deltaRadians);
    node.rotation = deltaRotation * node.rotation;
    final cur = _nodeRotations[node.name] ?? 0.0;
    _nodeRotations[node.name] =
        (cur + (deltaRadians * 180 / math.pi)) % 360;
  }

  /// Sets the absolute Y-axis rotation of the selected node (in degrees).
  void setNodeRotation(double degrees) {
    final node = selectedNodeNotifier.value;
    if (node == null) return;

    final radians = degrees * math.pi / 180;
    node.rotation = vm.Matrix3.rotationY(radians);
    _nodeRotations[node.name] = degrees;
  }

  double get selectedNodeRotation =>
      selectedNodeNotifier.value != null
          ? (_nodeRotations[selectedNodeNotifier.value!.name] ?? 0.0)
          : 0.0;

  double get selectedNodeScale =>
      selectedNodeNotifier.value?.scale.x ?? 0.1;

  /// Stores current scale at pinch-start for relative scaling.
  void storeInitialScale() {
    _initialScaleSetting = selectedNodeNotifier.value?.scale.x ?? 0.1;
  }

  /// Scales the selected node by [factor] relative to scale at pinch-start.
  void scaleSelectedNode(double factor) {
    final node = selectedNodeNotifier.value;
    if (node == null) return;

    final newScale = (_initialScaleSetting * factor).clamp(0.02, 5.0);
    node.scale = vm.Vector3(newScale, newScale, newScale);
  }

  // ── Confirm / Edit mode ───────────────────────────────────────────────────

  /// Confirms the current node's position and deselects it.
  /// The node remains anchored in world space.
  void confirmPosition() {
    isPositionConfirmedNotifier.value = true;
    selectedNodeNotifier.value = null;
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
    selectedNodeNotifier.value = null;
    isPositionConfirmedNotifier.value = true;
  }

  // ── Disposal ──────────────────────────────────────────────────────────────

  Future<void> dispose() async {
    await removeAllObjects();
    await _sessionManager?.dispose();
    selectedNodeNotifier.dispose();
    isPositionConfirmedNotifier.dispose();
  }

  static double toRad(double deg) => deg * math.pi / 180;
}
