// Clock a pigeon: Sticker (type or scan the scratch code) and Eclock (the
// phone's NFC reads the bird's tag; "Ready to Scan" sheet like the website).
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:nfc_manager/nfc_manager.dart';
import 'package:nfc_manager/nfc_manager_android.dart';

import '../api.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets/common.dart';

class ClockScreen extends StatefulWidget {
  const ClockScreen({super.key, required this.profile, this.club});
  final Profile profile;
  final String? club;

  @override
  State<ClockScreen> createState() => _ClockScreenState();
}

class _ClockScreenState extends State<ClockScreen> {
  bool _eclock = false;
  final _code = TextEditingController();
  bool _sending = false;
  int? _raceId;
  late Future<List<Map<String, dynamic>>> _races = _loadRaces();

  Future<List<Map<String, dynamic>>> _loadRaces() async {
    final ids = await Api.myMemberIds(widget.profile);
    final results = await Future.wait([Api.openRaces(), Api.entries(ids)]);
    final entries = results[1];
    return results[0].where((r) => entries.any((e) => e['race_id'] == r['id'])).toList();
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _sendSticker() async {
    final code = _code.text.trim();
    if (code.isEmpty) return showMessage(context, 'Type or scan the scratch code.', error: true);
    setState(() => _sending = true);
    try {
      final data = await Api.clockSticker(code);
      if (!mounted) return;
      final ok = data['status'] == 'accepted' || data['status'] == 'duplicate';
      if (ok) {
        _code.clear();
        await showReceipt(context, data);
      } else {
        showMessage(context, (data['message'] ?? 'Not clocked.').toString(), error: true);
      }
    } catch (error) {
      if (mounted) showMessage(context, errorText(error), error: true);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _scanCode() async {
    final value = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const ScannerPage()));
    if (value != null && value.isNotEmpty) {
      _code.text = value;
      await _sendSticker();
    }
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: () async {
        final next = _loadRaces();
        setState(() => _races = next);
        await next;
      },
      child: ListView(padding: EdgeInsets.zero, children: [
        AvHeader(title: 'Clock a pigeon', club: widget.club, pigeon: 'pigeon-curious'),
        Padding(
          padding: const EdgeInsets.all(18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('Record your pigeon', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: AvColors.ink)),
            const Text('Choose a way to clock your pigeon in the current race.', style: TextStyle(color: AvColors.muted)),
            const SizedBox(height: 14),
            _tabs(),
            const SizedBox(height: 14),
            _eclock ? _eclockCard() : _stickerCard(),
          ]),
        ),
      ]),
    );
  }

  Widget _tabs() {
    Widget tab(String label, IconData icon, bool on, VoidCallback tap) => Expanded(
          child: Semantics(
            selected: on,
            button: true,
            child: InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: tap,
              child: Container(
                height: 50,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(999),
                  gradient: on ? const LinearGradient(colors: [AvColors.blueDeep, AvColors.blue]) : null,
                ),
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(icon, color: on ? Colors.white : AvColors.ink, size: 22),
                  const SizedBox(width: 8),
                  Text(label, style: TextStyle(color: on ? Colors.white : AvColors.ink, fontWeight: FontWeight.w800, fontSize: 16)),
                ]),
              ),
            ),
          ),
        );
    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(color: const Color(0xFFE6EEF9), borderRadius: BorderRadius.circular(999)),
      child: Row(children: [
        tab('Sticker', Icons.qr_code_2, !_eclock, () => setState(() => _eclock = false)),
        tab('Eclock', Icons.contactless_outlined, _eclock, () => setState(() => _eclock = true)),
      ]),
    );
  }

  Widget _openRaces() => FutureBuilder<List<Map<String, dynamic>>>(
        future: _races,
        builder: (context, snap) {
          final races = snap.data ?? const [];
          final text = snap.connectionState != ConnectionState.done
              ? 'Checking your open races…'
              : races.isEmpty
                  ? 'No race of yours is open right now.'
                  : 'Open now: ${races.map((r) => r['name']).join(', ')}. The race is found from the sticker.';
          return Text(text, style: const TextStyle(color: AvColors.muted));
        },
      );

  Widget _stickerCard() => SectionCard(
        title: 'Clock with sticker scratch code',
        icon: Icons.qr_code_2,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _openRaces(),
          const SizedBox(height: 12),
          const Text('Scratch code', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Row(children: [
            Expanded(
              child: TextField(
                controller: _code,
                autocorrect: false,
                enableSuggestions: false,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => _sendSticker(),
                decoration: const InputDecoration(hintText: 'Type or scan the code'),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filledTonal(tooltip: 'Scan the code with the camera', iconSize: 28, onPressed: _scanCode, icon: const Icon(Icons.qr_code_scanner)),
          ]),
          const SizedBox(height: 16),
          MainButton(label: 'Submit clocking', busy: _sending, onPressed: _sendSticker),
        ]),
      );

  Widget _eclockCard() => SectionCard(
        title: 'Clock with NFC tag',
        subtitle: "Use your phone's NFC to scan the pigeon's tag and record its arrival.",
        icon: Icons.contactless_outlined,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Note('Press Start scanning, then hold each arriving pigeon\'s tag against the back of this phone. Each tap is sent straight away.'),
          const SizedBox(height: 14),
          const Text('Race', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          FutureBuilder<List<Map<String, dynamic>>>(
            future: _races,
            builder: (context, snap) => DropdownButtonFormField<int?>(
              initialValue: _raceId,
              isExpanded: true,
              decoration: const InputDecoration(prefixIcon: Icon(Icons.emoji_events_outlined)),
              items: [
                const DropdownMenuItem<int?>(value: null, child: Text("Any open race I'm entered in")),
                for (final r in snap.data ?? const <Map<String, dynamic>>[])
                  DropdownMenuItem<int?>(value: (r['id'] as num).toInt(), child: Text('${r['name']} · ${r['release_location'] ?? ''}', overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (v) => setState(() => _raceId = v),
            ),
          ),
          const SizedBox(height: 16),
          MainButton(label: 'Start scanning', icon: Icons.contactless, onPressed: () => showScanSheet(context, raceId: _raceId)),
        ]),
      );
}

/// Full-screen camera that returns the first barcode or QR code it sees.
class ScannerPage extends StatefulWidget {
  const ScannerPage({super.key});

  @override
  State<ScannerPage> createState() => ScannerPageState();
}

class ScannerPageState extends State<ScannerPage> {
  bool _done = false;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white, title: const Text('Scan the scratch code')),
        body: Stack(children: [
          MobileScanner(onDetect: (capture) {
            final value = capture.barcodes.map((b) => b.rawValue).whereType<String>().firstOrNull;
            if (value == null || _done) return;
            _done = true;
            Navigator.of(context).pop(value);
          }),
          const Align(
            alignment: Alignment(0, 0.85),
            child: Text('Point the camera at the code under the scratch area', style: TextStyle(color: Colors.white, fontSize: 15)),
          ),
        ]),
      );
}

