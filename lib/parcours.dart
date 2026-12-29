import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show FileOptions;
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'look.dart';
import 'package:geolocator/geolocator.dart';
import 'data.dart';
import 'gpx.dart';
import 'main.dart';
import 'map.dart';
import 'social.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'weather.dart' show wLat, wLon;
import 'draw.dart';
import 'boucles.dart';
import 'route_preview.dart';
import 'prefs.dart';
import 'privacy.dart';

// ---------------------------------------------------------------------------
// Parcours du village : parcours enregistrés et partagés entre coureurs
// ---------------------------------------------------------------------------

class Parcours {
  Parcours(this.id, this.name, this.km, this.pts, this.by, {this.elev, this.photo, this.surface});
  String? surface;
  final int? elev;
  final String? photo;
  final int id;
  final String name;
  final double km;
  final List<Pt> pts;
  final String? by;
}

/// Avis des coureurs : note moyenne (1-5), difficulté moyenne (1 facile, 2 moyen, 3 difficile), nombre d'avis
final parcoursVotes = <int, (double, double, int)>{};
const kDiff = ['Facile', 'Moyen', 'Difficile'];
String voteLabel(int id) {
  final v = parcoursVotes[id];
  if (v == null) return '';
  return ' · ★ ${v.$1.toStringAsFixed(1).replaceAll('.', ',')} · ${kDiff[(v.$2.round() - 1).clamp(0, 2)]}';
}

Future<void> loadVotes() async {
  try {
    final rows = await sb.from('parcours_votes').select('parcours_id,stars,difficulty');
    final acc = <int, List<int>>{};
    for (final r in rows) {
      final l = acc.putIfAbsent((r['parcours_id'] as num).toInt(), () => [0, 0, 0]);
      l[0] += (r['stars'] as num).toInt();
      l[1] += (r['difficulty'] as num).toInt();
      l[2]++;
    }
    parcoursVotes
      ..clear()
      ..addAll({for (final e in acc.entries) e.key: (e.value[0] / e.value[2], e.value[1] / e.value[2], e.value[2])});
  } catch (_) {}
}

/// Allure moyenne (s/km) de mes 10 dernières sorties, pour estimer le temps d'un parcours
double? myPace;
Future<void> loadMyPace() async {
  try {
    final r = await sb.from('activities').select('km,seconds,sport').eq('user_id', sb.auth.currentUser!.id).order('created_at', ascending: false).limit(10);
    var k = 0.0, s = 0;
    for (final x in r) {
      if (x['sport'] == 'marche') continue;
      k += (x['km'] as num?)?.toDouble() ?? 0;
      s += (x['seconds'] as num?)?.toInt() ?? 0;
    }
    if (k > 1) myPace = s / k;
  } catch (_) {}
}

String estimate(double km) {
  final p = myPace;
  if (p == null) return '';
  String f(double sec) {
    final m = (sec / 60).round();
    return m >= 60 ? '${m ~/ 60}h${(m % 60).toString().padLeft(2, '0')}' : '$m';
  }
  return '⏱ ${f(km * p * .95)}–${f(km * p * 1.08)}${km * p * 1.08 < 3600 ? ' min' : ''}';
}

