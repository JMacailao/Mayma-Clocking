// The member app: five screens with a bottom bar, like the website on phones.
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import 'clock.dart';
import 'dashboard.dart';
import 'history.dart';
import 'results.dart';
import 'settings.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.profile, this.clubName, required this.onSignedOut});
  final Profile profile;
  final String? clubName;
  final VoidCallback onSignedOut;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final p = widget.profile, club = widget.clubName;
    final screens = [
      DashboardScreen(profile: p, club: club, onClock: () => setState(() => _tab = 1)),
      ClockScreen(profile: p, club: club),
      HistoryScreen(profile: p, club: club),
      ResultsScreen(club: club, clubId: p.clubId),
      SettingsScreen(profile: p, club: club, onSignedOut: widget.onSignedOut),
    ];
    return Scaffold(
      body: IndexedStack(index: _tab, children: screens),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'My races'),
          NavigationDestination(icon: Icon(Icons.radio_button_checked_outlined), selectedIcon: Icon(Icons.radio_button_checked), label: 'Clocking'),
          NavigationDestination(icon: Icon(Icons.history), label: 'History'),
          NavigationDestination(icon: Icon(Icons.trending_up), label: 'Results'),
          NavigationDestination(icon: Icon(Icons.settings_outlined), selectedIcon: Icon(Icons.settings), label: 'Settings'),
        ],
      ),
    );
  }
}
