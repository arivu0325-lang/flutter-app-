// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'screens/booth_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const FacePrintBoothApp());
}

/// Cross-platform photo booth app supporting Android, iOS/iPadOS, macOS, and Windows.
class FacePrintBoothApp extends StatelessWidget {
  const FacePrintBoothApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Face Print Booth',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.teal,
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: const BoothScreen(),
    );
  }
}