/// The receipt after a clocking (same details as the website's).
Future<void> showReceipt(BuildContext context, Map<String, dynamic> d) => showDialog(
      context: context,
      builder: (context) {
        final accepted = d['status'] == 'accepted';
        // One sticker in several clubs (sticker-many-clubs.sql): one section per club.
        final many = (d['results'] is List ? List<Map>.from(d['results'] as List) : const <Map>[]);
        if (many.length > 1) return _ManyReceipt(d: d, results: many);
        final rows = <(String, String)>[
          ('Race', '${d['race'] ?? '—'}'),
          if (d['club_name'] != null) ('Club', '${d['club_name']}'),
          ('Pigeon ring', '${d['pigeon_ring'] ?? '—'}'),
          ('Release point', '${d['release_location'] ?? '—'}'),
          ('Arrival time', phDateTime(d['received_at_utc'])),
          ('Flying time', flightTime(d['flight_seconds'])),
          ('Distance', km(d['distance_m'])),
          ('Speed', d['speed_m_per_min'] == null ? '—' : '${speed(d['speed_m_per_min'])} m/min'),
        ];
        return AlertDialog(
          title: Text(accepted ? 'Pigeon clocked' : 'Already clocked'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(accepted ? 'Provisional until verified by the club.' : 'This pigeon already had a receipt; here are its details.', style: const TextStyle(color: AvColors.muted, fontSize: 13)),
            const SizedBox(height: 10),
            for (final (label, value) in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(children: [
                  Expanded(child: Text(label, style: const TextStyle(color: AvColors.muted))),
                  Flexible(child: Text(value, textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w700))),
                ]),
              ),
          ]),
          actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
        );
      },
    );

