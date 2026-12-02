// AvilonX app (Flutter) for members, club administrators and staff. Same
// accounts, data and rules as the website: everything goes through the AvilonX
// Supabase project. The Super Admin works only on the website: the app signs
// them out at once.
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'api.dart';
import 'config.dart';
import 'biometric.dart';
import 'screens/club/shell.dart';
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

/// Signed out: the sign-in screen. Members: the member screens. Club
/// administrators and staff: the club screens (or the lock screen when the
/// club account is closed). The Super Admin: refused, website only.
class AuthGate extends StatefulWidget {
  const AuthGate({super.key, this.biometric});
  final BiometricLogin? biometric;

  @override
  State<AuthGate> createState() => _AuthGateState();
}

enum _Gate { loading, signedOut, member, club, closed, superAdmin, unsupported }

class _AuthGateState extends State<AuthGate> {
  late final BiometricLogin _bio = widget.biometric ?? BiometricLogin();
  _Gate _gate = _Gate.loading;
  Profile? _profile;
  String? _club, _closedReason;
  StreamSubscription<AuthState>? _auth;

  @override
  void initState() {
    super.initState();
    _load();
    _auth = db.auth.onAuthStateChange.listen((event) {
      if (event.event == AuthChangeEvent.signedOut && mounted && _gate != _Gate.superAdmin) setState(() => _gate = _Gate.signedOut);
    });
  }

  @override
  void dispose() {
    _auth?.cancel();
    super.dispose();
  }

  /// The Super Admin may not use the app: signed out at once, nothing loaded.
  Future<void> _refuseSuperAdmin(String? username) async {
    setState(() => _gate = _Gate.superAdmin);
    try {
      await db.auth.signOut();
    } catch (_) {/* already signed out */}
    if (username != null && await _bio.savedUsername() == username.trim().toLowerCase()) await _bio.disable();
  }

  Future<void> _load() async {
    setState(() => _gate = _Gate.loading);
    try {
      final profile = await Api.profile();
      if (profile == null) return setState(() => _gate = _Gate.signedOut);
      if (profile.isSuperAdmin) {
        await _refuseSuperAdmin(profile.username);
        return;
      }
      final club = await Api.clubName(profile.clubId);
      _profile = profile;
      _club = club;
      if (profile.isClubTeam) {
        final status = await Api.clubAccountStatus();
        if (status['is_closed'] == true) {
          _closedReason = status['closed_reason'] as String?;
          return setState(() => _gate = _Gate.closed);
        }
        return setState(() => _gate = _Gate.club);
      }
      setState(() => _gate = profile.isMember ? _Gate.member : _Gate.unsupported);
    } catch (error) {
      if (mounted) {
        setState(() => _gate = _Gate.signedOut);
        showMessage(context, errorText(error), error: true);
      }
    }
  }

  /// After signing in: the Super Admin is refused first; then one device per
  /// account (when the club uses it), the offer to use fingerprint next time,
  /// and the app.
  Future<void> _signedIn(String username, String password) async {
    final profile = await Api.profile();
    if (profile?.isSuperAdmin == true) return _refuseSuperAdmin(username);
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
    await _offerBiometric(username, password);
    await _load();
  }

  Future<void> _offerBiometric(String username, String password) async {
    if (!mounted || !await _bio.available()) return;
    final saved = await _bio.savedUsername();
    if (saved == username) {
      await _bio.enable(username, password).catchError((_) => false); // keep the newest password
      return;
    }
    if (!mounted) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.fingerprint, size: 40),
        title: const Text('Sign in faster next time?'),
        content: Text('Use your fingerprint or face to sign in as $username on this phone. Your password is kept encrypted on this phone only.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Not now')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Use fingerprint')),
        ],
      ),
    );
    if (yes == true) await _bio.enable(username, password);
  }

  void _signedOut() => setState(() => _gate = _Gate.signedOut);

  @override
  Widget build(BuildContext context) {
    final profile = _profile;
    return switch (_gate) {
      _Gate.loading => const Scaffold(body: Center(child: CircularProgressIndicator())),
      _Gate.signedOut => LoginScreen(onSignedIn: _signedIn, biometric: _bio),
      _Gate.superAdmin => SuperAdminScreen(onBack: _signedOut),
      _Gate.closed => ClubClosedScreen(club: _club, reason: _closedReason, onSignedOut: _signedOut),
      _Gate.club => ClubShell(profile: profile!, clubName: _club, onSignedOut: _signedOut),
      _Gate.member => HomeShell(profile: profile!, clubName: _club, onSignedOut: _signedOut),
      _Gate.unsupported => SuperAdminScreen(onBack: _signedOut, text: 'This account cannot use the app. Use www.avilonx.site.'),
    };
  }
}

/// The Super Admin works only on the website.
class SuperAdminScreen extends StatelessWidget {
  const SuperAdminScreen({super.key, required this.onBack, this.text});
  final VoidCallback onBack;
  final String? text;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: ListView(padding: EdgeInsets.zero, children: [
          const AvHeader(title: 'Website only', pigeon: 'pigeon-side'),
          Padding(
            padding: const EdgeInsets.all(18),
            child: SectionCard(
              title: text == null ? 'The Super Admin uses the website' : 'Use the website',
              subtitle: text ?? 'For safety, the Super Admin account cannot sign in to the app. You have been signed out. Use www.avilonx.site on a computer or the phone browser.',
              icon: Icons.admin_panel_settings_outlined,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                MainButton(label: 'Open www.avilonx.site', icon: Icons.open_in_new, onPressed: () => launchUrl(Uri.parse(websiteUrl), mode: LaunchMode.externalApplication)),
                const SizedBox(height: 10),
                OutlinedButton(key: const Key('back-to-sign-in'), onPressed: onBack, child: const Text('Back to sign in')),
              ]),
            ),
          ),
        ]),
      );
}

/// A club account closed by the Super Admin: administrators and staff are locked out.
class ClubClosedScreen extends StatelessWidget {
  const ClubClosedScreen({super.key, this.club, this.reason, required this.onSignedOut});
  final String? club, reason;
  final VoidCallback onSignedOut;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: ListView(padding: EdgeInsets.zero, children: [
          AvHeader(title: 'Club account closed', club: club, pigeon: 'pigeon-side'),
          Padding(
            padding: const EdgeInsets.all(18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Note('This club account is closed.${reason == null || reason!.isEmpty ? '' : ' Reason: $reason'}', kind: NoteKind.bad),
              const SizedBox(height: 12),
              const Text('Contact AvilonX to reopen it. Your members and loft readers can still clock.'),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: () async {
                  await Api.signOut();
                  onSignedOut();
                },
                icon: const Icon(Icons.logout),
                label: const Text('Sign out'),
              ),
            ]),
          ),
        ]),
      );
}
