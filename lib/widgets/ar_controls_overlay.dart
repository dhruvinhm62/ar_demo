import 'package:ar_flutter_plugin/models/ar_node.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:vector_math/vector_math_64.dart' as vm;

import '../blocs/ar_bloc/ar_state.dart';
import '../blocs/ar_bloc/ar_bloc.dart';
import '../services/ar_service.dart';

/// Floating control bar displayed at the bottom of the AR screen.
///
/// Adapts its button set based on the current selection:
/// - Always shows: Capture, Change Model
/// - Shows "Place Object" when no object is selected
/// - Shows "Delete" and scaling slider when an object is selected
class ArControlsOverlay extends StatelessWidget {
  const ArControlsOverlay({
    super.key,
    required this.arService,
    required this.onReset,
    required this.onChangeModel,
    this.isUnsupportedMode = false,
  });

  final ArService arService;
  final VoidCallback onReset;
  final VoidCallback onChangeModel;
  final bool isUnsupportedMode;

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<ArBloc, ArState>(
      builder: (context, state) {
        final isLoading = state is ArLoadingState;

        return ValueListenableBuilder<ARNode?>(
          valueListenable: arService.selectedNodeNotifier,
          builder: (context, selectedNode, child) {
            return ValueListenableBuilder<bool>(
              valueListenable: arService.isPositionConfirmedNotifier,
              builder: (context, isConfirmed, child) {
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // ── Scale & Rotation Sliders (Only if NOT confirmed) ────────────────
                    if (selectedNode != null && !isConfirmed)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Column(
                          children: [
                            // Scale Slider
                            _SliderContainer(
                              iconStart: Icons.zoom_out,
                              iconEnd: Icons.zoom_in,
                              value: selectedNode.scale.x.clamp(0.05, 3.0),
                              min: 0.05,
                              max: 3.0,
                              onChanged: (val) {
                                selectedNode.scale = vm.Vector3(val, val, val);
                              },
                            ),
                            const SizedBox(height: 12),
                            // Rotation Slider
                            _SliderContainer(
                              iconStart: Icons.rotate_left_rounded,
                              iconEnd: Icons.rotate_right_rounded,
                              value: arService.selectedNodeRotation,
                              min: 0.0,
                              max: 360.0,
                              onChanged: (val) {
                                arService.setNodeRotation(val);
                              },
                            ),
                            const SizedBox(height: 16),
                          ],
                        ),
                      ),

                    // ── Main Controls Container ──────────────────────────────
                    Container(
                      margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      padding:
                          const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.65),
                        borderRadius: BorderRadius.circular(24),
                        border:
                            Border.all(color: Colors.white.withValues(alpha: 0.1)),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.3),
                            blurRadius: 24,
                            offset: const Offset(0, 8),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          // ── Context-Aware Button: Confirm / Delete / Place ────────
                          if (!isUnsupportedMode)
                            _ControlButton(
                              icon: selectedNode != null
                                  ? (isConfirmed
                                      ? Icons.delete_outline_rounded
                                      : Icons.check_circle_outline_rounded)
                                  : Icons.info_outline_rounded,
                              label: selectedNode != null
                                  ? (isConfirmed ? 'Delete' : 'Confirm')
                                  : 'Tap to Place',
                              onTap: isLoading
                                  ? null
                                  : selectedNode != null
                                      ? (isConfirmed
                                          ? () => arService.removeSelectedNode()
                                          : () => arService.confirmPosition())
                                      : null,
                              color: selectedNode != null
                                  ? (isConfirmed
                                      ? const Color(0xFFEF4444)
                                      : const Color(0xFF10B981)) // Green for confirm
                                  : Colors.white54,
                              isPrimary: selectedNode != null,
                            ),

                          // ── Change model button ────────────────────────────────────
                          _ControlButton(
                            icon: Icons.swap_horiz_rounded,
                            label: 'Model',
                            onTap: isLoading ? null : onChangeModel,
                            color: Colors.white70,
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }
}

// ── Individual control button ─────────────────────────────────────────────────

class _ControlButton extends StatelessWidget {
  const _ControlButton({
    required this.icon,
    required this.label,
    required this.onTap,
    required this.color,
    this.isPrimary = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final Color color;
  final bool isPrimary;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 200),
        opacity: onTap == null ? 0.35 : 1.0,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: isPrimary ? 52 : 40,
              height: isPrimary ? 52 : 40,
              decoration: BoxDecoration(
                color: isPrimary
                    ? color.withValues(alpha: 0.2)
                    : Colors.white.withValues(alpha: 0.07),
                shape: BoxShape.circle,
                border: Border.all(
                  color: isPrimary ? color : Colors.white24,
                  width: isPrimary ? 2 : 1,
                ),
              ),
              child: Icon(icon, color: color, size: isPrimary ? 28 : 22),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 11,
                fontWeight: isPrimary ? FontWeight.w700 : FontWeight.w500,
                letterSpacing: 0.3,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SliderContainer extends StatefulWidget {
  const _SliderContainer({
    required this.iconStart,
    required this.iconEnd,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  final IconData iconStart;
  final IconData iconEnd;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;

  @override
  State<_SliderContainer> createState() => _SliderContainerState();
}

class _SliderContainerState extends State<_SliderContainer> {
  late double _currentValue;

  @override
  void initState() {
    super.initState();
    _currentValue = widget.value;
  }

  @override
  void didUpdateWidget(_SliderContainer oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Sync if the value changed externally (e.g. model selected changed)
    if (oldWidget.value != widget.value) {
      _currentValue = widget.value;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(widget.iconStart, color: Colors.white70, size: 20),
          Slider(
            value: _currentValue,
            min: widget.min,
            max: widget.max,
            activeColor: const Color(0xFF00E5CC),
            inactiveColor: Colors.white24,
            onChanged: (val) {
              setState(() => _currentValue = val);
              widget.onChanged(val);
            },
          ),
          Icon(widget.iconEnd, color: Colors.white70, size: 20),
        ],
      ),
    );
  }
}