/// "Ready to Scan": the phone's NFC reads each tag and clocks the bird.
Future<void> showScanSheet(BuildContext context, {int? raceId, Future<Map<String, dynamic>> Function(String uid, int? raceId)? clock}) => showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ScanSheet(raceId: raceId, clock: clock),
    );

enum ScanState { ready, done, error }

class ScanSheet extends StatefulWidget {
  const ScanSheet({super.key, this.raceId, this.clock, this.useNfc = true});
  final int? raceId;

  /// false in tests: no NFC session, tags come through [ScanSheetState.onTag].
  final bool useNfc;

  /// Sends a tag; replaced in tests.
  final Future<Map<String, dynamic>> Function(String uid, int? raceId)? clock;

  @override
  State<ScanSheet> createState() => ScanSheetState();
}

class ScanSheetState extends State<ScanSheet> {
  ScanState state = ScanState.ready;
  String title = 'Ready to Scan', text = "Hold your phone near the pigeon's tag.", detail = '';
  bool _session = false, _busy = false;

  @override
  void initState() {
    super.initState();
    if (widget.useNfc) _start();
  }

  @override
  void dispose() {
    if (_session) NfcManager.instance.stopSession();
    super.dispose();
  }

  Future<void> _start() async {
    try {
      final available = await NfcManager.instance.checkAvailability();
      if (available != NfcAvailability.enabled) {
        _show(ScanState.error, 'NFC is off', available == NfcAvailability.disabled
            ? 'Turn on NFC in the phone settings, then try again.'
            : 'This phone cannot read NFC tags. Use the Sticker tab instead.');
        return;
      }
      await NfcManager.instance.startSession(
        pollingOptions: {NfcPollingOption.iso14443, NfcPollingOption.iso15693},
        onDiscovered: (tag) async {
          final id = NfcTagAndroid.from(tag)?.id;
          if (id == null) return _show(ScanState.error, 'Could not read the tag', 'Hold it still against the back of the phone.');
          await onTag(uidFromBytes(id));
        },
      );
      _session = true;
    } catch (error) {
      _show(ScanState.error, 'NFC is not ready', errorText(error));
    }
  }

  /// A tag was read: clock the bird and show the result.
  Future<void> onTag(String raw) async {
    if (_busy || state != ScanState.ready) return;
    final uid = normalizeNfcUid(raw);
    if (uid == null || uid.isEmpty) return _show(ScanState.error, 'Not clocked', 'That is not a valid tag ID.');
    _busy = true;
    try {
      final d = await (widget.clock ?? (u, r) => Api.clockTag(u, raceId: r))(uid, widget.raceId);
      final status = d['status'];
      if (status == 'accepted' || status == 'duplicate') {
        _show(ScanState.done, status == 'accepted' ? 'Scan Complete' : 'Already clocked',
            '${d['pigeon_ring'] ?? formatNfcUid(uid)} ${status == 'accepted' ? 'clocked' : 'already has a receipt'}',
            '${phDateTime(d['received_at_utc'])} · ${d['race'] ?? ''}');
      } else {
        _show(ScanState.error, 'Not clocked', (d['message'] ?? 'This tag could not be clocked.').toString(), 'Tag ${formatNfcUid(uid)}');
      }
    } catch (error) {
      _show(ScanState.error, 'Not clocked', errorText(error), 'Tag ${formatNfcUid(uid)}');
    } finally {
      _busy = false;
    }
  }