/// Répartition du sol (OpenStreetMap) : on échantillonne le tracé et on cherche le chemin le plus proche
Future<String?> computeSurface(List<Pt> pts) async {
  if (pts.length < 2) return null;
  var s = pts.first.lat, n = s, w = pts.first.lon, e = w;
  for (final p in pts) {
    s = math.min(s, p.lat); n = math.max(n, p.lat); w = math.min(w, p.lon); e = math.max(e, p.lon);
  }
  try {
    final q = '[out:json][timeout:25];way[highway]($s,$w,$n,$e);out tags geom;';
    final c = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    final rq = await c.postUrl(Uri.parse('https://overpass-api.de/api/interpreter'));
    rq.headers.set('User-Agent', 'Porcerun/1.0 (fr.raphael.runapp)'); // sans nom d'appli, le serveur refuse (406)
    rq.headers.contentType = ContentType('application', 'x-www-form-urlencoded', charset: 'utf-8');
    rq.write('data=${Uri.encodeQueryComponent(q)}');
    final j = jsonDecode(await (await rq.close()).transform(utf8.decoder).join()) as Map<String, dynamic>;
    c.close();
    final ways = [for (final x in (j['elements'] as List? ?? [])) x as Map];
    final cnt = <String, int>{};
    final step = math.max(1, pts.length ~/ 60);
    for (var i = 0; i < pts.length; i += step) {
      final p = pts[i];
      Map? best;
      var bd = 40.0;
      for (final wy in ways) {
        for (final g in (wy['geometry'] as List? ?? [])) {
          final d = Geolocator.distanceBetween(p.lat, p.lon, (g['lat'] as num).toDouble(), (g['lon'] as num).toDouble());
          if (d < bd) { bd = d; best = wy; }
        }
      }
      final t = (best?['tags'] as Map?) ?? {};
      final hw = '${t['highway'] ?? ''}', sf = '${t['surface'] ?? ''}';
      final k = ['asphalt', 'concrete', 'paved', 'paving_stones', 'sett'].contains(sf) || (sf.isEmpty && ['residential', 'tertiary', 'secondary', 'primary', 'unclassified', 'service', 'living_street', 'cycleway', 'footway'].contains(hw))
          ? '🛣️ bitume'
          : ['gravel', 'fine_gravel', 'compacted'].contains(sf) ? '🪨 gravier' : (hw == 'path' || ['dirt', 'earth', 'ground', 'mud'].contains(sf)) ? '🌲 sentier' : hw == 'track' ? '🌾 chemin' : '🌲 sentier';
      cnt[k] = (cnt[k] ?? 0) + 1;
    }
    final tot = cnt.values.fold<int>(0, (a, b) => a + b);
    if (tot == 0) return null;
    final l = cnt.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return [for (final x in l) if (x.value * 100 ~/ tot >= 3) '${x.key} ${(x.value * 100 / tot).round()} %'].join(' · ');
  } catch (_) {
    return null;
  }
}

Future<List<Parcours>> loadParcours() async {
  loadVotes();
  if (myPace == null) loadMyPace();
  try {
    final rows = await sb.from('parcours').select().order('created_at', ascending: false);
    return [
      for (final r in rows)
        Parcours(
          (r['id'] as num).toInt(),
          '${r['name']}',
          ((r['km'] ?? 0) as num).toDouble(),
          [for (final p in (r['points'] as List? ?? [])) Pt(((p as List)[0] as num).toDouble(), (p[1] as num).toDouble())],
          r['created_by'] as String?,
          elev: (r['elev'] as num?)?.toInt(),
          photo: r['photo'] as String?,
          surface: r['surface'] as String?,
        ),
    ];
  } catch (_) {
    return [];
  }
}

// Garde un point tous les ~12 m pour alléger
List<Pt> simplify(List<Pt> pts) {
  if (pts.length < 3) return pts;
  final out = <Pt>[pts.first];
  for (final p in pts.skip(1)) {
    final l = out.last;
    if (Geolocator.distanceBetween(l.lat, l.lon, p.lat, p.lon) >= 12) out.add(p);
  }
  if (out.last != pts.last) out.add(pts.last);
  return out;
}

Future<String?> saveParcours(String name, double km, List<Pt> pts, {int? elev, String? photo}) async {
  final extra = {if (elev != null) 'elev': elev, if (photo != null) 'photo': photo};
  try {
    await sb.from('parcours').insert({
      ...extra,
      'name': name,
      'km': double.parse(km.toStringAsFixed(2)),
      'points': [for (final p in simplify(pts)) [double.parse(p.lat.toStringAsFixed(6)), double.parse(p.lon.toStringAsFixed(6))]],
    });
    return null;
  } catch (_) {
    if (extra.isEmpty) return 'erreur';
    try {
    await sb.from('parcours').insert({
      'name': name,
      'km': double.parse(km.toStringAsFixed(2)),
      'points': [for (final p in simplify(pts)) [double.parse(p.lat.toStringAsFixed(6)), double.parse(p.lon.toStringAsFixed(6))]],
    });
    return null;
    } catch (e) {
      return '$e';
    }
  }
}

double _nearestM(List<Pt> pts, double lat, double lon) {
  var best = double.infinity;
  for (final p in pts) {
    final d = Geolocator.distanceBetween(lat, lon, p.lat, p.lon);
    if (d < best) best = d;
  }
  return best;
}

