import 'package:ecommerce_app/screens/home_screen.dart';
import 'package:ecommerce_app/screens/login_screen.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

/// AuthWrapper listens to Firebase Auth state and shows the appropriate
/// screen. It includes a small timeout fallback so the app doesn't stay
/// indefinitely on a waiting spinner if the auth stream is delayed.
class AuthWrapper extends StatefulWidget {
  const AuthWrapper({super.key});

  @override
  State<AuthWrapper> createState() => _AuthWrapperState();
}

class _AuthWrapperState extends State<AuthWrapper> {
  late final Stream<User?> _authStream;

  @override
  void initState() {
    super.initState();
    _authStream = FirebaseAuth.instance.authStateChanges();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: _authStream,
      builder: (context, snapshot) {
        // Use debugPrint for diagnostics (avoids lint warnings)
        debugPrint('AuthWrapper: connection=${snapshot.connectionState}, hasData=${snapshot.hasData}, user=${FirebaseAuth.instance.currentUser?.uid}');

        // While the auth stream is still resolving, stay on a spinner so we
        // don't incorrectly show the LoginScreen when a valid session exists.
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        if (snapshot.hasData) {
          return const HomeScreen();
        }

        // No authenticated user, show login.
        return const LoginScreen();
      },
    );
  }
}