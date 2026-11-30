import 'package:avilonx/format.dart';
import 'package:avilonx/screens/clock.dart';
import 'package:avilonx/update.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('format', () {
    test('database times without a zone are UTC, shown in PH time', () {
      expect(phDateTime('2026-11-30T05:30:55'), 'Nov 30, 2026, 1:30:55 PM');
      expect(phDateTime('2026-11-30 05:30:55+00:00'), 'Nov 30, 2026, 1:30:55 PM');
      expect(phTime('2026-11-30T16:00:00Z'), '12:00:00 AM');
      expect(phDateTime(null), '—');
    });

    test('PH today rolls over at 16:00 UTC', () {
      expect(phToday(DateTime.utc(2026, 11, 30, 15, 59)), '2026-11-30');
      expect(phToday(DateTime.utc(2026, 11, 30, 16, 0)), '2026-12-01');
    });

    test('flight time, speed and distance', () {
      expect(flightTime(5455), '01:30:55');
      expect(flightTime(-1), '—');
      expect(speed(1000.9234), '1,000.923');
      expect(km(91000), '91.00 km');
    });

    test('NFC tag IDs follow normalize_nfc_uid', () {
      expect(normalizeNfcUid('04:a2:b3:c4'), '04A2B3C4');
      expect(normalizeNfcUid('04A2B3C4D5E6F7'), '04A2B3C4D5E6F7');
      expect(normalizeNfcUid('123'), isNull);
      expect(normalizeNfcUid(''), '');
      expect(uidFromBytes([4, 162, 179, 196]), '04A2B3C4');
      expect(formatNfcUid('04A2B3C4'), '04:A2:B3:C4');
    });
  });

  group('Ready to Scan sheet', () {
    Future<ScanSheetState> pump(WidgetTester t, Map<String, dynamic> Function(String uid) reply, List<String> sent) async {
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ScanSheet(useNfc: false, raceId: 7, clock: (uid, race) async {
            sent.add('$uid@$race');
            return reply(uid);
          }),
        ),
      ));
      expect(find.text('Ready to Scan'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
      return t.state<ScanSheetState>(find.byType(ScanSheet));
    }

    testWidgets('a clocked tag shows Scan Complete, then Scan next goes back', (t) async {
      final sent = <String>[];
      final sheet = await pump(t, (_) => {'status': 'accepted', 'pigeon_ring': 'PHA-2026-1', 'received_at_utc': '2026-11-30T05:30:55', 'race': 'Lipa'}, sent);
      await sheet.onTag('04:a2:b3:c4');
      await t.pump();
      expect(sent, ['04A2B3C4@7']);
      expect(find.text('Scan Complete'), findsOneWidget);
      expect(find.text('PHA-2026-1 clocked'), findsOneWidget);
      await t.tap(find.text('Scan next'));
      await t.pump();
      expect(find.text('Ready to Scan'), findsOneWidget);
    });

    testWidgets('a refused tag shows Not clocked with the reason', (t) async {
      final sent = <String>[];
      final sheet = await pump(t, (_) => {'status': 'rejected', 'message': 'This tag is not entered in an open race.'}, sent);
      await sheet.onTag('04A2B3C4');
      await t.pump();
      expect(find.text('Not clocked'), findsOneWidget);
      expect(find.text('This tag is not entered in an open race.'), findsOneWidget);
    });

    testWidgets('a bad tag ID is not sent', (t) async {
      final sent = <String>[];
      final sheet = await pump(t, (_) => {'status': 'accepted'}, sent);
      await sheet.onTag('123');
      await t.pump();
      expect(sent, isEmpty);
      expect(find.text('Not clocked'), findsOneWidget);
    });
  });

  test('update check reads the GitHub release', () {
    final r = parseRelease({
      'tag_name': 'android-1.0.6',
      'assets': [
        {'name': 'AvilonX.apk', 'browser_download_url': 'https://github.com/x/AvilonX.apk'},
      ],
    });
    expect(r?.versionCode, 6);
    expect(r?.versionName, '1.0.6');
    expect(parseRelease({'tag_name': 'v2', 'assets': []}), isNull);
    expect(parseRelease({'tag_name': 'android-1.0.6', 'assets': []}), isNull);
  });
}
