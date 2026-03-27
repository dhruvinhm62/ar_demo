import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../blocs/ar_bloc/ar_bloc.dart';
import '../blocs/ar_bloc/ar_event.dart';
import '../blocs/ar_bloc/ar_state.dart';
import '../models/ar_model.dart';

/// Bottom sheet that allows the user to switch the active 3D model
/// while the AR session is running.
class ModelSelectorSheet extends StatelessWidget {
  const ModelSelectorSheet({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFF161B22),
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // ── Drag handle ──────────────────────────────────────────────
          Container(
            width: 40,
            height: 4,
            margin: const EdgeInsets.only(top: 14, bottom: 20),
            decoration: BoxDecoration(
              color: Colors.white24,
              borderRadius: BorderRadius.circular(2),
            ),
          ),

          const Text(
            'Select 3D Model',
            style: TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 16),

          // ── Model grid ───────────────────────────────────────────────
          BlocBuilder<ArBloc, ArState>(
            builder: (context, state) {
              ArModel selected = ArModelCatalogue.defaultModel;
              if (state is ArPermissionGrantedState) selected = state.selectedModel;
              if (state is ArObjectPlacedState) selected = state.placedModel;
              if (state is ArResetState) selected = state.selectedModel;
              if (state is ArUnsupportedState) selected = state.selectedModel;

              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                    childAspectRatio: 0.9,
                  ),
                  itemCount: ArModelCatalogue.models.length,
                  itemBuilder: (ctx, i) {
                    final model = ArModelCatalogue.models[i];
                    final isSelected = model == selected;
                    return GestureDetector(
                      onTap: () {
                        context.read<ArBloc>().add(ArSelectModelEvent(model));
                        Navigator.pop(context);
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? const Color(0xFF00E5CC).withValues(alpha: 0.12)
                              : const Color(0xFF1C2128),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: isSelected
                                ? const Color(0xFF00E5CC)
                                : Colors.white.withValues(alpha: 0.08),
                            width: 1.5,
                          ),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(model.icon,
                                style: const TextStyle(fontSize: 36)),
                            const SizedBox(height: 8),
                            Text(
                              model.name,
                              style: TextStyle(
                                color: isSelected
                                    ? const Color(0xFF00E5CC)
                                    : Colors.white70,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              );
            },
          ),
          const SizedBox(height: 32),
        ],
      ),
    );
  }
}
