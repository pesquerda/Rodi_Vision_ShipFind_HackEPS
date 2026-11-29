import 'package:flutter/material.dart';
import 'screens/home_screen.dart';

void main() {
  runApp(const RodiVisionApp());
}

class RodiVisionApp extends StatefulWidget {
  const RodiVisionApp({super.key});

  @override
  State<RodiVisionApp> createState() => _RodiVisionAppState();
}

class _RodiVisionAppState extends State<RodiVisionApp> {
  ThemeMode _themeMode = ThemeMode.dark;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Rodi Vision',
      debugShowCheckedModeBanner: false,
      themeMode: _themeMode,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFFFB800), // Amarillo corporativo Rodi
          primary: const Color(0xFF0F172A), // Azul oscuro profesional
          secondary: const Color(0xFFFFB800),
        ),
        scaffoldBackgroundColor: const Color(0xFFF8FAFC),
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFFFB800),
          brightness: Brightness.dark,
          primary: const Color(0xFFFFB800),
          secondary: const Color(0xFFFFB800),
          surface: const Color(0xFF111827),
        ),
        scaffoldBackgroundColor: const Color(0xFF0B1120),
        cardColor: const Color(0xFF172033),
        dividerColor: const Color(0xFF334155),
      ),
      home: HomeScreen(
        onThemeModeChanged: (themeMode) {
          setState(() => _themeMode = themeMode);
        },
      ),
    );
  }
}
