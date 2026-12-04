import 'package:avilonx/screens/clock.dart';
import 'package:avilonx/screens/settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _open(WidgetTester t, Map<String, dynamic> data) async {
  await t.pumpWidget(MaterialApp(home: Builder(builder: (context) => TextButton(onPressed: () => showReceipt(context, data), child: const Text('open')))));
  await t.tap(find.text('open'));
  await t.pumpAndSettle();
}

void main() {
  testWidgets('a sticker in two clubs: one receipt, one section per club', (t) async {
    await _open(t, {
      'status': 'accepted', 'pigeon_ring': 'PH-3', 'race': 'Sunday Race', 'club_name': 'Club A', 'received_at_utc': '2026-12-01T02:42:15',
      'results': [
        {'status': 'accepted', 'club_name': 'Club A', 'race': 'Sunday Race', 'received_at_utc': '2026-12-01T02:42:15', 'flight_seconds': 11535, 'speed_m_per_min': 1234.567},
        {'status': 'accepted', 'club_name': 'Club B', 'race': 'Sunday Race', 'received_at_utc': '2026-12-01T02:42:15', 'flight_seconds': 11235, 'speed_m_per_min': 1198.33},
        {'status': 'rejected', 'club_name': 'Club D', 'race': 'Sunday Race', 'message': 'Sunday Race (Club D) has not been released yet.'},
      ],
    });
    expect(find.text('Pigeon clocked · 2 clubs'), findsOneWidget);
    expect(find.text('Club A · Sunday Race'), findsOneWidget);
    expect(find.text('Club B · Sunday Race'), findsOneWidget);
    expect(find.textContaining('has not been released yet'), findsOneWidget);
    expect(find.textContaining('1,198.33 m/min'), findsOneWidget);
    expect(find.text('Release point'), findsNothing);
  });

  testWidgets('a single race keeps the usual receipt', (t) async {
    await _open(t, {'status': 'accepted', 'pigeon_ring': 'PH-1', 'race': 'Lipa Derby', 'received_at_utc': '2026-12-01T01:41:07'});
    expect(find.text('Pigeon clocked'), findsOneWidget);
    expect(find.text('Release point'), findsOneWidget);
  });

  testWidgets('My clubs: racing or no race now, no switch', (t) async {
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: MyClubsList(clubs: [
      {'club_id': 1, 'club_name': 'JMB Club', 'member_no': 'M-02', 'loft_name': 'Sea Loft', 'racing': true, 'racing_race': 'Sunday Derby'},
      {'club_id': 2, 'club_name': 'Lipa Flyers', 'member_no': '101', 'loft_name': 'Sea Loft', 'racing': false},
    ]))));
    expect(find.text('Racing · Sunday Derby'), findsOneWidget);
    expect(find.text('No race now'), findsOneWidget);
    expect(find.byType(Switch), findsNothing);
  });
}
