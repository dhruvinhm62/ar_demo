import 'dart:io';
import 'dart:math' as math;

import 'package:ar_flutter_plugin/datatypes/hittest_result_types.dart';
import 'package:ar_flutter_plugin/datatypes/node_types.dart';
import 'package:ar_flutter_plugin/managers/ar_anchor_manager.dart';
import 'package:ar_flutter_plugin/managers/ar_location_manager.dart';
import 'package:ar_flutter_plugin/managers/ar_object_manager.dart';
import 'package:ar_flutter_plugin/managers/ar_session_manager.dart';
import 'package:ar_flutter_plugin/models/ar_anchor.dart';
import 'package:ar_flutter_plugin/models/ar_hittest_result.dart';
import 'package:ar_flutter_plugin/models/ar_node.dart';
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
  
  /// Mapping to track which anchor belongs to which node for clean removal.
  final Map<String, ARAnchor> _nodeNameToAnchor = {};
  
  /// Mapping to track the current rotation angle (degrees) for each node.
  final Map<String, double> _nodeRotations = {};

  /// Memory of the last valid world transform (used for "ground" height fallback).
  vm.Matrix4? _lastValidTransform;

  bool get hasObjects => _nodes.isNotEmpty;

  /// Holds the currently selected node (if any).
  final ValueNotifier<ARNode?> selectedNodeNotifier = ValueNotifier(null);

  // ── Initialisation ────────────────────────────────────────────────────────

  /// Wires up all managers after ARView.onARViewCreated fires.
  /// [onPlaneOrPointTap] is forwarded directly to ARSessionManager so the
  /// screen can react to plane taps without going through this service.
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

    // Assign the tap handler
    _sessionManager!.onPlaneOrPointTap = (hits) {
      selectedNodeNotifier.value = null; // deselect on plane tap
      onPlaneOrPointTap(hits);
    };

    // Configure the AR session 
    _sessionManager!.onInitialize(
      showAnimatedGuide: true,
      showFeaturePoints: false,
      showPlanes: true,
      customPlaneTexturePath: null,
      showWorldOrigin: false,
      handlePans: true,
      handleRotation: false,
    );

    // Initialise the object manager
    _objectManager!.onInitialize();
    _objectManager!.onNodeTap = (nodes) {
      if (nodes.isNotEmpty) {
        final nodeName = nodes.first;
        final node = _nodes.firstWhere((n) => n.name == nodeName);
        selectedNodeNotifier.value = node;
        // Enter edit mode when a node is tapped
        isPositionConfirmedNotifier.value = false;
      }
    };
  }

  // ── Placement via hit-test result ─────────────────────────────────────────

  /// Places [model] at the location of [hitResult] (e.g. from a plane tap).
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
      // Only place on detected planes
      if (hitResult.type != ARHitTestResultType.plane) {
        // Accept points too for wider compatibility
        if (hitResult.type != ARHitTestResultType.point) {
          onPlaced(false, 'No plane hit – aim at a flat surface');
          return;
        }
      }

      // Ensure the GLB asset is available in the app's document directory
      final docDir = await getApplicationDocumentsDirectory();
      final filename = model.glbUrl.split('/').last;
      final file = File('${docDir.path}/$filename');
      
      if (!await file.exists()) {
        final byteData = await rootBundle.load(model.glbUrl);
        await file.writeAsBytes(byteData.buffer.asUint8List(
          byteData.offsetInBytes, 
          byteData.lengthInBytes,
        ));
      }

      final node = ARNode(
        name: DateTime.now().millisecondsSinceEpoch.toString(),
        type: NodeType.fileSystemAppFolderGLB,
        uri: filename,
        scale: vm.Vector3(0.1, 0.1, 0.1),
        // Position the node at the world coordinates from the hit test
        position: hitResult.worldTransform.getTranslation(),
        rotation: vm.Vector4(1.0, 0.0, 0.0, 0.0),
      );

      // Add the node WITHOUT a planeAnchor to avoid native plane clamping
      final didAddNode = await _objectManager!.addNode(node) ?? false;

      if (didAddNode) {
        _nodes.add(node);
        // Automatically select and enter edit mode for the newly placed node
        selectedNodeNotifier.value = node;
        isPositionConfirmedNotifier.value = false;
        onPlaced(true, null);
      } else {
        onPlaced(false, 'Failed to render 3D model');
      }
    } catch (e) {
      onPlaced(false, e.toString());
    }
  }

  // ── Removing / Reset ──────────────────────────────────────────────────────

  /// Removes the currently selected node
  Future<void> removeSelectedNode() async {
    final node = selectedNodeNotifier.value;
    if (node == null) return;
    
    // 1. Remove node from scene
    await _objectManager?.removeNode(node);
    _nodes.removeWhere((n) => n.name == node.name);
    
    // 2. Remove associated anchor (CRITICAL for full deletion)
    final anchor = _nodeNameToAnchor.remove(node.name);
    if (anchor != null) {
      await _anchorManager?.removeAnchor(anchor);
      _anchors.removeWhere((a) => a.name == anchor.name);
    }
    
    selectedNodeNotifier.value = null;
  }

  /// Rotates the currently selected node by a delta angle (in radians)
  /// around the vertical Y-axis.
  void rotateSelectedNode(double deltaRadians) {
    final node = selectedNodeNotifier.value;
    if (node == null) return;

    // Apply rotation around the Y-axis
    // The plugin expects Matrix3 for rotation in some versions
    final deltaRotation = vm.Matrix3.rotationY(deltaRadians);
    node.rotation = deltaRotation * node.rotation;
    
    // Update tracked angle
    final currentDegrees = _nodeRotations[node.name] ?? 0.0;
    _nodeRotations[node.name] = (currentDegrees + (deltaRadians * 180 / math.pi)) % 360;
  }

  /// Sets the absolute rotation of the currently selected node in degrees.
  void setNodeRotation(double degrees) {
    final node = selectedNodeNotifier.value;
    if (node == null) return;
    
    final radians = degrees * math.pi / 180;
    node.rotation = vm.Matrix3.rotationY(radians);
    _nodeRotations[node.name] = degrees;
  }

  /// Gets the current rotation of the selected node in degrees.
  double get selectedNodeRotation => 
    selectedNodeNotifier.value != null ? (_nodeRotations[selectedNodeNotifier.value!.name] ?? 0.0) : 0.0;


  /// Removes all placed nodes and anchors from the scene.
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
  }

  // ── Disposal ──────────────────────────────────────────────────────────────

  /// Cleans up the AR session. Called by ArBloc.close().
  Future<void> dispose() async {
    await removeAllObjects();
    await _sessionManager?.dispose();
    selectedNodeNotifier.dispose();
  }

  /// Moves the currently selected node in world space.
  /// This is the most robust way to allow unrestricted movement without a camera matrix.
  void moveSelectedNodeWorld(double dx, double dy) {
    final node = selectedNodeNotifier.value;
    if (node == null) return;

    // Map screen deltas (dx, dy) to world XZ plane (X, Z)
    // Positive dx -> Right (X), Positive dy -> Back (Z)
    // Further objects move more to maintain "follow-the-finger" feel
    final distance = node.position.length;
    // Boosted sensitivity slightly for better feedback
    final sensitivity = (distance * 0.002).clamp(0.002, 0.05);

    final delta = vm.Vector3(dx * sensitivity, 0, dy * sensitivity);
    
    // Update position directly via vector addition
    node.position = node.position + delta;
  }

  /// Locks the current position of the selected node.
  void confirmPosition() {
    isPositionConfirmedNotifier.value = true;
  }

  /// Unlocks the position of the selected node for editing.
  void enterEditMode() {
    isPositionConfirmedNotifier.value = false;
  }

  /// Converts degrees to radians.
  static double toRad(double deg) => deg * math.pi / 180;
}
