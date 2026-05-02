import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class AdminSetup {
  static Future<void> createAdminAccount() async {
    try {
      // Create admin user
      UserCredential userCredential = await FirebaseAuth.instance
          .createUserWithEmailAndPassword(
        email: 'admin6@gmail.com',
        password: 'admin@6',
      );

      // Save to Firestore with admin role
      await FirebaseFirestore.instance
          .collection('users')
          .doc(userCredential.user!.uid)
          .set({
        'email': 'admin6@gmail.com',
        'role': 'admin',
        'name': 'System Administrator',
        'profileCompleted': true,
        'createdAt': FieldValue.serverTimestamp(),
      });

      print('Admin account created successfully!');
    } catch (e) {
      print('Admin account already exists or error: $e');
    }
  }

  static Future<void> createResponderAccount() async {
    try {
      // Create responder user
      UserCredential userCredential = await FirebaseAuth.instance
          .createUserWithEmailAndPassword(
        email: 'monahengDut2003@outlook.com',
        password: 'users@6',
      );

      // Save to Firestore with responder role
      await FirebaseFirestore.instance
          .collection('users')
          .doc(userCredential.user!.uid)
          .set({
        'email': 'monahengDut2003@outlook.com',
        'role': 'responder',
        'name': 'Emergency Responder',
        'phone': '+27 123 456 789',
        'unit': 'Rapid Response Unit',
        'status': 'available',
        'profileCompleted': true,
        'createdAt': FieldValue.serverTimestamp(),
      });

      print('Responder account created successfully!');
    } catch (e) {
      print('Responder account already exists or error: $e');
    }
  }
}