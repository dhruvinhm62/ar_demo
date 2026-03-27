import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'blocs/ar_bloc/ar_bloc.dart';
import 'screens/home_screen.dart';
import 'services/ar_service.dart';
import 'services/permission_service.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  // Lock to portrait for a consistent AR experience
  SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);

  // Make status bar transparent so the AR view fills the screen edge-to-edge
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
  ));

  runApp(const ArDemoApp());
}

/// Root application widget.
///
/// Provides [ArBloc] (with its injected [ArService] and [PermissionService])
/// at the top of the widget tree so both [HomeScreen] and [ArScreen] can
/// access the same BLoC instance.
class ArDemoApp extends StatelessWidget {
  const ArDemoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider<ArBloc>(
      // Lazily creates the BLoC with its dependencies injected
      create: (_) => ArBloc(
        arService: ArService(),
        permissionService: PermissionService(),
      ),
      child: MaterialApp(
        title: 'AR Demo',
        debugShowCheckedModeBanner: false,
        theme: _buildTheme(),
        home: const HomeScreen(),
      ),
    );
  }

  ThemeData _buildTheme() {
    return ThemeData(
      brightness: Brightness.dark,
      scaffoldBackgroundColor: const Color(0xFF0D1117),
      colorScheme: const ColorScheme.dark(
        primary: Color(0xFF00E5CC),      // Teal accent
        secondary: Color(0xFF00B4D8),
        surface: Color(0xFF1C2128),
        error: Color(0xFFEF4444),
      ),
      fontFamily: 'Roboto',
      textTheme: const TextTheme(
        displayLarge: TextStyle(
            color: Colors.white, fontWeight: FontWeight.w700),
        bodyMedium: TextStyle(color: Colors.white70),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        titleTextStyle: TextStyle(
          color: Colors.white,
          fontSize: 18,
          fontWeight: FontWeight.w600,
        ),
        iconTheme: IconThemeData(color: Colors.white),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: const Color(0xFF1C2128),
        contentTextStyle: const TextStyle(color: Colors.white),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}
