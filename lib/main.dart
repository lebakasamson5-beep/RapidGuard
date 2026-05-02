import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'Auth/auth_page.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize Firebase with proper error handling
  try {
    await Firebase.initializeApp(
      options: const FirebaseOptions(
        apiKey: "AIzaSyAoXZnAyOwgPH_bQffICKOEd9ptz-TOZpY",
        authDomain: "rapidguard-f832a.firebaseapp.com",
        projectId: "rapidguard-f832a",
        storageBucket: "rapidguard-f832a.firebasestorage.app",
        messagingSenderId: "629649437842",
        appId: "1:629649437842:web:e2cbf4c74869825b7d624b",
        measurementId: "G-0WJCSPJCS3",
      ),
    );
    print('✅ Firebase initialized successfully');
  } catch (e) {
    print('❌ Firebase initialization error: $e');
  }

  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'RapidGuard',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.red),
      ),
      home: const AuthPage(),
    );
  }
}