String fmtDist(double m) => m < 1000 ? '${(m / 10).round() * 10} m' : '${(m / 1000).toStringAsFixed(1).replaceAll('.', ',')} km';

// Itinéraire à pied entre deux points (rues et chemins OpenStreetMap)
Future<List<Pt>> footPath(Pt a, Pt b) async {
  try {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    final r = await client.getUrl(Uri.parse('https://routing.openstreetmap.de/routed-foot/route/v1/driving/${a.lon},${a.lat};${b.lon},${b.lat}?overview=full&geometries=geojson'));
    r.headers.set('User-Agent', 'Porcerun/1.0 (fr.raphael.runapp)');
    final res = await r.close().timeout(const Duration(seconds: 10));
    final j = jsonDecode(await res.transform(utf8.decoder).join()) as Map<String, dynamic>;
    client.close();
    final c = (((j['routes'] as List).first as Map)['geometry'] as Map)['coordinates'] as List;
    return [for (final x in c) Pt(((x as List)[1] as num).toDouble(), (x[0] as num).toDouble())];
  } catch (_) {
    return [a, b];
  }
}

// Construit le trajet complet depuis ma position : approche + boucle (+ retour)
Future<List<Pt>> routeFromHere(List<Pt> pts, Pt me, {bool back = false}) async {
  if (pts.length < 2) return pts;
  var idx = 0;
  var best = double.infinity;
  for (var i = 0; i < pts.length; i++) {
    final d = Geolocator.distanceBetween(me.lat, me.lon, pts[i].lat, pts[i].lon);
    if (d < best) {
      best = d;
      idx = i;
    }
  }
  final first = pts.first, lastP = pts.last;
  final loop = Geolocator.distanceBetween(first.lat, first.lon, lastP.lat, lastP.lon) < 150;
  // boucle : on la parcourt depuis le point le plus proche ; aller simple : depuis le début
  final body = loop ? [...pts.sublist(idx), ...pts.sublist(0, idx + 1)] : pts;
  final out = <Pt>[];
  if (Geolocator.distanceBetween(me.lat, me.lon, body.first.lat, body.first.lon) > 40) {
    out.addAll(await footPath(me, body.first));
  }
  out.addAll(body);
  if (back && Geolocator.distanceBetween(me.lat, me.lon, body.last.lat, body.last.lon) > 40) {
    out.addAll(await footPath(body.last, me));
  }
  return out;
}

class ParcoursPage extends StatefulWidget {
  const ParcoursPage({super.key});
  @override
  State<ParcoursPage> createState() => _ParcoursPageState();
}

class _ParcoursPageState extends State<ParcoursPage> {
  List<Parcours>? list;
  double lat = wLat, lon = wLon;
  String q = '';
  int dist = 0; // 0 tous, 1 <5, 2 5-7, 3 7-10, 4 >10
  int diff = 0; // 0 tous, 1 facile, 2 moyen, 3 difficile
  int sort = 0; // 0 plus près, 1 plus court, 2 plus long
  bool carte = false;
  static const _cols = [Color(0xFFFF5A1F), Color(0xFF2F7FD4), Color(0xFF3B9B4A), Color(0xFF9B4AD4), Color(0xFFD42F6B), Color(0xFF14A3A3)];

  List<Parcours> filtered(List<Parcours> l) {
    final t = q.trim().toLowerCase();
    final r = l.where((p) {
      if (t.isNotEmpty && !p.name.toLowerCase().contains(t) && !(people[p.by]?.full.toLowerCase().contains(t) ?? false)) return false;
      if (dist == 1 && p.km >= 5) return false;
      if (dist == 2 && (p.km < 5 || p.km > 7)) return false;
      if (dist == 3 && (p.km < 7 || p.km > 10)) return false;
      if (dist == 4 && p.km <= 10) return false;
      if (diff > 0 && ((parcoursVotes[p.id]?.$2.round() ?? 0) != diff)) return false;
      return true;
    }).toList();
    if (sort == 1) r.sort((a, b) => a.km.compareTo(b.km));
    if (sort == 2) r.sort((a, b) => b.km.compareTo(a.km));
    return r;
  }

