import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'look.dart';
import 'main.dart';
import 'data.dart';
import 'social.dart';

/// Signalements éphémères (48 h) : boue, verglas, arbre tombé, chasse…
const _kinds = <(String, String)>[
  ('🟤', 'Boue'),
  ('🧊', 'Verglas'),
  ('🌳', 'Arbre tombé'),
  ('🦌', 'Chasse en cours'),
  ('🚧', 'Chemin coupé'),
  ('⚠️', 'Autre'),
];

String _ago(DateTime d) {
  final m = DateTime.now().difference(d).inMinutes;
  if (m < 60) return 'il y a ${m < 1 ? 1 : m} min';
  if (m < 60 * 24) return 'il y a ${m ~/ 60} h';
  return 'il y a ${m ~/ (60 * 24)} j';
}

class AlertsPage extends StatefulWidget {
  const AlertsPage({super.key});
  @override
  State<AlertsPage> createState() => _AlertsPageState();
}

class _AlertsPageState extends State<AlertsPage> {
  List<Map<String, dynamic>>? rows;
  bool missing = false;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final r = await sb.from('hazards').select().gt('expires_at', DateTime.now().toUtc().toIso8601String()).order('created_at', ascending: false);
      if (mounted) setState(() => rows = [for (final x in r) Map<String, dynamic>.from(x)]);
    } catch (_) {
      if (mounted) setState(() => missing = true);
    }
  }

  Future<void> report() async {
    final note = TextEditingController();
    String kind = _kinds.first.$2;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('Signaler quelque chose'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 8, runSpacing: 4, children: [
              for (final k in _kinds) ChoiceChip(label: Text('${k.$1} ${k.$2}'), selected: kind == k.$2, onSelected: (_) => set(() => kind = k.$2)),
            ]),
            const SizedBox(height: 10),
            TextField(controller: note, decoration: const InputDecoration(labelText: 'Précision (facultatif)')),
            const SizedBox(height: 8),
            const Text('Placé à ta position actuelle, visible 48 h par les coureurs du village.', style: TextStyle(fontSize: 12, color: kMuted)),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Signaler')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    setState(() => busy = true);
    try {
      final p = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 10)));
      await sb.from('hazards').insert({'kind': kind, 'note': note.text.trim().isEmpty ? null : note.text.trim(), 'lat': p.latitude, 'lon': p.longitude});
      await load();
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Signalement impossible : active la localisation.')));
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final l = rows;
    return Scaffold(
      appBar: AppBar(title: const Text('Signalements', style: TextStyle(fontWeight: FontWeight.w700))),
      floatingActionButton: missing ? null : FloatingActionButton.extended(onPressed: busy ? null : report, backgroundColor: kOrange, foregroundColor: Colors.white, icon: const Icon(Icons.add_alert), label: const Text('Signaler')),
      body: missing
          ? const Center(child: Padding(padding: EdgeInsets.all(30), child: Text('Les signalements ne sont pas encore activés.', textAlign: TextAlign.center, style: TextStyle(color: kMuted))))
          : l == null
              ? const Center(child: CircularProgressIndicator())
              : RefreshIndicator(
                  onRefresh: load,
                  child: ListView(padding: const EdgeInsets.all(16), children: [
                    if (l.isEmpty) const Padding(padding: EdgeInsets.all(30), child: Text('Rien à signaler pour l\u2019instant. Bonne sortie !', textAlign: TextAlign.center, style: TextStyle(color: kMuted))),
                    for (final h in l)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Glass(
                          child: Row(children: [
                            Text(_kinds.firstWhere((k) => k.$2 == h['kind'], orElse: () => _kinds.last).$1, style: const TextStyle(fontSize: 30)),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text('${h['kind']}', style: const TextStyle(fontWeight: FontWeight.w800)),
                                if ((h['note'] ?? '').toString().isNotEmpty) Text('${h['note']}'),
                                Text('${people['${h['user_id']}']?.prenom ?? 'Quelqu\u2019un'} · ${_ago(DateTime.parse('${h['created_at']}').toLocal())}', style: const TextStyle(fontSize: 12, color: kMuted)),
                              ]),
                            ),
                            if (h['user_id'] == me?.id || (me?.admin ?? false))
                              IconButton(
                                tooltip: 'Retirer',
                                icon: const Icon(Icons.close),
                                onPressed: () async {
                                  try {
                                    await sb.from('hazards').delete().eq('id', h['id']);
                                  } catch (_) {}
                                  load();
                                },
                              ),
                          ]),
                        ),
                      ),
                  ]),
                ),
    );
  }
}
