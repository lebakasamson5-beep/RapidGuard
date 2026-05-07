import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:google_fonts/google_fonts.dart';
import '../citizen/citizen_dashboard.dart';
import '../responder/responder_dashboard.dart';
import '../admin/admin_dashboard.dart';

// ── RapidGuard Theme Colors ────────────────────────────────────────────────
class RapidGuardColors {
  static const backgroundDark   = Color(0xFF060E20);
  static const backgroundMid    = Color(0xFF0D1B3D);
  static const shieldDark       = Color(0xFF0A1628);
  static const shieldMid        = Color(0xFF112244);
  static const shieldRim        = Color(0xFF1A3A6E);
  static const navyLight        = Color(0xFF1A3464);
  static const outerEdge        = Color(0xFF03070F);

  static const red              = Color(0xFFE63946);
  static const redHot           = Color(0xFFFF4D5A);
  static const redLight         = Color(0xFFFF6B6B);
  static const redDark          = Color(0xFFB02730);

  static const white            = Color(0xFFFFFFFF);
  static const white70          = Color(0xB3FFFFFF);
  static const textGrey         = Color(0xFF8A9BBF);
  static const textGreyLight    = Color(0xFFC5CFE8);
  static const textMuted        = Color(0x66FFFFFF);

  static const success          = Color(0xFF2ECC71);
  static const warning          = Color(0xFFF39C12);
  static const ringColor        = Color(0xFF1A4080);
}

// ── Gradients ──────────────────────────────────────────────────────────────
class RapidGuardGradients {
  static const background = RadialGradient(
    center: Alignment.center,
    radius: 1.0,
    colors: [Color(0xFF0D1B3D), Color(0xFF060E20)],
    stops: [0.0, 0.70],
  );

  static const shield = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF1A3464), Color(0xFF0A1628), Color(0xFF060E1A)],
    stops: [0.0, 0.60, 1.0],
  );

  static const sosButton = RadialGradient(
    center: Alignment(-0.24, -0.36),
    radius: 0.85,
    colors: [Color(0xFFFF6B6B), Color(0xFFE63946), Color(0xFFB02730)],
    stops: [0.0, 0.50, 1.0],
  );
}

// ─── Box shadows / glows ──────────────────────────────────────────────────
class RapidGuardShadows {
  static List<BoxShadow> sosGlow = [
    BoxShadow(color: RapidGuardColors.red.withOpacity(0.5), blurRadius: 28, spreadRadius: 8),
    BoxShadow(color: RapidGuardColors.red.withOpacity(0.3), blurRadius: 60, spreadRadius: 20),
    BoxShadow(color: RapidGuardColors.red.withOpacity(0.15), blurRadius: 90, spreadRadius: 40),
  ];