  Future<void> importGpx() async {
    try {
      final res = await FilePicker.platform.pickFiles(type: FileType.any, withData: true);
      final b = res?.files.single.bytes;
      if (b == null) return;
      final xml = utf8.decode(b, allowMalformed: true);
      final pts = parseGpx(xml);
      if (pts.length < 2) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Ce fichier ne contient pas de tracé GPX.')));
        return;
      }
      if (!mounted) return;
      await askSaveParcours(context, lengthKm(pts), pts, elev: gpxElev(xml));
      load();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Import impossible : $e')));
    }
  }

  Widget chip(String t, bool on, VoidCallback f) => Padding(
        padding: const EdgeInsets.only(right: 6),
        child: ChoiceChip(label: Text(t), selected: on, onSelected: (_) => setState(f)),
      );

  Widget filters() => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        TextField(
          decoration: InputDecoration(hintText: 'Rechercher un parcours ou un coureur', prefixIcon: const Icon(Icons.search), filled: true, fillColor: Colors.white, border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none)),
          onChanged: (v) => setState(() => q = v),
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [
          chip('Tous', dist == 0, () => dist = 0),
          chip('< 5 km', dist == 1, () => dist = 1),
          chip('5 à 7 km', dist == 2, () => dist = 2),
          chip('7 à 10 km', dist == 3, () => dist = 3),
          chip('> 10 km', dist == 4, () => dist = 4),
        ])),
        SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [
          chip('Toute difficulté', diff == 0, () => diff = 0),
          chip('🟢 Facile', diff == 1, () => diff = 1),
          chip('🟠 Moyen', diff == 2, () => diff = 2),
          chip('🔴 Difficile', diff == 3, () => diff = 3),
          const SizedBox(width: 10),
          chip('Plus près', sort == 0, () => sort = 0),
          chip('Plus court', sort == 1, () => sort = 1),
          chip('Plus long', sort == 2, () => sort = 2),
        ])),
        const SizedBox(height: 10),
      ]);

  Widget mapAll(List<Parcours> l) => ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: SizedBox(
          height: 460,
          child: FlutterMap(
            options: MapOptions(initialCenter: LatLng(lat, lon), initialZoom: 13),
            children: [
              TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', userAgentPackageName: 'fr.raphael.runapp'),
              PolylineLayer(polylines: [
                for (var i = 0; i < l.length; i++)
                  Polyline(points: [for (final p in l[i].pts) LatLng(p.lat, p.lon)], color: _cols[i % _cols.length], strokeWidth: 4),
              ]),
              MarkerLayer(markers: [
                for (var i = 0; i < l.length; i++)
                  if (l[i].pts.isNotEmpty)
                    Marker(
                      point: LatLng(l[i].pts.first.lat, l[i].pts.first.lon),
                      width: 120,
                      height: 34,
                      child: GestureDetector(
                        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ParcoursDetail(p: l[i]))),
                        child: Container(
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: _cols[i % _cols.length], borderRadius: BorderRadius.circular(999), boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 4)]),
                          child: Text('${l[i].name} · ${l[i].km.toStringAsFixed(1).replaceAll('.', ',')} km', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
                        ),
                      ),
                    ),
              ]),
            ],
          ),
        ),
      );

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final p = await Geolocator.getLastKnownPosition();
      if (p != null) {
        lat = p.latitude;
        lon = p.longitude;
      }
    } catch (_) {}
    final l = await loadParcours();
    l.sort((a, b) => _nearestM(a.pts, lat, lon).compareTo(_nearestM(b.pts, lat, lon)));
    if (mounted) setState(() => list = l);
  }

  @override
  Widget build(BuildContext context) {
    final l = list;
    return Scaffold(
      appBar: AppBar(title: const Text('Parcours du village', style: TextStyle(fontWeight: FontWeight.w700)), actions: [
        IconButton(tooltip: 'Créer mon parcours automatiquement', icon: const Icon(Icons.auto_awesome), onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const BouclesPage()))),
        IconButton(tooltip: 'Tracer un parcours', icon: const Icon(Icons.draw_outlined), onPressed: () async {
          await Navigator.push(context, MaterialPageRoute(builder: (_) => const DrawRoutePage()));
          load();
        }),
        IconButton(tooltip: 'Importer un GPX', icon: const Icon(Icons.upload_file), onPressed: importGpx),
        IconButton(tooltip: carte ? 'Liste' : 'Tous sur la carte', icon: Icon(carte ? Icons.view_list : Icons.map), onPressed: () => setState(() => carte = !carte)),
      ]),
      body: l == null
          ? const Center(child: CircularProgressIndicator())
          : l.isEmpty
              ? const Center(child: Padding(padding: EdgeInsets.all(30), child: Text('Aucun parcours pour l’instant.\nFais une sortie en solo, puis touche « Enregistrer ce parcours » à la fin !', textAlign: TextAlign.center, style: TextStyle(color: kMuted))))
              : RefreshIndicator(
                  onRefresh: load,
                  child: ListView(padding: const EdgeInsets.all(16), children: [
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const BouclesPage())),
                          child: Ink(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                            decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), gradient: const LinearGradient(colors: [Color(0xFFEC6A33), Color(0xFFF59A4A)])),
                            child: const Row(children: [
                              Icon(Icons.auto_awesome, color: Colors.white),
                              SizedBox(width: 12),
                              Expanded(child: Text('Créer mon parcours automatiquement', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15.5))),
                              Icon(Icons.chevron_right, color: Colors.white),
                            ]),
                          ),
                        ),
                      ),
                    ),
                    filters(),
                    if (filtered(l).isEmpty) const Padding(padding: EdgeInsets.all(20), child: Text('Aucun parcours ne correspond.', textAlign: TextAlign.center, style: TextStyle(color: kMuted))),
                    if (carte) mapAll(filtered(l)),
                    if (!carte)
                    for (final p in filtered(l))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Glass(
                          padding: EdgeInsets.zero,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(20),
                            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ParcoursDetail(p: p))),
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              IgnorePointer(child: SatMap(points: p.pts, height: 140)),
                              Padding(
                                padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                                child: Row(children: [
                                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                    Text(p.name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                                    Text('${p.km.toStringAsFixed(1).replaceAll('.', ',')} km${people[p.by]?.prenom != null ? ' · par ${people[p.by]!.prenom}' : ''}${p.elev != null ? ' · ↗ ${p.elev} m' : ''}${voteLabel(p.id)}${estimate(p.km).isEmpty ? '' : '\n${estimate(p.km)} pour toi'}${p.surface != null ? '\n${p.surface}' : ''}', style: const TextStyle(color: kMuted)),
                                  ])),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                    decoration: BoxDecoration(color: const Color(0xFFFFEDE5), borderRadius: BorderRadius.circular(999)),
                                    child: Text('à ${fmtDist(_nearestM(p.pts, lat, lon))}', style: const TextStyle(color: Color(0xFFB93C10), fontWeight: FontWeight.w800, fontSize: 12)),
                                  ),
                                ]),
                              ),
                            ]),
                          ),
                        ),
                      ),
                  ]),
                ),
    );
  }
}

