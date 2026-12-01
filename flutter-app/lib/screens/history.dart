// History: every clocking receipt of this member, newest first.
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets/common.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key, required this.profile, this.club});
  final Profile profile;
  final String? club;

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _Row {
  _Row(this.clock, this.entry, this.race);
  final Map<String, dynamic> clock;
  final Map<String, dynamic>? entry, race;
}

class _HistoryScreenState extends State<HistoryScreen> {
  late Future<List<_Row>> _rows = _load();
  late Future<List<Map<String, dynamic>>> _log = Api.stickerLog();
  bool _stickers = false;

  Future<List<_Row>> _load() async {
    final ids = await Api.myMemberIds(widget.profile);
    final entries = await Api.entries(ids);
    final clocks = await Api.clocks(entries.map((e) => (e['id'] as num).toInt()).toList());
    final races = await Api.racesByIds(entries.map((e) => (e['race_id'] as num).toInt()).toSet().toList());
    return [
      for (final c in clocks)
        () {
          final entry = entries.where((e) => e['id'] == c['race_entry_id']).firstOrNull;
          return _Row(c, entry, races.where((r) => r['id'] == entry?['race_id']).firstOrNull);
        }(),
    ];
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
        onRefresh: () async {
          final next = _load(), log = Api.stickerLog();
          setState(() {
            _rows = next;
            _log = log;
          });
          await Future.wait([next, log]);
        },
        child: _stickers ? _stickerLog() : FutureBuilder<List<_Row>>(
          future: _rows,
          builder: (context, snap) {
            final children = <Widget>[AvHeader(title: 'Clocking history', club: widget.club, pigeon: 'pigeon-side'), _tabs()];
            if (snap.connectionState != ConnectionState.done) {
              children.add(const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())));
            } else if (snap.hasError) {
              children.add(Padding(padding: const EdgeInsets.all(18), child: Note(errorText(snap.error!), kind: NoteKind.bad)));
            } else if (snap.data!.isEmpty) {
              children.add(const Padding(padding: EdgeInsets.all(18), child: Note('No clocking receipts yet. Clock a pigeon and it shows here.')));
            } else {
              children.add(Padding(
                padding: const EdgeInsets.fromLTRB(18, 18, 18, 8),
                child: Text('${snap.data!.length} receipt${snap.data!.length == 1 ? '' : 's'}', style: const TextStyle(color: AvColors.muted, fontWeight: FontWeight.w700)),
              ));
              for (final r in snap.data!) {
                children.add(Padding(padding: const EdgeInsets.fromLTRB(18, 0, 18, 10), child: _card(r)));
              }
            }
            return ListView(padding: EdgeInsets.zero, children: children);
          },
        ),
      );

  Widget _tabs() => Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 0),
        child: SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('Receipts'), icon: Icon(Icons.receipt_long_outlined)),
            ButtonSegment(value: true, label: Text('Clock log'), icon: Icon(Icons.list_alt)),
          ],
          selected: {_stickers},
          onSelectionChanged: (v) => setState(() => _stickers = v.first),
        ),
      );

  /// Every sticker code sent and NFC tag tapped, clocked or not: code, time, result and reason.
  Widget _stickerLog() => FutureBuilder<List<Map<String, dynamic>>>(
        future: _log,
        builder: (context, snap) {
          final children = <Widget>[AvHeader(title: 'Clocking history', club: widget.club, pigeon: 'pigeon-side'), _tabs()];
          if (snap.connectionState != ConnectionState.done) {
            children.add(const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())));
          } else if (snap.hasError) {
            children.add(Padding(padding: const EdgeInsets.all(18), child: Note(errorText(snap.error!), kind: NoteKind.bad)));
          } else if (snap.data!.isEmpty) {
            children.add(const Padding(padding: EdgeInsets.all(18), child: Note('Nothing sent yet. Every sticker code you send and NFC tag you tap shows here, clocked or not.')));
          } else {
            children.add(const SizedBox(height: 8));
            for (final row in snap.data!) {
              children.add(Padding(padding: const EdgeInsets.fromLTRB(18, 0, 18, 10), child: StickerLogCard(row)));
            }
          }
          return ListView(padding: EdgeInsets.zero, children: children);
        },
      );

  Widget _card(_Row r) {
    final verified = r.clock['verification'] == 'verified';
    final source = '${r.clock['source'] ?? ''}'.contains('nfc') ? 'Eclock' : 'Sticker';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text('${r.clock['pigeon_ring'] ?? r.entry?['pigeon_ring'] ?? '—'}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800))),
            Pill(verified ? '✓ Verified' : 'Provisional', kind: verified ? NoteKind.ok : NoteKind.info),
          ]),
          const SizedBox(height: 4),
          Text('${r.race?['name'] ?? 'Race'} · ${r.race?['release_location'] ?? ''}', style: const TextStyle(color: AvColors.muted)),
          const SizedBox(height: 6),
          Row(children: [
            const Icon(Icons.schedule, size: 16, color: AvColors.muted),
            const SizedBox(width: 4),
            Expanded(child: Text(phDateTime(r.clock['received_at_utc']), style: const TextStyle(fontWeight: FontWeight.w700))),
            Text(source, style: const TextStyle(color: AvColors.muted, fontSize: 13)),
          ]),
        ]),
      ),
    );
  }
}

/// One sticker code sent or NFC tag tapped: the code or tag ID, the result, the
/// time, race and ring, and why it was not clocked.
class StickerLogCard extends StatelessWidget {
  const StickerLogCard(this.row, {super.key});
  final Map<String, dynamic> row;

  @override
  Widget build(BuildContext context) {
    final status = row['status'];
    final (text, kind) = switch (status) {
      'accepted' => ('✓ Clocked', NoteKind.ok),
      'duplicate' => ('Already clocked', NoteKind.info),
      'locked' => ('✗ Paused', NoteKind.bad),
      _ => ('✗ Not clocked', NoteKind.bad),
    };
    final refused = status == 'rejected' || status == 'locked';
    final raceRing = [row['race_name'], row['pigeon_ring']].where((v) => v != null && '$v'.isNotEmpty).join(' · ');
    final nfc = row['method'] == 'nfc';
    final raw = '${row['code'] ?? ''}';
    final code = nfc && RegExp(r'^[0-9A-F]+$').hasMatch(raw) ? formatNfcUid(raw) : raw;
    return Card(
      color: refused ? const Color(0xFFFFF7F7) : null,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text('${switch (row['method']) { 'nfc' => 'NFC TAG', 'telegram' => 'TELEGRAM', 'messenger' => 'MESSENGER', _ => 'STICKER' }}  ', style: const TextStyle(color: AvColors.muted, fontSize: 11, fontWeight: FontWeight.w800)),
            Expanded(
              child: Text(code, style: const TextStyle(fontFamily: 'monospace', fontSize: 17, fontWeight: FontWeight.w800, letterSpacing: 1)),
            ),
            Pill(text, kind: kind),
          ]),
          const SizedBox(height: 4),
          Text(phDateTime(row['created_at']), style: const TextStyle(fontWeight: FontWeight.w700)),
          if (raceRing.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(raceRing, style: const TextStyle(color: AvColors.muted))),
          if (refused && row['message'] != null)
            Padding(padding: const EdgeInsets.only(top: 6), child: Text('${row['message']}', style: const TextStyle(color: AvColors.bad, fontSize: 13))),
        ]),
      ),
    );
  }
}
