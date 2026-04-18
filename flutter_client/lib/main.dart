import 'package:flutter/material.dart';
import 'src/theme/app_theme.dart';
import 'src/onboarding_screen.dart';

void main() {
  print('[DEBUG] APP: YohPal App starting up...');
  runApp(const YohPalApp());
}

class YohPalApp extends StatelessWidget {
  const YohPalApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'YohPal Premium SFU',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkTheme,
      home: const OnboardingScreen(),
    );
  }
}