class ParcoursDetail extends StatefulWidget {
  const ParcoursDetail({super.key, required this.p});
  final Parcours p;
  @override
  State<ParcoursDetail> createState() => _ParcoursDetailState();
}

class _ParcoursDetailState extends State<ParcoursDetail> {
  bool back = true;
  bool busy = false;
  int stars = 0, diff = 0;
  // profil d'altitude du parcours (échantillonné) : dénivelé +/-, altitude max, montées et descentes
  int? up, down, altMax, nbUp, nbDown;

  Future<void> loadAlt() async {
    try {
      final pts = widget.p.pts;
      if (pts.length < 2) return;
      final step = math.max(1, (pts.length / 90).ceil());
      final sample = [for (var i = 0; i < pts.length; i += step) pts[i]];
      final lat = sample.map((x) => x.lat.toStringAsFixed(5)).join(',');
      final lon = sample.map((x) => x.lon.toStringAsFixed(5)).join(',');
      final c = HttpClient()..connectionTimeout = const Duration(seconds: 8);
      final r = await c.getUrl(Uri.parse('https://api.open-meteo.com/v1/elevation?latitude=$lat&longitude=$lon'));
      final j = jsonDecode(await (await r.close()).transform(utf8.decoder).join()) as Map<String, dynamic>;
      c.close();
      final el = [for (final v in (j['elevation'] as List)) (v as num).toDouble()];
      if (el.length < 2) return;
      var u = 0.0, d = 0.0;
      for (var i = 1; i < el.length; i++) {
        final dd = el[i] - el[i - 1];
        if (dd > 2) u += dd;
        if (dd < -2) d -= dd;
      }
      // montées / descentes : variation continue d'au moins 8 m
      var nu = 0, nd = 0, lo = el.first, hi = el.first, ext = el.first, dir = 0;
      for (final a in el) {
        if (dir == 0) {
          if (a < lo) lo = a;
          if (a > hi) hi = a;
          if (a - lo >= 8) {
            dir = 1;
            ext = a;
          } else if (hi - a >= 8) {
            dir = -1;
            ext = a;
          }
        } else if (dir == 1) {
          if (a > ext) {
            ext = a;
          } else if (ext - a >= 8) {
            nu++;
            dir = -1;
            ext = a;
          }
        } else {
          if (a < ext) {
            ext = a;
          } else if (a - ext >= 8) {
            nd++;
            dir = 1;
            ext = a;
          }
        }
      }
      if (dir == 1) nu++;
      if (dir == -1) nd++;
      if (!mounted) return;
      setState(() {
        up = u.round();
        down = d.round();
        altMax = el.reduce(math.max).round();
        nbUp = nu;
        nbDown = nd;
      });
    } catch (_) {}
  }

