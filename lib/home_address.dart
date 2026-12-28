import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'gpx.dart';
import 'look.dart';
import 'main.dart';
import 'map.dart';
import 'weather.dart' show wLat, wLon;

/// Une adresse trouvée, avec ses coordonnées
class FoundAddress {
  const FoundAddress(this.label, this.at);
  final String label;
  final Pt at;
}

Future<List> _features(Uri uri) async {
  final c = HttpClient()..connectionTimeout = const Duration(seconds: 6);
  try {
    final rq = await c.getUrl(uri);
    rq.headers.set('User-Agent', 'Porcerun/1.0 (fr.raphael.runapp)');
    final rs = await rq.close().timeout(const Duration(seconds: 8));
    if (rs.statusCode != 200) throw HttpException('${rs.statusCode}');
    final j = jsonDecode(await rs.transform(utf8.decoder).join().timeout(const Duration(seconds: 8))) as Map<String, dynamic>;
    return j['features'] as List? ?? const [];
  } finally {
    c.close(force: true);
  }
}

Pt? _at(Map f) {
  final c = (f['geometry'] as Map?)?['coordinates'] as List?;
  if (c == null || c.length < 2) return null;
  return Pt((c[1] as num).toDouble(), (c[0] as num).toDouble());
}

/// France : Base Adresse Nationale (numéros de rue). Ailleurs (Allemagne…) : OpenStreetMap.
/// Lève une erreur si aucun des deux services ne répond.
Future<List<FoundAddress>> searchAddress(String q) async {
  final out = <FoundAddress>[];
  var franceOk = false, osmOk = false;
  Future<List> safe(Uri u, void Function() ok) async {
    try {
      final l = await _features(u);
      ok();
      return l;
    } catch (_) {
      return const [];
    }
  }

  final r = await Future.wait([
    safe(Uri.https('data.geopf.fr', '/geocodage/search', {'q': q, 'limit': '5', 'autocomplete': '1', 'lat': '$wLat', 'lon': '$wLon'}), () => franceOk = true),
    safe(Uri.https('photon.komoot.io', '/api/', {'q': q, 'limit': '6', 'lang': 'fr', 'lat': '$wLat', 'lon': '$wLon'}), () => osmOk = true),
  ]);
  if (!franceOk && !osmOk) throw const SocketException('adresses');
  void add(String label, Pt? at) {
    if (label.isEmpty || at == null || out.any((x) => x.label == label)) return;
    out.add(FoundAddress(label, at));
  }

  for (final f in r[0]) {
    final p = (f as Map)['properties'] as Map? ?? {};
    if (((p['score'] as num?) ?? 0) < .4) continue;
    add('${p['label'] ?? ''}', _at(f));
  }
  for (final f in r[1]) {
    final p = (f as Map)['properties'] as Map? ?? {};
    if (franceOk && p['countrycode'] == 'FR') continue;
    final hn = p['housenumber'], street = p['street'], name = p['name'];
    final city = p['city'] ?? p['town'] ?? p['village'] ?? p['locality'];
    add([
      if (name != null && name != street) '$name',
      if (street != null) hn != null ? '$street $hn' : '$street',
      if (city != null && city != name) '$city',
    ].join(', '), _at(f));
  }
  return out;
}

/// Écran « Mon adresse » : on tape, on choisit, on vérifie sur la carte, on enregistre
class HomeAddressPage extends StatefulWidget {
  const HomeAddressPage({super.key, this.current, this.currentAt});
  final String? current;
  final Pt? currentAt;
  @override
  State<HomeAddressPage> createState() => _HomeAddressPageState();
}

class _HomeAddressPageState extends State<HomeAddressPage> {
  late final ctrl = TextEditingController(text: widget.current ?? '');
  Timer? deb;
  int req = 0;
  bool busy = false;
  String msg = '';
  List<FoundAddress> found = [];
  FoundAddress? pick;

  void changed(String v) {
    deb?.cancel();
    req++;
    setState(() {
      pick = null;
      msg = '';
      busy = false;
      if (v.trim().length < 4) found = [];
    });
    if (v.trim().length < 4) return;
    deb = Timer(const Duration(milliseconds: 400), () => search(v.trim()));
  }

  Future<void> search(String q) async {
    final my = ++req;
    setState(() => busy = true);
    try {
      final l = await searchAddress(q);
      if (!mounted || my != req) return;
      setState(() {
        busy = false;
        found = l;
        msg = l.isEmpty ? 'Adresse introuvable. Essaie avec le numéro, la rue et le village.' : '';
      });
    } catch (_) {
      if (!mounted || my != req) return;
      setState(() {
        busy = false;
        found = [];
        msg = 'La recherche ne répond pas. Vérifie ta connexion et réessaie.';
      });
    }
  }

  void choose(FoundAddress a) {
    deb?.cancel();
    req++;
    FocusScope.of(context).unfocus();
    setState(() {
      pick = a;
      found = [];
      busy = false;
      ctrl.text = a.label;
    });
  }

  @override
  void dispose() {
    deb?.cancel();
    ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final at = pick?.at ?? (found.isEmpty && ctrl.text == (widget.current ?? '') ? widget.currentAt : null);
    return Scaffold(
      appBar: AppBar(title: const Text('Mon adresse', style: TextStyle(fontWeight: FontWeight.w700))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        TextField(
          controller: ctrl,
          autofocus: widget.currentAt == null,
          onChanged: changed,
          textCapitalization: TextCapitalization.sentences,
          autocorrect: false,
          style: const TextStyle(fontSize: 17),
          decoration: InputDecoration(
            prefixIcon: Icon(Icons.home, color: kYellow),
            hintText: 'Numéro, rue, village',
            suffixIcon: ctrl.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Effacer',
                    icon: const Icon(Icons.close),
                    onPressed: () {
                      ctrl.clear();
                      changed('');
                    }),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
          ),
        ),
        if (busy) const Padding(padding: EdgeInsets.only(top: 10), child: LinearProgressIndicator()),
        if (msg.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(4, 12, 4, 0), child: Text(msg, style: const TextStyle(color: kMuted, fontSize: 15, height: 1.3))),
        if (found.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Glass(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(children: [
                for (final a in found)
                  ListTile(
                    tileColor: Colors.transparent,
                    leading: Icon(Icons.place, color: kYellow),
                    title: Text(a.label, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                    onTap: () => choose(a),
                  ),
              ]),
            ),
          ),
        if (at != null) ...[
          const SizedBox(height: 14),
          ClipRRect(borderRadius: BorderRadius.circular(20), child: SatMap(key: ValueKey('${at.lat},${at.lon}'), height: 260, start: at)),
        ],
        if (pick != null) ...[
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 15)),
              onPressed: () => Navigator.pop(context, pick),
              icon: const Icon(Icons.check),
              label: const Text('Enregistrer cette adresse', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            ),
          ),
        ],
        const Padding(
          padding: EdgeInsets.fromLTRB(4, 14, 4, 0),
          child: Text('Enregistrée seulement sur ce téléphone : les autres coureurs ne la voient pas. La recherche d’adresse et le calcul des boucles passent par des services de cartes en ligne.', style: TextStyle(color: kMuted, fontSize: 13, height: 1.35)),
        ),
      ]),
    );
  }
}
