import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../blocs/ar_bloc/ar_bloc.dart';
import '../blocs/ar_bloc/ar_event.dart';
import '../blocs/ar_bloc/ar_state.dart';
import '../models/ar_model.dart';
import 'ar_screen.dart';

/// HomeScreen – landing page.
///
/// Shows the available 3D model catalogue in a horizontal scroll list.
/// Tapping a card selects the model; tapping "Launch AR" navigates to [ArScreen].
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0D1117),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── Header ─────────────────────────────────────────────────────
            _buildHeader(),
            const SizedBox(height: 32),

            // ── Subtitle ───────────────────────────────────────────────────
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Text(
                'Choose a 3D model to place in your world',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.55),
                  fontSize: 14,
                  letterSpacing: 0.3,
                ),
              ),
            ),
            const SizedBox(height: 20),

            // ── Model Catalogue ────────────────────────────────────────────
            _buildModelList(context),

          ],
        ),
      ),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
        // ── Launch Button ──────────────────────────────────────────────
        Padding(
          padding: EdgeInsets.only(top: 16,bottom: 32),
          child: _buildLaunchButton(context),
        ),
      ],),
    );
  }

  // ── Private builders ────────────────────────────────────────────────────────

  Widget _buildHeader() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(24, 40, 24, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Glowing teal icon
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: const Color(0xFF00E5CC).withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: const Color(0xFF00E5CC).withValues(alpha: 0.3),
              ),
            ),
            child: const Icon(
              Icons.view_in_ar_rounded,
              color: Color(0xFF00E5CC),
              size: 28,
            ),
          ),
          const SizedBox(height: 20),
          const Text(
            'AR Demo',
            style: TextStyle(
              color: Colors.white,
              fontSize: 34,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.5,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Place 3D objects in the real world',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.45),
              fontSize: 15,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildModelList(BuildContext context) {
    return BlocBuilder<ArBloc, ArState>(
      builder: (context, state) {
        // Determine which model is currently selected
        ArModel selected = ArModelCatalogue.defaultModel;
        if (state is ArPermissionGrantedState) selected = state.selectedModel;
        if (state is ArLoadingState) selected = state.selectedModel;
        if (state is ArObjectPlacedState) selected = state.placedModel;
        if (state is ArResetState) selected = state.selectedModel;
        if (state is ArUnsupportedState) selected = state.selectedModel;

        return Expanded(
          child: GridView.builder(
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(horizontal: 24),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 16,
              crossAxisSpacing: 16,
              childAspectRatio: 1,
            ),
            itemCount: ArModelCatalogue.models.length,
            itemBuilder: (ctx, i) {
              final model = ArModelCatalogue.models[i];
              final isSelected = model == selected;
              return _ModelCard(
                model: model,
                isSelected: isSelected,
                onTap: () {
                  context.read<ArBloc>().add(ArSelectModelEvent(model));
                },
              );
            },
          ),
        );
      },
    );
  }

  Widget _buildLaunchButton(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: SizedBox(
        width: double.infinity,
        height: 56,
        child: ElevatedButton(
          onPressed: () => _launchAR(context),
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF00E5CC),
            foregroundColor: const Color(0xFF0D1117),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            elevation: 0,
          ),
          child: const Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.view_in_ar_rounded, size: 20),
              SizedBox(width: 10),
              Text(
                'Launch AR',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.3,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _launchAR(BuildContext context) async {
    // Request camera permission then navigate to AR screen
    context.read<ArBloc>().add(const ArCheckPermissionEvent());

    // Wait for state update and navigate
    if (context.mounted) {
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => BlocProvider.value(
          value: context.read<ArBloc>(),
          child: const ArScreen(),
        )),
      );
    }
  }
}

// ── Model Selection Card ───────────────────────────────────────────────────────

class _ModelCard extends StatelessWidget {
  const _ModelCard({
    required this.model,
    required this.isSelected,
    required this.onTap,
  });

  final ArModel model;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
        width: 130,
        decoration: BoxDecoration(
          color: isSelected
              ? const Color(0xFF00E5CC).withValues(alpha: 0.12)
              : const Color(0xFF1C2128),
          borderRadius: BorderRadius.circular(20),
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
            Text(model.icon, style: const TextStyle(fontSize: 44)),
            const SizedBox(height: 12),
            Text(
              model.name,
              style: TextStyle(
                color: isSelected ? const Color(0xFF00E5CC) : Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