  Widget stat(IconData ic, String l, String v) => Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Icon(ic, size: 20, color: kOrange),
        const SizedBox(height: 4),
        Text(l, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: kMuted, fontSize: 12)),
        const SizedBox(height: 2),
        FittedBox(fit: BoxFit.scaleDown, child: Text(v, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800))),
      ]);

  Widget statsGrid(Parcours p) {
    final pace = myPace;
    final lo = pace == null ? null : (p.km * pace * .95 / 60).round(), hi = pace == null ? null : (p.km * pace * 1.08 / 60).round();
    String hm(int m) => m >= 60 ? '${m ~/ 60}h${(m % 60).toString().padLeft(2, '0')}' : '$m min';
    final plus = p.elev ?? up;
    return GridView.count(
      crossAxisCount: 3,
      padding: EdgeInsets.zero,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      childAspectRatio: 1.6,
      children: [
        stat(Icons.straighten, 'Distance', '${p.km.toStringAsFixed(1).replaceAll('.', ',')} km'),
        if (plus != null) stat(Icons.trending_up, 'Dénivelé +', '$plus m'),
        if (down != null) stat(Icons.trending_down, 'Dénivelé −', '$down m'),
        if (lo != null && hi != null) stat(Icons.timer_outlined, 'Durée estimée', lo == hi ? hm(lo) : '${hm(lo)}–${hm(hi)}'),
        if (pace != null) stat(Icons.speed, 'Vitesse estimée', '${(3600 / pace).toStringAsFixed(1).replaceAll('.', ',')} km/h'),
        if (altMax != null) stat(Icons.terrain, 'Altitude max', '$altMax m'),
        if (nbUp != null) stat(Icons.north_east, 'Montées', '$nbUp'),
        if (nbDown != null) stat(Icons.south_east, 'Descentes', '$nbDown'),
      ],
    );
  }

  @override
  void initState() {
    super.initState();
    loadAlt();
    loadVotes().then((_) => mounted ? setState(() {}) : null);
    sb.from('parcours_votes').select().eq('parcours_id', widget.p.id).eq('user_id', me?.id ?? '').maybeSingle().then((r) {
      if (r != null && mounted) setState(() {
        stars = (r['stars'] as num).toInt();
        diff = (r['difficulty'] as num).toInt();
      });
    }).catchError((_) {});
  }

  Future<void> vote() async {
    if (stars == 0 || diff == 0) return;
    try {
      await sb.from('parcours_votes').upsert({'parcours_id': widget.p.id, 'user_id': me!.id, 'stars': stars, 'difficulty': diff}, onConflict: 'parcours_id,user_id');
      await loadVotes();
      if (mounted) {
        setState(() {});
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Merci pour ton avis 👍')));
      }
    } catch (_) {}
  }

  Future<void> go() async {
    setState(() => busy = true);
    var pts = widget.p.pts;
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      final pos = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 12)));
      pts = await routeFromHere(widget.p.pts, Pt(pos.latitude, pos.longitude), back: back);
    } catch (_) {}
    if (!mounted) return;
    setState(() => busy = false);
    final total = lengthKm(pts);
    Navigator.push(context, MaterialPageRoute(builder: (_) => LiveScreen(
          run: Run(id: '', organizer: '', date: DateTime.now(), slot: '', km: total, level: '', ids: <String>{}, joined: true),
          startAt: DateTime.now().add(const Duration(seconds: 5)),
          preset: pts,
          title: widget.p.name,
        )));
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.p;
    return Scaffold(
      appBar: AppBar(title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w700))),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        if (p.photo != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: ClipRRect(borderRadius: BorderRadius.circular(18), child: Image.network(p.photo!, height: 180, width: double.infinity, fit: BoxFit.cover))),
        SizedBox(height: 370, child: RoutePreview(points: p.pts, km: lengthKm(p.pts))),
        const SizedBox(height: 14),
        Text('${p.km.toStringAsFixed(1).replaceAll('.', ',')} km${p.elev != null ? '  ·  ↗ ${p.elev} m' : ''}', style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w800)),
        if (estimate(p.km).isNotEmpty) Text('${estimate(p.km)} estimé pour toi', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        statsGrid(p),
        FutureBuilder<String?>(
          future: p.surface != null ? Future.value(p.surface) : computeSurface(p.pts).then((v) {
            if (v != null) {
              p.surface = v;
              sb.from('parcours').update({'surface': v}).eq('id', p.id).then((_) {}).catchError((_) {});
            }
            return v;
          }),
          builder: (_, s) => Padding(padding: const EdgeInsets.only(top: 4), child: Text(s.data ?? (s.connectionState == ConnectionState.done ? '' : 'Analyse du sol…'), style: const TextStyle(color: kMuted, fontSize: 15))),
        ),
        if (people[p.by] != null) Text('Parcours partagé par ${people[p.by]!.full}', style: const TextStyle(color: kMuted)),
        if (parcoursVotes[p.id] != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('★ ${parcoursVotes[p.id]!.$1.toStringAsFixed(1).replaceAll('.', ',')} / 5 · ${kDiff[(parcoursVotes[p.id]!.$2.round() - 1).clamp(0, 2)]} · ${parcoursVotes[p.id]!.$3} avis', style: TextStyle(color: kYellow, fontWeight: FontWeight.w800, fontSize: 16)),
          ),
        const SizedBox(height: 14),
        const Text('Ton avis sur ce parcours', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        Row(children: [
          for (var i = 1; i <= 5; i++)
            IconButton(
              padding: EdgeInsets.zero,
              icon: Icon(i <= stars ? Icons.star_rounded : Icons.star_outline_rounded, color: kYellow, size: 34),
              onPressed: () {
                setState(() => stars = i);
                vote();
              },
            ),
        ]),
        Wrap(spacing: 8, children: [
          for (var i = 1; i <= 3; i++)
            ChoiceChip(
              label: Text(kDiff[i - 1]),
              selected: diff == i,
              onSelected: (_) {
                setState(() => diff = i);
                vote();
              },
            ),
        ]),
        const SizedBox(height: 16),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: back,
          onChanged: (v) => setState(() => back = v),
          title: const Text('Revenir à mon point de départ', style: TextStyle(fontWeight: FontWeight.w700)),
          subtitle: const Text('L’appli calcule le trajet depuis là où tu es jusqu’au parcours, et le retour.'),
        ),
        const SizedBox(height: 10),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: kYellow, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 16), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
          onPressed: busy ? null : go,
          icon: busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.play_arrow),
          label: Text(busy ? 'Calcul du trajet depuis ta position…' : 'Courir ce parcours depuis ma position', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        ),
      ]),
    );
  }
}