  void _show(ScanState s, String t, String x, [String d = '']) {
    if (!mounted) return;
    setState(() {
      state = s;
      title = t;
      text = x;
      detail = d;
    });
  }

  void _next() => _show(ScanState.ready, 'Ready to Scan', "Hold your phone near the pigeon's tag.");

  @override
  Widget build(BuildContext context) {
    final (color, icon) = switch (state) {
      ScanState.ready => (const Color(0xFF8E8E93), Icons.smartphone_outlined),
      ScanState.done => (const Color(0xFF0A84FF), Icons.check_rounded),
      ScanState.error => (const Color(0xFFFF3B30), Icons.close_rounded),
    };
    Widget button(String label, VoidCallback onTap, {bool main = false}) => SizedBox(
          height: 54,
          child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: main ? const Color(0xFF0A84FF) : const Color(0xFFD1D1D6),
              foregroundColor: main ? Colors.white : Colors.black,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            ),
            onPressed: onTap,
            child: Text(label),
          ),
        );
    return SafeArea(
      child: Container(
        margin: const EdgeInsets.all(12),
        padding: const EdgeInsets.fromLTRB(22, 26, 22, 22),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(30)),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 28, color: Color(0xFF8E8E93), fontWeight: FontWeight.w500)),
          const SizedBox(height: 18),
          Center(
            child: Container(
              width: 124,
              height: 124,
              decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: color, width: 3)),
              child: Icon(icon, size: state == ScanState.ready ? 70 : 64, color: color),
            ),
          ),
          const SizedBox(height: 18),
          Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 17, color: Colors.black)),
          if (detail.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(detail, textAlign: TextAlign.center, style: const TextStyle(color: AvColors.muted))),
          const SizedBox(height: 24),
          if (state == ScanState.ready)
            button('Cancel', () => Navigator.pop(context))
          else ...[
            button('Scan next', _next, main: true),
            const SizedBox(height: 10),
            button('Done', () => Navigator.pop(context)),
          ],
        ]),
      ),
    );
  }
}

/// The receipt when one scan reached several clubs: the same arrival time, and
/// for each club ✓ clocked (flying time, speed), – already clocked, ✗ why not.
class _ManyReceipt extends StatelessWidget {
  const _ManyReceipt({required this.d, required this.results});
  final Map<String, dynamic> d;
  final List<Map> results;

  @override
  Widget build(BuildContext context) {
    final accepted = d['status'] == 'accepted';
    final clubs = results.where((r) => r['status'] == (accepted ? 'accepted' : 'duplicate')).length;
    Widget section(Map r) {
      final (mark, color) = switch (r['status']) {
        'accepted' => ('✓', AvColors.ok),
        'duplicate' => ('–', AvColors.muted),
        _ => ('✗', AvColors.bad),
      };
      final detail = switch (r['status']) {
        'accepted' => ['Flying ${flightTime(r['flight_seconds'])}', if (r['speed_m_per_min'] != null) '${speed(r['speed_m_per_min'])} m/min'].join(' · '),
        'duplicate' => 'Already clocked at ${phTime(r['received_at_utc'])}',
        _ => '${r['message'] ?? 'Not clocked.'}',
      };
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 22, child: Text(mark, style: TextStyle(fontWeight: FontWeight.w800, color: color))),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${r['club_name'] ?? ''} · ${r['race'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w700)),
              Text(detail, style: const TextStyle(color: AvColors.muted, fontSize: 13)),
            ]),
          ),
        ]),
      );
    }

    return AlertDialog(
      title: Text('${accepted ? 'Pigeon clocked' : 'Already clocked'}${clubs > 1 ? ' · $clubs clubs' : ''}'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('${d['pigeon_ring'] ?? ''} · ${phTime(d['received_at_utc'])}', style: const TextStyle(fontWeight: FontWeight.w700)),
          Text(accepted ? 'Same arrival time in every club. Provisional until each club verifies it.' : 'This pigeon already had its receipts.',
              style: const TextStyle(color: AvColors.muted, fontSize: 13)),
          const Divider(),
          for (final r in results) section(r),
        ]),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
    );
  }
}
