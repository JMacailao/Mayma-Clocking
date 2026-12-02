// Settings: account, password, My clubs (On / Off) and sign out.
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api.dart';
import '../config.dart';
import '../theme.dart';
import '../widgets/biometric_switch.dart';
import '../widgets/common.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.profile, this.club, required this.onSignedOut});
  final Profile profile;
  final String? club;
  final VoidCallback onSignedOut;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late Future<Map<String, dynamic>> _clubs = Api.myClubs();
  final _pass = TextEditingController(), _again = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    _pass.dispose();
    _again.dispose();
    super.dispose();
  }

  Future<void> _changePassword() async {
    if (_pass.text.length < 8) return showMessage(context, 'Use at least 8 characters.', error: true);
    if (_pass.text != _again.text) return showMessage(context, 'The two passwords are not the same.', error: true);
    setState(() => _saving = true);
    try {
      await Api.changePassword(_pass.text);
      _pass.clear();
      _again.clear();
      if (mounted) showMessage(context, 'Password changed.');
    } catch (error) {
      if (mounted) showMessage(context, errorText(error), error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _toggle(int clubId, bool on) async {
    try {
      await Api.setClubOn(clubId, on);
      if (!mounted) return;
      showMessage(context, on ? 'Club switched On: its races are open to you.' : 'Club switched Off: hidden, no clocking there.');
      setState(() => _clubs = Api.myClubs());
    } catch (error) {
      if (mounted) showMessage(context, errorText(error), error: true);
    }
  }

  Future<void> _signOut() async {
    await Api.signOut();
    widget.onSignedOut();
  }

  @override
  Widget build(BuildContext context) => ListView(padding: EdgeInsets.zero, children: [
        AvHeader(title: 'Settings', club: widget.club, pigeon: 'pigeon-side'),
        Padding(
          padding: const EdgeInsets.all(18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SectionCard(
              title: 'Account',
              icon: Icons.person_outline,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('Signed in as ${widget.profile.username}', style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                BiometricSwitch(username: widget.profile.username),
              ]),
            ),
            const SizedBox(height: 12),
            SectionCard(title: 'My clubs', icon: Icons.groups_outlined, child: _myClubs()),
            const SizedBox(height: 12),
            SectionCard(
              title: 'Change password',
              icon: Icons.lock_outline,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                TextField(controller: _pass, obscureText: true, decoration: const InputDecoration(labelText: 'New password')),
                const SizedBox(height: 10),
                TextField(controller: _again, obscureText: true, decoration: const InputDecoration(labelText: 'New password again')),
                const SizedBox(height: 14),
                MainButton(label: 'Change password', busy: _saving, onPressed: _changePassword),
              ]),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => launchUrl(Uri.parse(websiteUrl), mode: LaunchMode.externalApplication),
              icon: const Icon(Icons.open_in_new),
              label: const Text('Open www.avilonx.site (join a club, coordinates)'),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(foregroundColor: AvColors.bad),
              onPressed: _signOut,
              icon: const Icon(Icons.logout),
              label: const Text('Sign out'),
            ),
          ]),
        ),
      ]);

  Widget _myClubs() => FutureBuilder<Map<String, dynamic>>(
        future: _clubs,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          if (snap.hasError) return Text(errorText(snap.error!), style: const TextStyle(color: AvColors.muted));
          final clubs = List<Map<String, dynamic>>.from(snap.data?['clubs'] ?? const []);
          final onCount = clubs.where((c) => c['is_on'] == true).length;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('Switch a club Off to hide it: you cannot clock in its races while it is Off. At least one club stays On.',
                style: TextStyle(color: AvColors.muted, fontSize: 13)),
            for (final c in clubs)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('${c['club_name']}', style: const TextStyle(fontWeight: FontWeight.w800)),
                subtitle: Text('Member ID ${c['member_no'] ?? '—'} · ${c['loft_name'] ?? ''}'),
                value: c['is_on'] == true,
                onChanged: c['is_on'] == true && onCount == 1 ? null : (v) => _toggle((c['club_id'] as num).toInt(), v),
              ),
          ]);
        },
      );
}