// Fenêtre pour nommer et enregistrer le parcours d'une sortie
/// Nom proposé automatiquement : rue ou lieu-dit au point le plus éloigné du départ
Future<String> suggestName(List<Pt> pts, double km) async {
  if (pts.length < 2) return '';
  var far = pts.first, best = 0.0;
  for (final p in pts) {
    final d = Geolocator.distanceBetween(pts.first.lat, pts.first.lon, p.lat, p.lon);
    if (d > best) {
      best = d;
      far = p;
    }
  }
  final loop = Geolocator.distanceBetween(pts.first.lat, pts.first.lon, pts.last.lat, pts.last.lon) < 300;
  try {
    final c = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    final r = await c.getUrl(Uri.https('photon.komoot.io', '/reverse', {'lat': '${far.lat}', 'lon': '${far.lon}', 'lang': 'fr', 'limit': '1'}));
    r.headers.set('User-Agent', 'Porcerun/1.0 (fr.raphael.runapp)');
    final j = jsonDecode(await (await r.close()).transform(utf8.decoder).join()) as Map<String, dynamic>;
    c.close();
    final pr = ((j['features'] as List?)?.firstOrNull as Map?)?['properties'] as Map?;
    final n = '${pr?['street'] ?? pr?['name'] ?? pr?['city'] ?? ''}'.trim();
    if (n.isNotEmpty) return '${loop ? 'Boucle' : 'Parcours'} ${RegExp(r'^[AEIOUYHÉ]', caseSensitive: false).hasMatch(n) ? 'de l\u2019' : 'de '}$n · ${km.toStringAsFixed(1).replaceAll('.', ',')} km';
  } catch (_) {}
  return '${loop ? 'Boucle' : 'Parcours'} de ${km.toStringAsFixed(1).replaceAll('.', ',')} km';
}

