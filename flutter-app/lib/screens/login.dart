// Sign in with the AvilonX username and password (same accounts as the website).
import 'package:material_ui/material_ui.dart';

import 'package:supabase_flutter/supabase_flutter.dart' show AuthException;

import '../api.dart';
import '../biometric.dart';
import '../theme.dart';
import '../widgets/common.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.onSignedIn, this.biometric});
  /// Called after a successful sign-in with the username and password used.
  final Future<void> Function(String username, String password) onSignedIn;
  final BiometricLogin? biometric;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _user = TextEditingController();
  final _pass = TextEditingController();
  bool _busy = false, _show = false;
  String? _error;
  late final BiometricLogin _bio = widget.biometric ?? BiometricLogin();
  String? _bioUser; // fingerprint / face sign-in is on for this username

  @override
  void initState() {
    super.initState();
    _checkBiometric();
  }

  Future<void> _checkBiometric() async {
    final user = await _bio.savedUsername();
    if (user == null || !await _bio.available()) return;
    if (!mounted) return;
    setState(() => _bioUser = user);
    _bioSignIn(); // ask straight away; the password form stays as the fallback
  }

  Future<void> _bioSignIn() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final creds = await _bio.unlock();
      if (creds == null) return; // cancelled: the member can use the password
      final (user, pass) = creds;
      try {
        await Api.signIn(user, pass);
      } on AuthException catch (error) {
        // The password was changed: fingerprint needs the new one.
        if (RegExp(r'invalid login|invalid_credentials', caseSensitive: false).hasMatch(error.message)) {
          await _bio.disable();
          if (mounted) setState(() => _bioUser = null);
          throw Exception('Your password was changed. Sign in with your password, then turn on fingerprint again.');
        }
        rethrow;
      }
      await widget.onSignedIn(user, pass);
    } catch (error) {
      if (mounted) setState(() => _error = errorText(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _user.dispose();
    _pass.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await Api.signIn(_user.text, _pass.text);
      await widget.onSignedIn(_user.text.trim().toLowerCase(), _pass.text);
    } catch (error) {
      if (mounted) setState(() => _error = errorText(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: ListView(padding: EdgeInsets.zero, children: [
        const AvHeader(title: 'Welcome to AvilonX', subtitle: 'Clock arrivals, track performance and see race results.', pigeon: 'pigeon-side'),
        Padding(
          padding: const EdgeInsets.all(18),
          child: SectionCard(
            title: 'Sign in',
            subtitle: 'Members, club administrators and staff: use your AvilonX username and password.',
            child: Form(
              key: _form,
              child: AutofillGroup(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (_error != null) ...[Note(_error!, kind: NoteKind.bad), const SizedBox(height: 14)],
                  if (_bioUser != null) ...[
                    OutlinedButton.icon(
                      key: const Key('bio-sign-in'),
                      onPressed: _busy ? null : _bioSignIn,
                      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(54)),
                      icon: const Icon(Icons.fingerprint, size: 28),
                      label: Text('Sign in as $_bioUser with fingerprint or face'),
                    ),
                    const SizedBox(height: 10),
                    const Text('Or sign in with your password:', textAlign: TextAlign.center, style: TextStyle(color: AvColors.muted, fontSize: 13)),
                    const SizedBox(height: 10),
                  ],
                  const Text('Username', style: TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  TextFormField(
                    controller: _user,
                    autofillHints: const [AutofillHints.username],
                    autocorrect: false,
                    enableSuggestions: false,
                    textInputAction: TextInputAction.next,
                    validator: (v) => (v ?? '').trim().length < 3 ? 'Enter your username.' : null,
                  ),
                  const SizedBox(height: 14),
                  const Text('Password', style: TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  TextFormField(
                    controller: _pass,
                    obscureText: !_show,
                    autofillHints: const [AutofillHints.password],
                    textInputAction: TextInputAction.done,
                    onFieldSubmitted: (_) => _submit(),
                    validator: (v) => (v ?? '').isEmpty ? 'Enter your password.' : null,
                    decoration: InputDecoration(
                      suffixIcon: IconButton(
                        tooltip: _show ? 'Hide password' : 'Show password',
                        icon: Icon(_show ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                        onPressed: () => setState(() => _show = !_show),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  MainButton(label: 'Sign in', icon: Icons.arrow_forward, busy: _busy, onPressed: _submit),
                  const SizedBox(height: 14),
                  const Text('Forgot your password? Ask your club administrator, or use "Forgot password?" on www.avilonx.site.',
                      textAlign: TextAlign.center, style: TextStyle(color: AvColors.muted, fontSize: 13)),
                ]),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}
