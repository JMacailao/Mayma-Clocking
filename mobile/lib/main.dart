// AvilonX member app (Flutter). Same accounts, data and rules as the website:
// everything goes through the AvilonX Supabase project.
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'api.dart';
import 'config.dart';
import 'screens/login.dart';
import 'screens/shell.dart';
import 'theme.dart';
import 'widgets/common.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(url: supabaseUrl, publishableKey: supabaseKey);
  runApp(const AvilonxApp());
}

class AvilonxApp extends StatelessWidget {
  const AvilonxApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'AvilonX',
        debugShowCheckedModeBanner: false,
        theme: avilonxTheme(),
        home: const AuthGate(),
      );
}

/// Signed out: the sign-in screen. Signed in as a member: the app.
class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  Profile? _profile;
  String? _club;
  bool _loading = true, _notMember = false;
  StreamSubscription<AuthState>? _auth;

  @override
  void initState() {
    super.initState();
    _load();
    _auth = db.auth.onAuthStateChange.listen((event) {
      if (event.event == AuthChangeEvent.signedOut && mounted) setState(() => _profile = null);
    });
  }

  @override
  void dispose() {
    _auth?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final profile = await Api.profile();
      if (profile != null && !profile.isMember) {
        setState(() {
          _notMember = true;
          _profile = null;
        });
        return;
      }
      final club = profile == null ? null : await Api.clubName(profile.clubId);
      setState(() {
        _notMember = false;
        _profile = profile;
        _club = club;
      });
    } catch (error) {
      if (mounted) showMessage(context, errorText(error), error: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// After signing in: one device per account (when the club uses it), then the app.
  Future<void> _signedIn() async {
    final claim = await Api.claimDevice();
    if (claim['status'] == 'other_device' && mounted) {
      final where = claim['device_label'] ?? 'another device';
      final go = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Signed in on another device'),
          content: Text('This account is signed in on $where. The club allows one device per account. Sign out that device and continue here?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep the other')),
            TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Continue here')),
          ],
        ),
      );
      if (go != true) {
        await Api.signOut();
        return;
      }
      await Api.claimDevice(force: true);
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    if (_notMember) return const _NotMemberScreen();
    final profile = _profile;
    if (profile == null) return LoginScreen(onSignedIn: _signedIn);
    return HomeShell(profile: profile, clubName: _club, onSignedOut: () => setState(() => _profile = null));
  }
}

/// Club admins, staff and the Super Admin use the website for now.
class _NotMemberScreen extends StatelessWidget {
  const _NotMemberScreen();

  @override
  Widget build(BuildContext context) => Scaffold(
        body: ListView(padding: EdgeInsets.zero, children: [
          const AvHeader(title: 'Club tools', pigeon: 'pigeon-side'),
          Padding(
            padding: const EdgeInsets.all(18),
            child: SectionCard(
              title: 'Use the website',
              subtitle: 'This app is for members. Club administrators, staff and the Super Admin use www.avilonx.site.',
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                MainButton(label: 'Open www.avilonx.site', icon: Icons.open_in_new, onPressed: () => launchUrl(Uri.parse(websiteUrl), mode: LaunchMode.externalApplication)),
                const SizedBox(height: 10),
                OutlinedButton(onPressed: () async { await Api.signOut(); if (context.mounted) Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const AuthGate()), (_) => false); }, child: const Text('Sign out')),
              ]),
            ),
          ),
        ]),
      );
}
