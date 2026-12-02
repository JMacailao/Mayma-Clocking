import 'package:avilonx/biometric.dart';
import 'package:avilonx/club_logic.dart';
import 'package:avilonx/main.dart';
import 'package:avilonx/screens/login.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_auth/local_auth.dart';
import 'package:local_auth_platform_interface/types/auth_messages.dart';
import 'package:material_ui/material_ui.dart';

/// A phone with (or without) a fingerprint, answering yes or no.
class FakeAuth extends LocalAuthentication {
  FakeAuth({this.has = true, this.answer = true});
  final bool has;
  bool answer;
  int asked = 0;
  @override
  Future<bool> isDeviceSupported() async => has;
  @override
  Future<List<BiometricType>> getAvailableBiometrics() async => has ? [BiometricType.fingerprint] : [];
  @override
  Future<bool> authenticate({required String localizedReason, Iterable<AuthMessages> authMessages = const <AuthMessages>[], bool biometricOnly = false, bool sensitiveTransaction = true, bool persistAcrossBackgrounding = false}) async {
    asked++;
    return answer;
  }
}

void main() {
  group('Race day ranking', () {
    final race = {'id': 1, 'release_at_utc': '2026-12-02 00:00:00'};
    final entries = [
      {'id': 10, 'race_id': 1, 'member_id': 1, 'pigeon_ring': 'PH-1', 'distance_m': 120000},
      {'id': 11, 'race_id': 1, 'member_id': 2, 'pigeon_ring': 'PH-2', 'distance_m': 120000},
      {'id': 12, 'race_id': 1, 'member_id': 2, 'pigeon_ring': 'PH-3', 'distance_m': 120000},
      {'id': 13, 'race_id': 2, 'member_id': 2, 'pigeon_ring': 'OTHER', 'distance_m': 1000},
    ];
    final clocks = [
      {'race_entry_id': 10, 'received_at_utc': '2026-12-02 02:00:00', 'verification': 'provisional'}, // 1,000 m/min
      {'race_entry_id': 11, 'received_at_utc': '2026-12-02 01:40:00', 'verification': 'verified'}, // 1,200 m/min
      {'race_entry_id': 12, 'received_at_utc': '2026-12-02 01:30:00', 'verification': 'rejected'},
      {'race_entry_id': 13, 'received_at_utc': '2026-12-02 00:10:00', 'verification': 'provisional'},
    ];
    final members = [{'id': 1, 'full_name': 'Ana'}, {'id': 2, 'full_name': 'Ben'}];

    test('fastest first, rejected last and not ranked, other races left out', () {
      final list = rankArrivals(race: race, entries: entries, clocks: clocks, members: members);
      expect(list.map((a) => a.entry['pigeon_ring']), ['PH-2', 'PH-1', 'PH-3']);
      expect(list.map((a) => a.rank), [1, 2, null]);
      expect(list[0].speed, closeTo(1200, 0.001));
      expect(list[0].member?['full_name'], 'Ben');
      expect(list[1].flightSeconds, 7200);
    });
  });

  group('Club clocking: finding the pigeon', () {
    final open = [
      {'id': 1, 'race_id': 1, 'pigeon_ring': 'PH-1', 'barcode': '00012326', 'nfc_tag': '04A2B3C4'},
      {'id': 2, 'race_id': 2, 'pigeon_ring': 'PH-1', 'barcode': '00012426', 'nfc_tag': '04A2B3C5'},
      {'id': 3, 'race_id': 2, 'pigeon_ring': 'PH-9', 'barcode': null, 'nfc_tag': '04A2B3C4'},
    ];
    test('by NFC tag', () {
      expect(findByTag(open, '04:a2:b3:c5').entry?['id'], 2);
      expect(findByTag(open, '04A2B3C4').problem, contains('more than one open race'));
      expect(findByTag(open, '04A2B3C4', raceId: 2).entry?['id'], 3);
      expect(findByTag(open, 'DEADBEEF').problem, contains('not registered'));
      expect(findByTag(open, '12').problem, contains('not a valid'));
    });
    test('by sticker number or ring', () {
      expect(findByCode(open, '00012426').entry?['id'], 2);
      expect(findByCode(open, ' ph-9 ').entry?['id'], 3);
      expect(findByCode(open, 'PH-1').problem, contains('more than one open race'));
      expect(findByCode(open, 'PH-1', raceId: 1).entry?['id'], 1);
      expect(findByCode(open, 'NOPE').problem, contains('No pigeon'));
      expect(findByCode(open, '').problem, contains('Type or scan'));
    });
  });

  group('Fingerprint sign-in', () {
    setUp(() => FlutterSecureStorage.setMockInitialValues({}));

    test('on only after the fingerprint; unlock needs it again; off deletes it', () async {
      final auth = FakeAuth();
      final bio = BiometricLogin(auth: auth);
      expect(await bio.available(), isTrue);
      auth.answer = false;
      expect(await bio.enable('Ana', 'secret123'), isFalse, reason: 'a failed fingerprint keeps it off');
      expect(await bio.savedUsername(), isNull);
      auth.answer = true;
      expect(await bio.enable(' Ana ', 'secret123'), isTrue);
      expect(await bio.savedUsername(), 'ana');
      auth.answer = false;
      expect(await bio.unlock(), isNull, reason: 'no password without the fingerprint');
      auth.answer = true;
      expect(await bio.unlock(), ('ana', 'secret123'));
      await bio.disable();
      expect(await bio.savedUsername(), isNull);
    });

    test('a phone without fingerprint or face: not available', () async {
      expect(await BiometricLogin(auth: FakeAuth(has: false)).available(), isFalse);
    });

    testWidgets('the sign-in screen offers the fingerprint when it is on', (t) async {
      FlutterSecureStorage.setMockInitialValues({'avilonx.bio.username': 'ana', 'avilonx.bio.password': 'x'});
      final auth = FakeAuth(answer: false); // the member cancels the prompt
      await t.pumpWidget(MaterialApp(home: LoginScreen(onSignedIn: (u, p) async {}, biometric: BiometricLogin(auth: auth))));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('bio-sign-in')), findsOneWidget);
      expect(find.text('Sign in as ana with fingerprint or face'), findsOneWidget);
      expect(auth.asked, 1, reason: 'asks once straight away');
      expect(find.text('Username'), findsOneWidget, reason: 'the password form stays');
    });

    testWidgets('no fingerprint saved: password only', (t) async {
      await t.pumpWidget(MaterialApp(home: LoginScreen(onSignedIn: (u, p) async {}, biometric: BiometricLogin(auth: FakeAuth()))));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('bio-sign-in')), findsNothing);
    });
  });

  testWidgets('Super Admin: website only', (t) async {
    var back = false;
    await t.pumpWidget(MaterialApp(home: SuperAdminScreen(onBack: () => back = true)));
    expect(find.text('The Super Admin uses the website'), findsOneWidget);
    expect(find.text('Open www.avilonx.site'), findsOneWidget);
    await t.tap(find.byKey(const Key('back-to-sign-in')));
    expect(back, isTrue);
  });

  testWidgets('Closed club: the reason and Sign out', (t) async {
    await t.pumpWidget(MaterialApp(home: ClubClosedScreen(club: 'JMB', reason: 'No credits', onSignedOut: () {})));
    expect(find.textContaining('No credits'), findsOneWidget);
    expect(find.text('Sign out'), findsOneWidget);
  });
}
