import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../citizen/citizen_dashboard.dart';
import '../responder/responder_dashboard.dart';
import '../admin/admin_dashboard.dart';

class AuthPage extends StatefulWidget {
  const AuthPage({super.key});

  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  final emailController = TextEditingController();
  final passwordController = TextEditingController();
  final confirmPasswordController = TextEditingController();
  bool isLoading = false;
  bool isLoginMode = true;
  bool isPasswordVisible = false;
  bool isConfirmPasswordVisible = false;
  bool isForgotPasswordMode = false;
  final forgotPasswordEmailController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _checkUserLoggedIn();
  }

  void _checkUserLoggedIn() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      print("User already logged in: ${user.email}");
      await _redirectBasedOnRole(user.uid, user.email!);
    }
  }

  Future<void> _redirectBasedOnRole(String userId, String email) async {
    try {
      print("🔍 Checking role for user ID: $userId");

      final DocumentSnapshot userDoc = await FirebaseFirestore.instance
          .collection('users')
          .doc(userId)
          .get();

      if (userDoc.exists) {
        final data = userDoc.data() as Map<String, dynamic>;
        String role = data['role'] ?? data['Role'] ?? 'citizen';
        role = role.toString().toLowerCase();

        print("✅ User role found: $role");

        if (!mounted) return;

        if (role == 'admin') {
          Navigator.pushReplacement(context, MaterialPageRoute(builder: (context) => const AdminDashboard()));
        } else if (role == 'responder') {
          Navigator.pushReplacement(context, MaterialPageRoute(builder: (context) => const ResponderDashboard()));
        } else {
          Navigator.pushReplacement(context, MaterialPageRoute(builder: (context) => const CitizenDashboard()));
        }
      } else {
        print("⚠️ No user document found for ID: $userId");

        String role = 'citizen';
        if (email == 'admin6@gmail.com') {
          role = 'admin';
        } else if (email == 'monahengdut2003@outlook.com') {
          role = 'responder';
        }

        // IMPORTANT: Set profileCompleted to false for new users
        await FirebaseFirestore.instance.collection('users').doc(userId).set({
          'email': email,
          'role': role,
          'profileCompleted': false,  // Add this line
          'createdAt': FieldValue.serverTimestamp(),
        });
        print("✅ Created user document with role: $role, profileCompleted: false");

        if (!mounted) return;

        if (role == 'admin') {
          Navigator.pushReplacement(context, MaterialPageRoute(builder: (context) => const AdminDashboard()));
        } else if (role == 'responder') {
          Navigator.pushReplacement(context, MaterialPageRoute(builder: (context) => const ResponderDashboard()));
        } else {
          Navigator.pushReplacement(context, MaterialPageRoute(builder: (context) => const CitizenDashboard()));
        }
      }
    } catch (e) {
      print("❌ Error in _redirectBasedOnRole: $e");
      if (mounted) {
        Navigator.pushReplacement(context, MaterialPageRoute(builder: (context) => const CitizenDashboard()));
      }
    }
  }

  Future<void> login() async {
    if (emailController.text.trim().isEmpty) {
      _showError("Please enter your email");
      return;
    }
    if (passwordController.text.trim().isEmpty) {
      _showError("Please enter your password");
      return;
    }

    setState(() {
      isLoading = true;
    });

    try {
      final email = emailController.text.trim().toLowerCase();
      final password = passwordController.text.trim();

      print("🔐 Attempting login with: $email");

      UserCredential userCredential = await FirebaseAuth.instance
          .signInWithEmailAndPassword(email: email, password: password);

      print("✅ Login successful: ${userCredential.user?.email}");
      print("🆔 User UID: ${userCredential.user?.uid}");

      if (!mounted) return;

      _showSuccess("✅ Login successful!");
      await _redirectBasedOnRole(userCredential.user!.uid, email);

    } on FirebaseAuthException catch (e) {
      print("❌ FirebaseAuthException: ${e.code}");
      _showError(_getAuthErrorMessage(e.code));
    } catch (e) {
      print("❌ General error: $e");
      _showError("An unexpected error occurred. Please try again.");
    } finally {
      if (mounted) setState(() => isLoading = false);
    }
  }

  Future<void> register() async {
    if (emailController.text.trim().isEmpty) {
      _showError("Please enter your email");
      return;
    }
    if (passwordController.text.trim().isEmpty) {
      _showError("Please enter your password");
      return;
    }
    if (passwordController.text.trim() != confirmPasswordController.text.trim()) {
      _showError("Passwords do not match");
      return;
    }
    if (passwordController.text.trim().length < 6) {
      _showError("Password must be at least 6 characters");
      return;
    }

    setState(() => isLoading = true);

    try {
      final email = emailController.text.trim().toLowerCase();
      final password = passwordController.text.trim();

      print("📝 Creating account for: $email");

      UserCredential userCredential = await FirebaseAuth.instance
          .createUserWithEmailAndPassword(email: email, password: password);

      print("✅ Account created: ${userCredential.user?.uid}");

      await FirebaseFirestore.instance
          .collection('users')
          .doc(userCredential.user!.uid)
          .set({
        'email': email,
        'role': 'citizen',
        'profileCompleted': false,  // Important: new users need to complete profile
        'createdAt': FieldValue.serverTimestamp(),
      });

      print("✅ User data saved to Firestore");

      if (!mounted) return;

      _showSuccess("✅ Registration successful! Please login.");

      await FirebaseAuth.instance.signOut();

      emailController.clear();
      passwordController.clear();
      confirmPasswordController.clear();

      setState(() {
        isLoginMode = true;
        isLoading = false;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Please login with your new account"), backgroundColor: Colors.orange, duration: Duration(seconds: 3)),
      );

    } on FirebaseAuthException catch (e) {
      print("❌ FirebaseAuthException: ${e.code}");
      _showError(_getAuthErrorMessage(e.code));
      setState(() => isLoading = false);
    } catch (e) {
      print("❌ General error: $e");
      _showError("An unexpected error occurred. Please try again.");
      setState(() => isLoading = false);
    }
  }

  Future<void> resetPassword() async {
    if (forgotPasswordEmailController.text.trim().isEmpty) {
      _showError("Please enter your email address");
      return;
    }

    setState(() => isLoading = true);

    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(
        email: forgotPasswordEmailController.text.trim().toLowerCase(),
      );

      if (mounted) {
        _showSuccess("✅ Password reset email sent! Check your inbox.");
        setState(() {
          isForgotPasswordMode = false;
          forgotPasswordEmailController.clear();
          isLoading = false;
        });
      }
    } on FirebaseAuthException catch (e) {
      _showError(_getAuthErrorMessage(e.code));
      setState(() => isLoading = false);
    } catch (e) {
      _showError("Failed to send reset email. Please try again.");
      setState(() => isLoading = false);
    }
  }

  String _getAuthErrorMessage(String code) {
    switch (code) {
      case 'user-not-found': return "No user found with this email. Please register first.";
      case 'wrong-password': return "Incorrect password. Please try again.";
      case 'invalid-email': return "Invalid email format. Please enter a valid email.";
      case 'email-already-in-use': return "An account already exists with this email. Please login.";
      case 'weak-password': return "Password is too weak. Use at least 6 characters.";
      case 'network-request-failed': return "Network error. Please check your internet connection.";
      case 'too-many-requests': return "Too many failed attempts. Please try again later.";
      default: return "Authentication failed. Please check your credentials.";
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message), backgroundColor: Colors.red, duration: const Duration(seconds: 3)));
  }

  void _showSuccess(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message), backgroundColor: Colors.green, duration: const Duration(seconds: 2)));
  }

  @override
  void dispose() {
    emailController.dispose();
    passwordController.dispose();
    confirmPasswordController.dispose();
    forgotPasswordEmailController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (isForgotPasswordMode) return _buildForgotPasswordScreen();

    return Scaffold(
      backgroundColor: Colors.deepPurple.shade50,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24.0),
            child: Container(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(padding: const EdgeInsets.all(16), decoration: BoxDecoration(color: Colors.deepPurple.shade100, shape: BoxShape.circle), child: Icon(Icons.shield_outlined, size: 60, color: Colors.deepPurple.shade700)),
                  const SizedBox(height: 16),
                  Text('RapidGuard', style: TextStyle(fontSize: 32, fontWeight: FontWeight.bold, color: Colors.deepPurple.shade800)),
                  const SizedBox(height: 8),
                  Text(isLoginMode ? 'Welcome Back!' : 'Create Account', style: TextStyle(fontSize: 18, color: Colors.grey.shade600)),
                  const SizedBox(height: 32),
                  Card(elevation: 8, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)), child: Padding(padding: const EdgeInsets.all(24.0), child: Column(children: [
                    TextField(controller: emailController, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Email', prefixIcon: Icon(Icons.email), border: OutlineInputBorder())),
                    const SizedBox(height: 16),
                    TextField(controller: passwordController, obscureText: !isPasswordVisible, decoration: InputDecoration(labelText: 'Password', prefixIcon: const Icon(Icons.lock), suffixIcon: IconButton(icon: Icon(isPasswordVisible ? Icons.visibility : Icons.visibility_off), onPressed: () => setState(() => isPasswordVisible = !isPasswordVisible)), border: const OutlineInputBorder())),
                    if (!isLoginMode) ...[
                      const SizedBox(height: 16),
                      TextField(controller: confirmPasswordController, obscureText: !isConfirmPasswordVisible, decoration: InputDecoration(labelText: 'Confirm Password', prefixIcon: const Icon(Icons.lock_outline), suffixIcon: IconButton(icon: Icon(isConfirmPasswordVisible ? Icons.visibility : Icons.visibility_off), onPressed: () => setState(() => isConfirmPasswordVisible = !isConfirmPasswordVisible)), border: const OutlineInputBorder())),
                    ],
                    if (isLoginMode) ...[const SizedBox(height: 8), Align(alignment: Alignment.centerRight, child: TextButton(onPressed: () => setState(() => isForgotPasswordMode = true), child: const Text('Forgot Password?', style: TextStyle(color: Colors.deepPurple))))],
                    const SizedBox(height: 24),
                    SizedBox(width: double.infinity, height: 50, child: ElevatedButton(onPressed: isLoading ? null : (isLoginMode ? login : register), style: ElevatedButton.styleFrom(backgroundColor: Colors.deepPurple, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))), child: isLoading ? const CircularProgressIndicator(color: Colors.white) : Text(isLoginMode ? 'Login' : 'Register', style: const TextStyle(fontSize: 16)))),
                  ]))),
                  const SizedBox(height: 16),
                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Text(isLoginMode ? "Don't have an account? " : "Already have an account? "),
                    TextButton(onPressed: () => setState(() { isLoginMode = !isLoginMode; emailController.clear(); passwordController.clear(); confirmPasswordController.clear(); }), child: Text(isLoginMode ? 'Register' : 'Login', style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.deepPurple))),
                  ]),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildForgotPasswordScreen() {
    return Scaffold(
      backgroundColor: Colors.deepPurple.shade50,
      appBar: AppBar(backgroundColor: Colors.deepPurple, foregroundColor: Colors.white, title: const Text('Reset Password'), leading: IconButton(icon: const Icon(Icons.arrow_back), onPressed: () { setState(() { isForgotPasswordMode = false; forgotPasswordEmailController.clear(); }); })),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24.0),
          child: Container(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(Icons.lock_reset, size: 80, color: Colors.deepPurple.shade700),
              const SizedBox(height: 16),
              Text('Forgot Password?', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: Colors.deepPurple.shade800)),
              const SizedBox(height: 8),
              Text('Enter your email address and we\'ll send you a link to reset your password.', textAlign: TextAlign.center, style: TextStyle(color: Colors.grey.shade600)),
              const SizedBox(height: 32),
              Card(elevation: 8, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)), child: Padding(padding: const EdgeInsets.all(24.0), child: Column(children: [
                TextField(controller: forgotPasswordEmailController, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Email', prefixIcon: Icon(Icons.email), border: OutlineInputBorder())),
                const SizedBox(height: 24),
                SizedBox(width: double.infinity, height: 50, child: ElevatedButton(onPressed: isLoading ? null : resetPassword, style: ElevatedButton.styleFrom(backgroundColor: Colors.deepPurple, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))), child: isLoading ? const CircularProgressIndicator(color: Colors.white) : const Text('Send Reset Email'))),
              ]))),
            ]),
          ),
        ),
      ),
    );
  }
}