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
          final next = _load();
          setState(() => _rows = next);
          await next;
        },
        child: FutureBuilder<List<_Row>>(
          future: _rows,
          builder: (context, snap) {
            final children = <Widget>[AvHeader(title: 'Clocking history', club: widget.club, pigeon: 'pigeon-side')];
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