Future<void> askSaveParcours(BuildContext context, double km, List<Pt> trail, {int? elev}) async {
  Uint8List? photo;
  var cacher = Prefs.blurEnds.value;
  final ctrl = TextEditingController(text: await suggestName(trail, km));
  if (!context.mounted) return;
  final name = await showDialog<String>(
    context: context,
    builder: (c) => StatefulBuilder(builder: (c, setD) => AlertDialog(
      scrollable: true,
      title: const Text('Enregistrer ce parcours'),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${km.toStringAsFixed(1).replaceAll('.', ',')} km${elev != null ? ' · ↗ $elev m de dénivelé' : ''} · visible par tous les coureurs du village.', style: const TextStyle(color: kMuted)),
        const SizedBox(height: 12),
        TextField(controller: ctrl, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(labelText: 'Nom du parcours')),
        const SizedBox(height: 6),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: cacher,
          onChanged: (v) => setD(() => cacher = v),
          title: const Text('Cacher le départ et l\u2019arrivée', style: TextStyle(fontWeight: FontWeight.w700)),
          subtitle: const Text('Pour que personne ne voie où tu habites'),
        ),
        if (photo != null) ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.memory(photo!, height: 110, width: double.infinity, fit: BoxFit.cover)),
        TextButton.icon(
          icon: const Icon(Icons.add_photo_alternate_outlined),
          label: Text(photo == null ? 'Ajouter une photo (facultatif)' : 'Changer la photo'),
          onPressed: () async {
            final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600, maxHeight: 1600, imageQuality: 80);
            if (x != null) {
              final b = await x.readAsBytes();
              setD(() => photo = b);
            }
          },
        ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Annuler')),
        FilledButton(onPressed: () => Navigator.pop(c, ctrl.text.trim()), child: const Text('Enregistrer')),
      ],
    )),
  );
  if (name == null || name.isEmpty || !context.mounted) return;
  String? url;
  if (photo != null) {
    try {
      final path = '${me!.id}/parcours_${DateTime.now().millisecondsSinceEpoch}.jpg';
      await sb.storage.from('chat').uploadBinary(path, photo!, fileOptions: const FileOptions(contentType: 'image/jpeg'));
      url = sb.storage.from('chat').getPublicUrl(path);
    } catch (_) {}
  }
  final pub = cacher ? hideEnds(trail) : trail;
  final err = await saveParcours(name, cacher ? lengthKm(pub) : km, pub, elev: elev, photo: url);
  if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err == null ? 'Parcours « $name » partagé 🎉' : 'Parcours non enregistré.')));
}


/// Dénivelé positif calculé depuis les altitudes <ele> du GPX
int? gpxElev(String xml) {
  final e = [for (final m in RegExp(r'<ele>\s*([-0-9.]+)\s*</ele>').allMatches(xml)) double.tryParse(m.group(1)!)].whereType<double>().toList();
  if (e.length < 2) return null;
  var gain = 0.0, ref = e.first;
  for (final v in e) {
    if ((v - ref).abs() >= 3) {
      if (v > ref) gain += v - ref;
      ref = v;
    }
  }
  return gain.round();
}