  static List<BoxShadow> shieldGlow = [
    BoxShadow(color: RapidGuardColors.shieldRim.withOpacity(0.3), blurRadius: 20, spreadRadius: 4),
  ];
}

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

        await FirebaseFirestore.instance.collection('users').doc(userId).set({
          'email': email,
          'role': role,
          'profileCompleted': false,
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
        'profileCompleted': false,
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
        const SnackBar(content: Text("Please login with your new account"), backgroundColor: RapidGuardColors.warning, duration: Duration(seconds: 3)),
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
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: RapidGuardColors.red, duration: const Duration(seconds: 3)),
    );
  }

  void _showSuccess(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: RapidGuardColors.success, duration: const Duration(seconds: 2)),
    );
  }

  @override
  void dispose() {
    emailController.dispose();
    passwordController.dispose();
    confirmPasswordController.dispose();
    forgotPasswordEmailController.dispose();
    super.dispose();
  }

  // Shield Widget for Logo
  Widget _buildShieldLogo() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: RapidGuardGradients.shield,
        shape: BoxShape.circle,
        border: Border.all(color: RapidGuardColors.shieldRim.withOpacity(0.3), width: 1),
        boxShadow: RapidGuardShadows.shieldGlow,
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Inner glow
          Container(
            width: 50,
            height: 50,
            decoration: BoxDecoration(
              color: RapidGuardColors.shieldMid.withOpacity(0.3),
              shape: BoxShape.circle,
            ),
          ),
          // Shield icon
          Icon(
            Icons.shield_outlined,
            size: 48,
            color: RapidGuardColors.red,
          ),
          // Top-left highlight
          Positioned(
            top: 2,
            left: 2,
            child: Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: RapidGuardColors.white.withOpacity(0.1),
                shape: BoxShape.circle,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (isForgotPasswordMode) return _buildForgotPasswordScreen();

    return Scaffold(
      backgroundColor: RapidGuardColors.backgroundDark,
      body: Container(
        decoration: BoxDecoration(
          gradient: RapidGuardGradients.background,
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24.0),
              child: Container(
                constraints: const BoxConstraints(maxWidth: 400),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    // Animated Shield Logo
                    TweenAnimationBuilder(
                      tween: Tween<double>(begin: 0.8, end: 1.0),
                      duration: const Duration(milliseconds: 800),
                      curve: Curves.easeOutBack,
                      builder: (context, value, child) {
                        return Transform.scale(
                          scale: value,
                          child: _buildShieldLogo(),
                        );
                      },
                    ),
                    const SizedBox(height: 16),
                    // RapidGuard Text
                    RichText(
                      text: TextSpan(
                        children: [
                          TextSpan(
                            text: 'Rapid',
                            style: GoogleFonts.poppins(
                              fontSize: 32,
                              fontWeight: FontWeight.w800,
                              color: RapidGuardColors.white,
                            ),
                          ),
                          TextSpan(
                            text: 'Guard',
                            style: GoogleFonts.poppins(
                              fontSize: 32,
                              fontWeight: FontWeight.w800,
                              color: RapidGuardColors.red,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    // Subtitle
                    Text(
                      isLoginMode ? 'Welcome Back!' : 'Create Account',
                      style: GoogleFonts.poppins(
                        fontSize: 16,
                        color: RapidGuardColors.textMuted,
                      ),
                    ),
                    const SizedBox(height: 32),

                    // Form Card
                    Container(
                      decoration: BoxDecoration(
                        gradient: RapidGuardGradients.shield,
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: RapidGuardColors.shieldRim.withOpacity(0.3), width: 1),
                        boxShadow: RapidGuardShadows.shieldGlow,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(24.0),
                        child: Column(
                          children: [
                            // Email Field
                            TextField(
                              controller: emailController,
                              keyboardType: TextInputType.emailAddress,
                              style: GoogleFonts.poppins(color: RapidGuardColors.white),
                              decoration: InputDecoration(
                                labelText: 'Email',
                                labelStyle: GoogleFonts.poppins(color: RapidGuardColors.textGrey),
                                prefixIcon: Icon(Icons.email, color: RapidGuardColors.textGrey),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: BorderSide(color: RapidGuardColors.shieldRim),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: BorderSide(color: RapidGuardColors.shieldRim),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: BorderSide(color: RapidGuardColors.red, width: 2),
                                ),
                                filled: true,
                                fillColor: RapidGuardColors.backgroundDark.withOpacity(0.5),
                              ),
                            ),
                            const SizedBox(height: 16),

                            // Password Field
                            TextField(
                              controller: passwordController,
                              obscureText: !isPasswordVisible,
                              style: GoogleFonts.poppins(color: RapidGuardColors.white),
                              decoration: InputDecoration(
                                labelText: 'Password',
                                labelStyle: GoogleFonts.poppins(color: RapidGuardColors.textGrey),
                                prefixIcon: Icon(Icons.lock, color: RapidGuardColors.textGrey),
                                suffixIcon: IconButton(
                                  icon: Icon(
                                    isPasswordVisible ? Icons.visibility : Icons.visibility_off,
                                    color: RapidGuardColors.textGrey,
                                  ),
                                  onPressed: () => setState(() => isPasswordVisible = !isPasswordVisible),
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: BorderSide(color: RapidGuardColors.shieldRim),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: BorderSide(color: RapidGuardColors.shieldRim),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: BorderSide(color: RapidGuardColors.red, width: 2),
                                ),
                                filled: true,
                                fillColor: RapidGuardColors.backgroundDark.withOpacity(0.5),
                              ),
                            ),

                            // Confirm Password Field (Register Mode)
                            if (!isLoginMode) ...[
                              const SizedBox(height: 16),
                              TextField(
                                controller: confirmPasswordController,
                                obscureText: !isConfirmPasswordVisible,
                                style: GoogleFonts.poppins(color: RapidGuardColors.white),
                                decoration: InputDecoration(
                                  labelText: 'Confirm Password',
                                  labelStyle: GoogleFonts.poppins(color: RapidGuardColors.textGrey),
                                  prefixIcon: Icon(Icons.lock_outline, color: RapidGuardColors.textGrey),
                                  suffixIcon: IconButton(
                                    icon: Icon(
                                      isConfirmPasswordVisible ? Icons.visibility : Icons.visibility_off,
                                      color: RapidGuardColors.textGrey,
                                    ),
                                    onPressed: () => setState(() => isConfirmPasswordVisible = !isConfirmPasswordVisible),
                                  ),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    borderSide: BorderSide(color: RapidGuardColors.shieldRim),
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    borderSide: BorderSide(color: RapidGuardColors.shieldRim),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    borderSide: BorderSide(color: RapidGuardColors.red, width: 2),
                                  ),
                                  filled: true,
                                  fillColor: RapidGuardColors.backgroundDark.withOpacity(0.5),
                                ),
                              ),
                            ],

                            // Forgot Password (Login Mode)
                            if (isLoginMode) ...[
                              const SizedBox(height: 8),
                              Align(
                                alignment: Alignment.centerRight,
                                child: TextButton(
                                  onPressed: () => setState(() => isForgotPasswordMode = true),
                                  child: Text(
                                    'Forgot Password?',
                                    style: GoogleFonts.poppins(
                                      color: RapidGuardColors.textGrey,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                              ),
                            ],

                            const SizedBox(height: 24),

                            // Submit Button
                            SizedBox(
                              width: double.infinity,
                              height: 50,
                              child: ElevatedButton(
                                onPressed: isLoading ? null : (isLoginMode ? login : register),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: RapidGuardColors.red,
                                  foregroundColor: RapidGuardColors.white,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  elevation: 0,
                                ),
                                child: isLoading
                                    ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: RapidGuardColors.white,
                                  ),
                                )
                                    : Text(
                                  isLoginMode ? 'Login' : 'Register',
                                  style: GoogleFonts.poppins(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    const SizedBox(height: 16),

                    // Toggle between Login and Register
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          isLoginMode ? "Don't have an account? " : "Already have an account? ",
                          style: GoogleFonts.poppins(color: RapidGuardColors.textGrey),
                        ),
                        TextButton(
                          onPressed: () {
                            setState(() {
                              isLoginMode = !isLoginMode;
                              emailController.clear();
                              passwordController.clear();
                              confirmPasswordController.clear();
                            });
                          },
                          child: Text(
                            isLoginMode ? 'Register' : 'Login',
                            style: GoogleFonts.poppins(
                              fontWeight: FontWeight.w600,
                              color: RapidGuardColors.red,
                            ),
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 8),

                    // Radar / Tech Ring Decoration
                    Container(
                      height: 1,
                      margin: const EdgeInsets.symmetric(horizontal: 40),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            Colors.transparent,
                            RapidGuardColors.ringColor.withOpacity(0.3),
                            Colors.transparent,
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildForgotPasswordScreen() {
    return Scaffold(
      backgroundColor: RapidGuardColors.backgroundDark,
      body: Container(
        decoration: BoxDecoration(
          gradient: RapidGuardGradients.background,
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24.0),
              child: Container(
                constraints: const BoxConstraints(maxWidth: 400),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    // Lock Icon
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        gradient: RapidGuardGradients.shield,
                        shape: BoxShape.circle,
                        border: Border.all(color: RapidGuardColors.shieldRim.withOpacity(0.3), width: 1),
                      ),
                      child: Icon(
                        Icons.lock_reset,
                        size: 60,
                        color: RapidGuardColors.red,
                      ),
                    ),
                    const SizedBox(height: 24),
                    Text(
                      'Forgot Password?',
                      style: GoogleFonts.poppins(
                        fontSize: 28,
                        fontWeight: FontWeight.bold,
                        color: RapidGuardColors.white,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Enter your email address and we\'ll send you a link to reset your password.',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.poppins(
                        fontSize: 14,
                        color: RapidGuardColors.textGrey,
                      ),
                    ),
                    const SizedBox(height: 32),

                    // Form Card
                    Container(
                      decoration: BoxDecoration(
                        gradient: RapidGuardGradients.shield,
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: RapidGuardColors.shieldRim.withOpacity(0.3), width: 1),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(24.0),
                        child: Column(
                          children: [
                            TextField(
                              controller: forgotPasswordEmailController,
                              keyboardType: TextInputType.emailAddress,
                              style: GoogleFonts.poppins(color: RapidGuardColors.white),
                              decoration: InputDecoration(
                                labelText: 'Email Address',
                                labelStyle: GoogleFonts.poppins(color: RapidGuardColors.textGrey),
                                prefixIcon: Icon(Icons.email, color: RapidGuardColors.textGrey),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: BorderSide(color: RapidGuardColors.shieldRim),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: BorderSide(color: RapidGuardColors.shieldRim),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: BorderSide(color: RapidGuardColors.red, width: 2),
                                ),
                                filled: true,
                                fillColor: RapidGuardColors.backgroundDark.withOpacity(0.5),
                              ),
                            ),
                            const SizedBox(height: 24),
                            SizedBox(
                              width: double.infinity,
                              height: 50,
                              child: ElevatedButton(
                                onPressed: isLoading ? null : resetPassword,
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: RapidGuardColors.red,
                                  foregroundColor: RapidGuardColors.white,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                child: isLoading
                                    ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: RapidGuardColors.white,
                                  ),
                                )
                                    : Text(
                                  'Send Reset Email',
                                  style: GoogleFonts.poppins(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    const SizedBox(height: 16),

                    // Back to Login
                    TextButton(
                      onPressed: () {
                        setState(() {
                          isForgotPasswordMode = false;
                          forgotPasswordEmailController.clear();
                        });
                      },
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.arrow_back, size: 16, color: RapidGuardColors.textGrey),
                          const SizedBox(width: 4),
                          Text(
                            'Back to Login',
                            style: GoogleFonts.poppins(
                              color: RapidGuardColors.textGrey,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}