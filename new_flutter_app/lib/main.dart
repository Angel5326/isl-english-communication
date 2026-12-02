import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'providers/theme_provider.dart';
import 'screens/splash_screen.dart';

void main() => runApp(
      ChangeNotifierProvider(
        create: (_) => ThemeProvider(),
        child: const MyApp(),
      ),
    );

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<ThemeProvider>(
      builder: (context, themeProvider, _) => MaterialApp(
        title: 'Handy Talk',
        debugShowCheckedModeBanner: false,
        themeMode: themeProvider.isDarkMode ? ThemeMode.dark : ThemeMode.light,
        theme: ThemeData.light().copyWith(
          scaffoldBackgroundColor: const Color(0xFFF5F7FB),
          colorScheme: const ColorScheme.light().copyWith(
            primary: const Color(0xFF6366F1),
            secondary: const Color(0xFF06B6D4),
          ),
        ),
        darkTheme: ThemeData.dark().copyWith(
          scaffoldBackgroundColor: const Color(0xFF0B0F19),
          colorScheme: const ColorScheme.dark().copyWith(
            primary: const Color(0xFF6366F1),
            secondary: const Color(0xFF06B6D4),
          ),
        ),
        home: const SplashScreen(),
      ),
    );
  }
}