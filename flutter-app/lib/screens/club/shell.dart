// The club screens for administrators and staff: Race day, Clocking and More.
import 'package:material_ui/material_ui.dart';

import '../../api.dart';
import 'clock.dart';
import 'more.dart';
import 'race_day.dart';

class ClubShell extends StatefulWidget {
  const ClubShell({super.key, required this.profile, this.clubName, required this.onSignedOut});
  final Profile profile;
  final String? clubName;
  final VoidCallback onSignedOut;

  @override
  State<ClubShell> createState() => _ClubShellState();
}

class _ClubShellState extends State<ClubShell> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final club = widget.clubName;
    return Scaffold(
      body: IndexedStack(index: _tab, children: [
        RaceDayScreen(club: club),
        ClubClockScreen(club: club),
        ClubMoreScreen(profile: widget.profile, club: club, onSignedOut: widget.onSignedOut),
      ]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.timer_outlined), selectedIcon: Icon(Icons.timer), label: 'Race day'),
          NavigationDestination(icon: Icon(Icons.contactless_outlined), selectedIcon: Icon(Icons.contactless), label: 'Clocking'),
          NavigationDestination(icon: Icon(Icons.menu), label: 'More'),
        ],
      ),
    );
  }
}
