import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(
    options: const FirebaseOptions(
      apiKey: "AIzaSyAoXZnAyOwgPH_bQffICKOEd9ptz-TOZpY",
      authDomain: "rapidguard-f832a.firebaseapp.com",
      projectId: "rapidguard-f832a",
      storageBucket: "rapidguard-f832a.firebasestorage.app",
      messagingSenderId: "629649437842",
      appId: "1:629649437842:web:e2cbf4c74869825b7d624b",
    ),
  );

  await setupAccounts();
}

Future<void> setupAccounts() async {
  print('Setting up admin and responder accounts...');

  // Admin account
  try {
    UserCredential adminCredential = await FirebaseAuth.instance
        .createUserWithEmailAndPassword(
      email: 'admin6@gmail.com',
      password: 'admin@6',
    );

    await FirebaseFirestore.instance
        .collection('users')
        .doc(adminCredential.user!.uid)
        .set({
      'email': 'admin6@gmail.com',
      'role': 'admin',
      'name': 'System Administrator',
      'profileCompleted': true,
      'createdAt': FieldValue.serverTimestamp(),
    });
    print('✅ Admin account created successfully');
  } catch (e) {
    if (e.toString().contains('email-already-in-use')) {
      // Update existing admin account
      final users = await FirebaseFirestore.instance
          .collection('users')
          .where('email', isEqualTo: 'admin6@gmail.com')
          .get();

      if (users.docs.isNotEmpty) {
        await users.docs.first.reference.update({
          'role': 'admin',
          'name': 'System Administrator',
        });
        print('✅ Admin account updated successfully');
      }
    } else {
      print('⚠️ Admin account error: $e');
    }
  }

  // Responder account
  try {
    UserCredential responderCredential = await FirebaseAuth.instance
        .createUserWithEmailAndPassword(
      email: 'monahengDut2003@outlook.com',
      password: 'users@6',
    );

    await FirebaseFirestore.instance
        .collection('users')
        .doc(responderCredential.user!.uid)
        .set({
      'email': 'monahengDut2003@outlook.com',
      'role': 'responder',
      'name': 'Emergency Responder',
      'phone': '+27 123 456 789',
      'status': 'available',
      'profileCompleted': true,
      'createdAt': FieldValue.serverTimestamp(),
    });
    print('✅ Responder account created successfully');
  } catch (e) {
    if (e.toString().contains('email-already-in-use')) {
      // Update existing responder account
      final users = await FirebaseFirestore.instance
          .collection('users')
          .where('email', isEqualTo: 'monahengDut2003@outlook.com')
          .get();

      if (users.docs.isNotEmpty) {
        await users.docs.first.reference.update({
          'role': 'responder',
          'name': 'Emergency Responder',
          'status': 'available',
        });
        print('✅ Responder account updated successfully');
      }
    } else {
      print('⚠️ Responder account error: $e');
    }
  }

  print('Setup complete! You can now close this app and run the main app.');
}