// Club → More: results, fingerprint sign-in, the website (for the desk work:
// imports, printing, billing, settings) and sign out.
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../api.dart';
import '../../config.dart';
import '../../theme.dart';
import '../../widgets/biometric_switch.dart';
import '../../widgets/common.dart';
import '../results.dart';

class ClubMoreScreen extends StatelessWidget {
  const ClubMoreScreen({super.key, required this.profile, this.club, required this.onSignedOut});
  final Profile profile;
  final String? club;
  final VoidCallback onSignedOut;

  void _open(String path) => launchUrl(Uri.parse('$websiteUrl/$path'), mode: LaunchMode.externalApplication);

  @override
  Widget build(BuildContext context) => ListView(padding: EdgeInsets.zero, children: [
        AvHeader(title: 'More', club: club, pigeon: 'pigeon-side'),
        Padding(
          padding: const EdgeInsets.all(18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SectionCard(
              title: 'Signed in as ${profile.username}',
              subtitle: profile.isAdmin ? 'Club administrator' : 'Club staff',
              icon: Icons.badge_outlined,
              child: BiometricSwitch(username: profile.username),
            ),
            const SizedBox(height: 12),
            SectionCard(
              child: Column(children: [
                ListTile(
                  key: const Key('club-results'),
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.trending_up, color: AvColors.blue),
                  title: const Text('Race results', style: TextStyle(fontWeight: FontWeight.w700)),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => Scaffold(body: ResultsScreen(club: club, clubId: profile.clubId)))),
                ),
                const Divider(),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.open_in_new, color: AvColors.blue),
                  title: const Text('Open the website', style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(profile.isAdmin
                      ? 'Race schedules, entries, Excel imports, printing, billing and club settings'
                      : 'Race entries, printing and the full club tools'),
                  onTap: () => _open('pages/login/index.html'),
                ),
              ]),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(foregroundColor: AvColors.bad),
              onPressed: () async {
                await Api.signOut();
                onSignedOut();
              },
              icon: const Icon(Icons.logout),
              label: const Text('Sign out'),
            ),
          ]),
        ),
      ]);
}
