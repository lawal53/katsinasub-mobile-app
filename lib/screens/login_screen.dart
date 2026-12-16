import 'guide_chat_screen.dart';
import 'dart:async';
import 'dart:io' show Platform;
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart' show PlatformException;
import 'package:google_sign_in/google_sign_in.dart';
import '../services/pin_guard.dart';
import '../l10n.dart';
import '../services/api_service.dart';
import '../services/notification_service.dart';
import 'register_screen.dart';
import 'forgot_password_screen.dart';
import 'dashboard_screen.dart';

// The website's Google client ID (public). The app asks Google for an identity token made for it,
// and the server checks that token before signing the customer in.
const String _googleWebClientId = '350847558184-20vr5e1e5fch3f2vqenrh707k0t3kgh6.apps.googleusercontent.com';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _api = ApiService();
  final _loginIdCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  bool _loading = false;
  String? _error;
  bool _obscure = true;

  Future<void> _showSuccessAndEnter() async {
    if (!mounted) return;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: const [
            Icon(Icons.check_circle, color: Color(0xFF0F9D6B), size: 54),
            SizedBox(height: 12),
            Text('Login Successful', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            SizedBox(height: 6),
            Text('Opening your account...', textAlign: TextAlign.center, style: TextStyle(fontSize: 13)),
          ],
        ),
      ),
    );
    await Future.delayed(const Duration(milliseconds: 1100));
    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).pop();
    Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const DashboardScreen()), (r) => false);
    PinGuard.reset();
  }

  Future<void> _submit() async {
    setState(() { _loading = true; _error = null; });
    final res = await _api.login(loginId: _loginIdCtrl.text.trim(), password: _passwordCtrl.text);
    setState(() => _loading = false);
    if (res['success'] == true) {
      try { await NotificationService().initAndRegister(); } catch (e) { /* push is optional */ }
      await _showSuccessAndEnter();
    } else {
      setState(() => _error = res['message'] ?? 'Login failed.');
    }
  }

  Future<void> _google() async {
    setState(() { _loading = true; _error = null; });
    try {
      final gsi = GoogleSignIn(scopes: ['email'], serverClientId: _googleWebClientId);
      await gsi.signOut(); // always show the account chooser
      final account = await gsi.signIn();
      if (account == null) { // the customer closed the Google window
        if (mounted) setState(() => _loading = false);
        return;
      }
      final auth = await account.authentication;
      final idToken = auth.idToken;
      if (idToken == null || idToken.isEmpty) throw Exception('no id token');
      final res = await _api.googleLogin(idToken);
      if (!mounted) return;
      setState(() => _loading = false);
      if (res['success'] == true) {
        try { await NotificationService().initAndRegister(); } catch (e) { /* push is optional */ }
        await _showSuccessAndEnter();
      } else {
        setState(() => _error = res['message'] ?? 'Google sign-in failed.');
      }
    } on PlatformException catch (e) {
      // Shows Google's own reason (for example "ApiException: 10") so a setup problem can be found quickly.
      if (!mounted) return;
      final detail = '${e.code}${e.message != null ? ' - ${e.message}' : ''}';
      setState(() { _loading = false; _error = 'Google sign-in failed ($detail). Please try again, or log in with your password.'; });
    } catch (e) {
      if (!mounted) return;
      var detail = e.toString();
      if (detail.length > 140) detail = detail.substring(0, 140);
      setState(() { _loading = false; _error = 'Google sign-in failed ($detail). Please try again, or log in with your password.'; });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: const GuideFab(),
      floatingActionButtonLocation: FloatingActionButtonLocation.endTop,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(26),
                  gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF0A1B36), Color(0xFF0B5A4A)]),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: const [
                    Text('Welcome back', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900, color: Colors.white)),
                    SizedBox(height: 6),
                    Text('Log in with the same account you use on the website.', style: TextStyle(color: Colors.white70)),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              if (_error != null) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: const Color(0xFFFDECEC), borderRadius: BorderRadius.circular(14)),
                  child: Text(_error!, style: const TextStyle(color: Color(0xFFB3261E), fontWeight: FontWeight.w600)),
                ),
                const SizedBox(height: 12),
              ],
              TextField(
                controller: _loginIdCtrl,
                decoration: InputDecoration(labelText: tr('Email, Username or Phone Number'), border: OutlineInputBorder()),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _passwordCtrl,
                obscureText: _obscure,
                decoration: InputDecoration(
                  labelText: tr('Password'),
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    icon: Icon(_obscure ? Icons.visibility_off : Icons.visibility),
                    onPressed: () => setState(() => _obscure = !_obscure),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: _loading ? null : _submit,
                child: _loading ? const CircularProgressIndicator() : const Text('Login'),
              ),
              if (Platform.isAndroid) ...[
                const SizedBox(height: 14),
                Row(children: const [
                  Expanded(child: Divider()),
                  Padding(padding: EdgeInsets.symmetric(horizontal: 12), child: Text('or')),
                  Expanded(child: Divider()),
                ]),
                const SizedBox(height: 14),
                // Same look as the website's button: green outline, dark-green text, coloured Google "G".
                OutlinedButton(
                  onPressed: _loading ? null : _google,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(50),
                    foregroundColor: Theme.of(context).brightness == Brightness.dark ? const Color(0xFF6EE7B7) : const Color(0xFF0B7D55),
                    side: const BorderSide(color: Color(0x8C11A06B), width: 1.5),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Image.asset('assets/google_g.png', width: 20, height: 20),
                      const SizedBox(width: 10),
                      const Text('Continue with Google'),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 12),
              TextButton(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ForgotPasswordScreen())),
                child: const Text('Forgot password?'),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const RegisterScreen())),
                child: const Text("Don't have an account? Create one"),
              ),
              TextButton.icon(
                onPressed: () async { await showLanguagePicker(context); if (mounted) setState(() {}); },
                icon: const Icon(Icons.language),
                label: const Text('Language'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
