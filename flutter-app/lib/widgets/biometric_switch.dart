// Settings → "Sign in with fingerprint or face": on / off. Turning it on asks
// for the password once (checked with AvilonX) and the fingerprint or face.
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../biometric.dart';
import '../theme.dart';
import 'common.dart';

class BiometricSwitch extends StatefulWidget {
  const BiometricSwitch({super.key, required this.username, this.biometric});
  final String username;
  final BiometricLogin? biometric;

  @override
  State<BiometricSwitch> createState() => _BiometricSwitchState();
}

class _BiometricSwitchState extends State<BiometricSwitch> {
  late final BiometricLogin _bio = widget.biometric ?? BiometricLogin();
  bool? _available;
  bool _on = false, _busy = false;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    final available = await _bio.available();
    final saved = await _bio.savedUsername();
    if (mounted) {
      setState(() {
        _available = available;
        _on = saved == widget.username.trim().toLowerCase();
      });
    }
  }

  Future<void> _toggle(bool on) async {
    setState(() => _busy = true);
    try {
      if (!on) {
        await _bio.disable();
        if (mounted) showMessage(context, 'Fingerprint sign-in is off on this phone.');
      } else {
        final password = await _askPassword();
        if (password == null || password.isEmpty) return;
        await Api.signIn(widget.username, password); // the password must be right
        if (!await _bio.enable(widget.username, password)) return;
        if (mounted) showMessage(context, 'Done. Next time, sign in with your fingerprint or face.');
      }
      await _check();
    } catch (error) {
      if (mounted) showMessage(context, errorText(error), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _askPassword() {
    final controller = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Your password'),
        content: TextField(controller: controller, obscureText: true, autofocus: true, decoration: const InputDecoration(labelText: 'Password')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, controller.text), child: const Text('Continue')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_available == false) {
      return const ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(Icons.fingerprint, color: AvColors.muted),
        title: Text('Sign in with fingerprint or face'),
        subtitle: Text('Set up a fingerprint or face in the phone settings first.'),
      );
    }
    return SwitchListTile(
      key: const Key('bio-switch'),
      contentPadding: EdgeInsets.zero,
      secondary: const Icon(Icons.fingerprint, color: AvColors.blue),
      title: const Text('Sign in with fingerprint or face', style: TextStyle(fontWeight: FontWeight.w700)),
      subtitle: const Text('Your password is kept encrypted on this phone and opened only by your fingerprint or face.'),
      value: _on,
      onChanged: _available == null || _busy ? null : _toggle,
    );
  }
}
