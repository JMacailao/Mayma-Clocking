// Sign in with the AvilonX username and password (same accounts as the website).
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../theme.dart';
import '../widgets/common.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.onSignedIn});
  final Future<void> Function() onSignedIn;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _user = TextEditingController();
  final _pass = TextEditingController();
  bool _busy = false, _show = false;
  String? _error;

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
      await widget.onSignedIn();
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
            title: 'Member sign in',
            subtitle: 'Sign in with the username and password your club administrator gave you.',
            child: Form(
              key: _form,
              child: AutofillGroup(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (_error != null) ...[Note(_error!, kind: NoteKind.bad), const SizedBox(height: 14)],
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
