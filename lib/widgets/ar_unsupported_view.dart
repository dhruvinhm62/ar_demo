import 'package:flutter/material.dart';
import 'package:model_viewer_plus/model_viewer_plus.dart';
import '../models/ar_model.dart';

class ArUnsupportedView extends StatelessWidget {
  final String message;
  final ArModel model;

  const ArUnsupportedView({
    super.key,
    required this.message,
    required this.model,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        color: Color(0xFF0D1117), // Deep dark background
      ),
      child: Stack(
        children: [
          // ── 3D Model Viewer ─────────────────────────────────────────
          Positioned.fill(
            child: ModelViewer(
              key: ValueKey(model.glbUrl),
              src: model.glbUrl, // glbUrl already includes 'assets/' prefix now
              alt: '3D model of ${model.name}',
              ar: false,
              autoRotate: true,
              cameraControls: true,
              disableZoom: false,
              backgroundColor: const Color(0xFF0D1117),
            ),
          ),

          // ── Information Overlay ─────────────────────────────────────
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Unsupported Warning (Subtle)
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.1),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.info_outline_rounded,
                                color: Colors.white70, size: 18),
                            const SizedBox(width: 8),
                            Text(
                              'AR Not Supported',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Viewing in 3D instead. AR requires Google Play Services for AR.',
                          style: TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  // 3D Mode Badge
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    margin: EdgeInsets.only(top: 8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF00E5CC).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: const Color(0xFF00E5CC).withValues(alpha: 0.3),
                      ),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.threed_rotation_rounded,
                            color: Color(0xFF00E5CC), size: 16),
                        SizedBox(width: 8),
                        Text(
                          '3D INTERACTIVE MODE',
                          style: TextStyle(
                            color: Color(0xFF00E5CC),
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
