import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'look.dart';
import 'gpx.dart';
import 'home_address.dart';
import 'intro.dart';
import 'village_loops.dart';
import 'coach_plan.dart' show Seance;
import 'rues.dart';
import 'route_preview.dart';
import 'main.dart';
import 'map.dart';
import 'parcours.dart';

// ---------------------------------------------------------------------------
// Boucles autour de chez moi : distance ou durée -> boucles notées A, B ou C
// selon le type de routes (estimation OpenStreetMap, pas le trafic en direct)
// ---------------------------------------------------------------------------

class Boucle {
  Boucle(this.pts, this.km, this.backtrack) {
    cells = _cells(pts);
  }
  final List<Pt> pts;
  final double km;
  final double backtrack;
  late final Set<int> cells;
  int tours = 1; // nombre de fois où l'on fait la boucle
  List<String> nouvelles = const []; // rues de Porcelette jamais courues que cette boucle valide
  String? grade;
  double chemins = 0; // part du trajet sur chemins / voies piétonnes
  double passantes = 0; // part du trajet sur routes passantes
  double bord = 0; // part du trajet courue le long d'une route à voitures (traversées et 200 m autour du départ non comptés)
  List<Pt> bordPts = const []; // endroits où l'on longe une route
  List<Pt> etapes = const []; // points de passage, pour recalculer la boucle
  double nature = 0; // part du trajet sur chemins non goudronnés
  double? dplus; // dénivelé positif en mètres (null = indisponible)
  double prive = 0; // mètres sur des voies signalées privées ou des allées de propriété (hors départ et arrivée)
  double pop = 0; // part du trajet sur sentiers balisés / très fréquentés par les coureurs et randonneurs

  /// La même boucle courue [n] fois de suite
  Boucle fois(int n) => n <= 1
      ? this
      : (Boucle([...pts, for (var i = 1; i < n; i++) ...pts.skip(1)], km * n, backtrack)
        ..tours = n
        ..nouvelles = nouvelles
        ..grade = grade
        ..chemins = chemins
        ..passantes = passantes
        ..bord = bord
        ..bordPts = bordPts
        ..etapes = etapes
        ..nature = nature
        ..dplus = dplus == null ? null : dplus! * n
        ..prive = prive
        ..pop = pop);
}

double _m(Pt a, Pt b) => Geolocator.distanceBetween(a.lat, a.lon, b.lat, b.lon);

Pt _dest(Pt p, double b, double meters) {
  const r = 6371000.0;
  final d = meters / r;
  final la1 = p.lat * math.pi / 180, lo1 = p.lon * math.pi / 180;
  final la2 = math.asin(math.sin(la1) * math.cos(d) + math.cos(la1) * math.sin(d) * math.cos(b));
  final lo2 = lo1 + math.atan2(math.sin(b) * math.sin(d) * math.cos(la1), math.cos(d) - math.sin(la1) * math.sin(la2));
  return Pt(la2 * 180 / math.pi, lo2 * 180 / math.pi);
}

/// Points régulièrement espacés le long du tracé
List<Pt> _sample(List<Pt> pts, double step) {
  final out = <Pt>[];
  if (pts.length < 2) return pts;
  out.add(pts.first);
  var carry = 0.0;
  for (var i = 1; i < pts.length; i++) {
    final a = pts[i - 1], b = pts[i];
    final len = _m(a, b);
    if (len <= 0) continue;
    var pos = step - carry;
    while (pos <= len) {
      final t = pos / len;
      out.add(Pt(a.lat + (b.lat - a.lat) * t, a.lon + (b.lon - a.lon) * t));
      pos += step;
    }
    carry = len - (pos - step);
  }
  return out;
}

int _key(double lat, double lon) => (lat * 4453).floor() * 100000 + (lon * 2900).floor();

Set<int> _cells(List<Pt> pts) => {for (final p in _sample(pts, 20)) _key(p.lat, p.lon)};

/// Part du trajet qui repasse au même endroit (aller-retour sur la même rue)
double _backtrack(List<Pt> pts) {
  final s = _sample(pts, 20);
  final seen = <int, int>{};
  var rev = 0;
  for (var i = 0; i < s.length; i++) {
    final cy = (s[i].lat * 4453).floor(), cx = (s[i].lon * 2900).floor();
    var hit = false;
    for (var dy = -1; dy <= 1 && !hit; dy++) {
      for (var dx = -1; dx <= 1; dx++) {
        final j = seen[(cy + dy) * 100000 + (cx + dx)];
        if (j != null && i - j > 15) {
          hit = true;
          break;
        }
      }
    }
    if (hit) rev++;
    seen.putIfAbsent(cy * 100000 + cx, () => i);
  }
  return s.isEmpty ? 0 : rev / s.length;
}

bool _similar(List<Boucle> l, Boucle b, [double max = .7]) {
  for (final o in l) {
    final inter = b.cells.where(o.cells.contains).length;
    if (b.cells.isNotEmpty && inter / b.cells.length > max) return true;
  }
  return false;
}

/// Itinéraire à pied passant par plusieurs points
/// Tracé encodé de Valhalla (précision 1e-6)
List<Pt> _decode6(String s) {
  final out = <Pt>[];
  var i = 0, la = 0, lo = 0;
  int next() {
    var r = 0, sh = 0, b = 0;
    do {
      b = s.codeUnitAt(i++) - 63;
      r |= (b & 0x1f) << sh;
      sh += 5;
    } while (b >= 0x20);
    return (r & 1) != 0 ? -(r >> 1) - 1 : r >> 1;
  }

  while (i < s.length) {
    la += next();
    lo += next();
    out.add(Pt(la / 1e6, lo / 1e6));
  }
  return out;
}

/// Itinéraire par les rues et les pistes cyclables goudronnées (réglage « vélo de route » : pas de chemin de terre)
Future<(List<Pt>, double)?> _rue(List<Pt> w) async => await _valhalla(w, _optRues(1.0)) ?? await _valhalla(w, _optRues(.9)) ?? await _foot(w, profil: 'bike');

Map<String, dynamic> _optRues(double strict) => {
      'costing': 'bicycle',
      'costing_options': {
        'bicycle': {'bicycle_type': 'Road', 'avoid_bad_surfaces': strict, 'use_roads': 0, 'use_hills': .5},
      },
    };

/// À pied, en préférant les chemins et les voies piétonnes
const _optPied = <String, dynamic>{
  'costing': 'pedestrian',
  'costing_options': {
    'pedestrian': {'walkway_factor': .6, 'sidewalk_factor': .9, 'use_tracks': 1, 'use_living_streets': .8, 'driveway_factor': 10},
  },
};

Future<(List<Pt>, double)?> _valhalla(List<Pt> w, Map<String, dynamic> options, {List<Pt> interdit = const []}) async {
  List<Map<String, double>> pos(List<Pt> l) => [for (final p in l) {'lat': p.lat, 'lon': p.lon}];
  final c = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  try {
    final rq = await c.postUrl(Uri.parse('https://valhalla1.openstreetmap.de/route'));
    rq.headers.set('User-Agent', _ua);
    rq.headers.contentType = ContentType.json;
    rq.write(jsonEncode({'locations': pos(w), if (interdit.isNotEmpty) 'exclude_locations': pos(interdit), ...options}));
    final rs = await rq.close().timeout(const Duration(seconds: 15));
    final body = await rs.transform(utf8.decoder).join().timeout(const Duration(seconds: 15));
    if (rs.statusCode != 200) return null;
    final pts = <Pt>[for (final l in ((jsonDecode(body) as Map)['trip'] as Map)['legs'] as List) ..._decode6('${(l as Map)['shape']}')];
    return pts.length > 1 ? (pts, _lenKm(pts) * 1000) : null;
  } catch (_) {
    return null;
  } finally {
    c.close(force: true);
  }
}

/// Rues du village autour du départ : zones habitées, rues résidentielles et rues éclairées
Future<List<Rue>> _ruesVillage(Pt s) async {
  final a = '(around:1800,${s.lat},${s.lon})';
  final els = await _overpass('[out:json][timeout:25];(way["landuse"="residential"]$a;way["highway"~"^(residential|living_street|unclassified|tertiary|secondary|primary|pedestrian|cycleway)\$"]$a;);out geom;');
  final zones = <List<Pt>>[], ways = <(Map, List<int>, List<Pt>)>[];
  for (final e in els) {
    final t = e['tags'], g = e['geometry'], n = e['nodes'];
    if (t is! Map || g is! List || g.any((x) => x is! Map)) continue;
    final pts = [for (final x in g) Pt((x['lat'] as num).toDouble(), (x['lon'] as num).toDouble())];
    if (t['landuse'] != null) {
      if (pts.length > 3) zones.add(pts);
    } else if (n is List && n.length == pts.length) {
      ways.add((t, [for (final x in n) (x as num).toInt()], pts));
    }
  }
  const facteur = {'unclassified': 1.2, 'tertiary': 1.5, 'secondary': 2.2, 'primary': 3.5};
  final out = <Rue>[];
  for (final (t, n, pts) in ways) {
    final h = '${t['highway']}';
    if (_off(t) || _prive(t) || t['lit'] == 'no' || t['foot'] == 'no') continue;
    final f = facteur[h] ?? 1.0;
    if (t['lit'] == 'yes' || h == 'residential' || h == 'living_street' || h == 'pedestrian') {
      out.add(Rue(n, pts, f));
      continue;
    }
    // route qui traverse : on ne garde que la partie entre les maisons
    for (var i = 1; i < pts.length; i++) {
      final la = (pts[i - 1].lat + pts[i].lat) / 2, lo = (pts[i - 1].lon + pts[i].lon) / 2;
      // le bord de la zone habitée s'arrête souvent au trottoir : 20 m de marge
      const dy = .00018, dx = .00027;
      final dedans = [(0.0, 0.0), (dy, 0.0), (-dy, 0.0), (0.0, dx), (0.0, -dx)].any((d) => zones.any((z) => _dans(z, la + d.$1, lo + d.$2)));
      if (dedans) out.add(Rue([n[i - 1], n[i]], [pts[i - 1], pts[i]], f));
    }
  }
  return out;
}

Future<(List<Pt>, double)?> _foot(List<Pt> w, {String profil = 'foot'}) async {
  for (var t = 0; t < 2; t++) {
    try {
      final c = HttpClient()..connectionTimeout = const Duration(seconds: 8);
      final q = w.map((p) => '${p.lon.toStringAsFixed(6)},${p.lat.toStringAsFixed(6)}').join(';');
      final r = await c.getUrl(Uri.parse('https://routing.openstreetmap.de/routed-$profil/route/v1/driving/$q?overview=full&geometries=geojson'));
      r.headers.set('User-Agent', 'Porcerun/1.0 (fr.raphael.runapp)');
      final res = await r.close().timeout(const Duration(seconds: 15));
      final j = jsonDecode(await res.transform(utf8.decoder).join()) as Map<String, dynamic>;
      c.close();
      final rt = (j['routes'] as List).first as Map;
      final co = (rt['geometry'] as Map)['coordinates'] as List;
      return ([for (final x in co) Pt(((x as List)[1] as num).toDouble(), (x[0] as num).toDouble())], (rt['distance'] as num).toDouble());
    } catch (_) {}
  }
  return null;
}

/// Une boucle en triangle au départ de [home], dans la direction [bearing]
/// Enlève les demi-tours, les culs-de-sac et les petits crochets : si le tracé repasse au même
/// endroit après un détour de moins de 30 % du total, on coupe ce détour
List<Pt> _sansDemiTour(List<Pt> l) {
  final max = _lenKm(l) * 1000 * .3;
  int cle(Pt p) => (p.lat * 1e5).round() * 100000000 + (p.lon * 1e5).round();
  final out = <Pt>[], cum = <double>[];
  final vu = <int, int>{}; // endroit -> dernière position dans out
  for (final p in l) {
    if (out.isNotEmpty && _m(out.last, p) < 1) continue;
    final k = cle(p), i = vu[k];
    final d = out.isEmpty ? 0.0 : cum.last + _m(out.last, p);
    if (i != null && d - cum[i] < max) {
      for (var n = i + 1; n < out.length; n++) {
        final kn = cle(out[n]);
        if (vu[kn] == n) vu.remove(kn);
      }
      out.length = i + 1;
      cum.length = i + 1;
      continue;
    }
    vu[k] = out.length;
    out.add(p);
    cum.add(d);
  }
  return out;
}

double _lenKm(List<Pt> l) {
  var d = 0.0;
  for (var i = 1; i < l.length; i++) {
    d += _m(l[i - 1], l[i]);
  }
  return d / 1000;
}

Future<Boucle?> _loop(Pt home, double targetKm, double bearing, {bool rues = false}) async {
  var r = targetKm * 1000 / (3 * 1.35);
  for (var it = 0; it < 3; it++) {
    final w = [home, _dest(home, bearing - math.pi / 6, r), _dest(home, bearing + math.pi / 6, r), home];
    final x = rues ? await _rue(w) : await _foot(w);
    if (x == null) return null;
    final pts = _sansDemiTour(x.$1);
    final km = _lenKm(pts);
    if (pts.length < 10 || km < .3) return null;
    final err = (km - targetKm).abs() / targetKm;
    if (err < .12 || it == 2) {
      if (err > .3) return null;
      return Boucle(pts, km, _backtrack(pts))..etapes = w;
    }
    r *= (targetKm / km).clamp(0.5, 2.0).toDouble();
  }
  return null;
}

const _ua = 'Porcerun/1.0 (fr.raphael.runapp)';

/// Dernière erreur des services de cartes, affichée si le détail manque
String _mapErr = '';

Future<List<Map>> _overpass(String q) async {
  const hosts = ['https://overpass-api.de/api/interpreter', 'https://overpass.kumi.systems/api/interpreter', 'https://overpass.private.coffee/api/interpreter'];
  for (final h in hosts) {
    try {
      final c = HttpClient()..connectionTimeout = const Duration(seconds: 10);
      final rq = await c.postUrl(Uri.parse(h));
      rq.headers.set('User-Agent', _ua); // sans nom d'appli, le serveur refuse (406)
      rq.headers.contentType = ContentType('application', 'x-www-form-urlencoded', charset: 'utf-8');
      rq.write('data=${Uri.encodeQueryComponent(q)}');
      final rs = await rq.close().timeout(const Duration(seconds: 25));
      final body = await rs.transform(utf8.decoder).join();
      c.close();
      if (rs.statusCode != 200 || !body.trimLeft().startsWith('{')) {
        _mapErr = 'O${rs.statusCode}';
        continue;
      }
      final j = jsonDecode(body) as Map<String, dynamic>;
      return [for (final x in (j['elements'] as List? ?? [])) x as Map];
    } catch (_) {
      _mapErr = 'O0';
    }
  }
  return [];
}

/// Au-dessus, longer la route est à éviter : départementale, ou route à 70 km/h et plus
const _route = 3.0;

/// Repère les passages le long d'une route. [l] : points espacés de [pas] mètres, avec leur note
void _marqueBord(Boucle b, List<(Pt, double)> l, double pas) {
  final pts = <Pt>[];
  var n = 0;
  for (var i = 0; i < l.length;) {
    if (l[i].$2 < _route) {
      i++;
      continue;
    }
    var j = i;
    while (j < l.length && l[j].$2 >= _route) {
      j++;
    }
    // moins de 60 m d'affilée : on ne fait que traverser
    if ((j - i) * pas >= 60) {
      for (var k = i; k < j; k++) {
        if (_m(l[k].$1, b.pts.first) < 200) continue; // autour de la maison, on n'a pas toujours le choix
        n++;
        pts.add(l[k].$1);
      }
    }
    i = j;
  }
  b.bord = l.isEmpty ? 0 : n / l.length;
  b.bordPts = pts;
}

/// Recalcule la boucle sans les routes qu'elle longeait. null si c'est impossible
Future<Boucle?> _sansBord(Boucle b, bool rues) async {
  if (b.etapes.isEmpty || b.bordPts.isEmpty) return null;
  final pas = (b.bordPts.length / 45).ceil(); // le serveur accepte 50 points interdits
  final x = await _valhalla(b.etapes, rues ? _optRues(1.0) : _optPied, interdit: [for (var i = 0; i < b.bordPts.length; i += pas) b.bordPts[i]]);
  if (x == null) return null;
  final pts = _sansDemiTour(x.$1);
  if (pts.length < 10) return null;
  return Boucle(pts, _lenKm(pts), _backtrack(pts))..etapes = b.etapes;
}

String _gradeOf(double avg, double busy) => (avg < 1.6 && busy < .03) ? 'A' : (avg < 2.6 && busy < .12) ? 'B' : 'C';

/// Secours (Valhalla / OpenStreetMap) : type de voie et revêtement de chaque tronçon d'une boucle
Future<void> _rateTrace(Boucle b) async {
  final c = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  try {
    final rq = await c.postUrl(Uri.parse('https://valhalla1.openstreetmap.de/trace_attributes'));
    rq.headers.set('User-Agent', _ua);
    rq.headers.contentType = ContentType.json;
    rq.write(jsonEncode({
      'shape': [for (final p in b.pts) {'lat': p.lat, 'lon': p.lon}],
      'costing': 'pedestrian',
      'shape_match': 'map_snap',
      'filters': {
        'attributes': ['edge.length', 'edge.road_class', 'edge.use', 'edge.surface', 'edge.speed_limit', 'edge.begin_shape_index', 'edge.end_shape_index', 'shape'],
        'action': 'include',
      },
    }));
    final rs = await rq.close().timeout(const Duration(seconds: 20));
    final body = await rs.transform(utf8.decoder).join().timeout(const Duration(seconds: 20));
    if (rs.statusCode != 200) {
      _mapErr = '${_mapErr.split(' ').first} V${rs.statusCode}';
      return;
    }
    var tot = 0.0, sum = 0.0, busy = 0.0, paths = 0.0, nat = 0.0, priv = 0.0;
    final rep = jsonDecode(body) as Map;
    final forme = _decode6('${rep['shape'] ?? ''}');
    final notes = <(Pt, double)>[];
    for (final x in (rep['edges'] as List? ?? [])) {
      final m = x as Map;
      final len = (m['length'] as num?)?.toDouble() ?? 0;
      if (len <= 0) continue;
      final use = '${m['use']}';
      final way = switch (use) {
        'track' => 'track',
        'path' || 'mountain_bike' => 'path',
        'bridleway' => 'bridleway',
        'footway' || 'sidewalk' || 'pedestrian' || 'pedestrian_crossing' || 'cycleway' || 'steps' => 'footway',
        'living_street' => 'living_street',
        _ => '${m['road_class']}' == 'service_other' ? 'service' : '${m['road_class']}',
      };
      final sf = '${m['surface']}';
      final sc = _score({'highway': way, 'maxspeed': m['speed_limit']});
      tot += len;
      final i0 = (m['begin_shape_index'] as num?)?.toInt(), i1 = (m['end_shape_index'] as num?)?.toInt();
      if (i0 != null && i1 != null && i0 >= 0 && i0 < i1 && i1 < forme.length) {
        for (final q in _sample(forme.sublist(i0, i1 + 1), 25)) {
          notes.add((q, sc));
        }
      }
      if (use == 'driveway' || use == 'parking_aisle') priv += len * 1000; // longueurs en km
      sum += sc * len;
      if (sc >= 5) busy += len;
      if (sc <= .5) paths += len;
      final goudron = sf.startsWith('paved');
      if (!goudron && (_off({'highway': way}) || const {'compacted', 'dirt', 'gravel', 'path', 'impassable'}.contains(sf))) nat += len;
    }
    if (tot <= 0) return;
    b.passantes = busy / tot;
    b.chemins = paths / tot;
    b.nature = nat / tot;
    b.prive = priv;
    _marqueBord(b, notes, 25);
    b.grade = _gradeOf(sum / tot, b.passantes);
  } catch (_) {
    _mapErr = '${_mapErr.split(' ').first} V0';
  } finally {
    c.close(force: true);
  }
}

/// Note de circulation d'un type de route : 0 = chemin, 9 = route très passante
double _score(Map t) {
  const s = <String, double>{
    'motorway': 9, 'motorway_link': 9, 'trunk': 9, 'trunk_link': 8, 'primary': 7, 'primary_link': 6,
    'secondary': 5, 'secondary_link': 4.5, 'tertiary': 3, 'tertiary_link': 2.5, 'unclassified': 1.5,
    'residential': 1.2, 'living_street': .4, 'service': .5, 'track': 0, 'path': 0, 'footway': 0,
    'cycleway': 0, 'pedestrian': 0, 'bridleway': 0, 'steps': 0,
  };
  var v = s['${t['highway']}'] ?? 1.0;
  final ms = int.tryParse('${t['maxspeed']}'.replaceAll(RegExp(r'[^0-9]'), ''));
  if (ms != null && ms >= 70 && v < 5 && v > .5) v += 1.5;
  if (ms != null && ms <= 30 && v > .5) v *= .6;
  return v;
}

/// Chemin non goudronné (terre, gravier, sentier) ?
bool _off(Map t) {
  const dur = {'asphalt', 'paved', 'concrete', 'paving_stones', 'sett', 'concrete:plates', 'concrete:lanes', 'chipseal'};
  if (dur.contains('${t['surface']}')) return false; // piste cyclable ou chemin goudronné
  const h = {'track', 'path', 'bridleway'};
  const sf = {'unpaved', 'gravel', 'dirt', 'ground', 'grass', 'sand', 'mud', 'earth', 'fine_gravel', 'compacted', 'pebblestone', 'woodchips'};
  return h.contains('${t['highway']}') || sf.contains('${t['surface']}');
}

/// Voie sans accès public d'après OpenStreetMap, ou allée de propriété / parking
bool _prive(Map t) {
  const non = {'private', 'no', 'customers', 'residents', 'permit', 'agricultural', 'forestry', 'delivery', 'military'};
  const oui = {'yes', 'designated', 'permissive', 'public', 'official'};
  final foot = '${t['foot']}', access = '${t['access']}';
  if (oui.contains(foot)) return false;
  if (non.contains(foot) || non.contains(access)) return true;
  if (oui.contains(access)) return false;
  return const {'driveway', 'parking_aisle', 'drive-through'}.contains('${t['service']}');
}

/// Le point est-il dans ce contour fermé ?
bool _dans(List<Pt> z, double la, double lo) {
  var c = false;
  for (var i = 0, j = z.length - 1; i < z.length; j = i++) {
    final a = z[i], b = z[j];
    if ((a.lat > la) != (b.lat > la) && lo < (b.lon - a.lon) * (la - a.lat) / (b.lat - a.lat) + a.lon) c = !c;
  }
  return c;
}

/// Contours des usines, sites industriels et parkings
Future<List<List<Pt>>> _sites(String box) async {
  final out = <List<Pt>>[];
  void add(Object? g) {
    if (g is! List || g.length < 4 || g.any((e) => e is! Map)) return;
    final z = [for (final e in g) Pt((e['lat'] as num).toDouble(), (e['lon'] as num).toDouble())];
    if (_m(z.first, z.last) < 1) out.add(z);
  }
  try {
    const f = ['["landuse"~"^(industrial|quarry|landfill|military)\$"]', '["amenity"="parking"]', '["man_made"="works"]', '["power"="plant"]'];
    final els = await _overpass('[out:json][timeout:25];(${[for (final x in f) 'way$x($box);rel$x($box);'].join()});out tags geom;');
    for (final e in els) {
      add(e['geometry']);
      for (final m in (e['members'] as List? ?? [])) {
        if (m is Map && m['role'] == 'outer') add(m['geometry']);
      }
    }
  } catch (_) {}
  return out;
}

/// Au-delà, la boucle est écartée (en dessous : simple croisement d'une allée)
const _maxPrive = 50.0;

/// Part maximum du tour le long d'une route avant de chercher mieux
const _maxBord = .05;

/// Dénivelé de chaque boucle (altitudes Open-Meteo)
Future<void> _elev(List<Boucle> l) async {
  await Future.wait(l.map((b) async {
    try {
      final s = _sample(b.pts, math.max(60.0, b.km * 1000 / 90)).take(100).toList(); // 100 points maximum par requête
      if (s.length < 3) return;
      final c = HttpClient()..connectionTimeout = const Duration(seconds: 8);
      final la = s.map((p) => p.lat.toStringAsFixed(5)).join(',');
      final lo = s.map((p) => p.lon.toStringAsFixed(5)).join(',');
      final rq = await c.getUrl(Uri.parse('https://api.open-meteo.com/v1/elevation?latitude=$la&longitude=$lo'));
      final rs = await rq.close().timeout(const Duration(seconds: 12));
      final body = await rs.transform(utf8.decoder).join();
      c.close();
      final el = (jsonDecode(body)['elevation'] as List).map((e) => (e as num).toDouble()).toList();
      if (el.length < 3) return;
      // lissage léger pour ne pas compter le bruit
      final sm = <double>[for (var i = 0; i < el.length; i++) (el[math.max(0, i - 1)] + el[i] + el[math.min(el.length - 1, i + 1)]) / 3];
      var up = 0.0;
      for (var i = 1; i < sm.length; i++) {
        final d = sm[i] - sm[i - 1];
        if (d > 0) up += d;
      }
      b.dplus = up;
    } catch (_) {}
  }));
}

/// Facile / Moyen / Difficile selon distance et dénivelé
String? _diff(Boucle b) {
  final d = b.dplus;
  if (d == null) return null;
  final e = b.km + d / 80;
  return e < 8 ? 'Facile' : e < 13 ? 'Moyen' : 'Difficile';
}

/// Sentier probablement très fréquenté (balisé, dédié aux piétons / coureurs)
bool _pop(Map t) {
  final sp = '${t['sport']}';
  return '${t['foot']}' == 'designated' || sp.contains('running') || sp.contains('jogging') || sp.contains('fitness') || t['trailblazed'] != null || (t['name'] != null && const {'path', 'track', 'footway', 'cycleway'}.contains('${t['highway']}'));
}

/// Donne une note A / B / C à chaque boucle d'après les routes empruntées
Future<void> _rate(List<Boucle> l) async {
  if (l.isEmpty) return;
  var s = 90.0, n = -90.0, w = 180.0, e = -180.0;
  for (final b in l) {
    for (final p in b.pts) {
      if (p.lat < s) s = p.lat;
      if (p.lat > n) n = p.lat;
      if (p.lon < w) w = p.lon;
      if (p.lon > e) e = p.lon;
    }
  }
  final els = await _overpass('[out:json][timeout:40];way["highway"](${s - .0006},${w - .0009},${n + .0006},${e + .0009});out tags geom;');
  if (els.isEmpty) {
    // serveur occupé : autre service, trois boucles à la fois
    for (var i = 0; i < l.length; i += 3) {
      await Future.wait(l.skip(i).take(3).map(_rateTrace));
    }
    return;
  }
  // itinéraires de randonnée / course balisés (données OpenStreetMap, utilisées par de nombreux coureurs)
  var rels = <Map>[];
  try {
    rels = await _overpass('[out:json][timeout:40];rel["route"~"^(hiking|foot|running|fitness_trail|walking)\$"](${s - .0006},${w - .0009},${n + .0006},${e + .0009});way(r);out tags geom;');
  } catch (_) {}
  final relIds = <Object?>{for (final r in rels) r['id']};
  final sites = await _sites('${s - .0006},${w - .0009},${n + .0006},${e + .0009}');
  // grille : chaque case contient des points de route avec leur note
  final grid = <int, List<List<double>>>{};
  for (final el in els) {
    final tags = el['tags'];
    final g = el['geometry'];
    if (tags is! Map || g is! List || g.length < 2) continue;
    final sc = _score(tags);
    final off = _off(tags) ? 1.0 : 0.0;
    final prv = _prive(tags);
    // voie de service : privée si elle est dans une usine ou un parking (les vraies rues d'une zone restent permises)
    final interne = !prv && '${tags['highway']}' == 'service' && !const {'yes', 'designated', 'permissive', 'public'}.contains('${tags['foot'] ?? tags['access']}');
    final pp = (_pop(tags) || relIds.contains(el['id'])) ? 1.0 : 0.0;
    for (var i = 1; i < g.length; i++) {
      final a = g[i - 1] as Map, b = g[i] as Map;
      final la = (a['lat'] as num).toDouble(), lo = (a['lon'] as num).toDouble();
      final lb = (b['lat'] as num).toDouble(), ob = (b['lon'] as num).toDouble();
      final len = _m(Pt(la, lo), Pt(lb, ob));
      final steps = math.max(1, (len / 10).ceil());
      for (var k = 0; k <= steps; k++) {
        final t = k / steps;
        final la2 = la + (lb - la) * t, lo2 = lo + (ob - lo) * t;
        final pv = prv || (interne && sites.any((z) => _dans(z, la2, lo2))) ? 1.0 : 0.0;
        grid.putIfAbsent(_key(la2, lo2), () => []).add([la2, lo2, sc, off, pp, pv]);
      }
    }
  }
  for (final b in l) {
    var sum = 0.0, cnt = 0, busy = 0, paths = 0, nat = 0, popn = 0, priv = 0;
    final sm = _sample(b.pts, 25);
    final notes = <(Pt, double)>[];
    for (var i = 0; i < sm.length; i++) {
      final p = sm[i];
      final cy = (p.lat * 4453).floor(), cx = (p.lon * 2900).floor();
      var best = 25.0, sc = 1.0, of = 0.0, pq = 0.0, pv = 0.0;
      for (var dy = -1; dy <= 1; dy++) {
        for (var dx = -1; dx <= 1; dx++) {
          final c = grid[(cy + dy) * 100000 + (cx + dx)];
          if (c == null) continue;
          for (final q in c) {
            final d = _m(p, Pt(q[0], q[1]));
            if (d < best) {
              best = d;
              sc = q[2];
              of = q[3];
              pq = q[4];
              pv = q[5];
            }
          }
        }
      }
      sum += sc;
      cnt++;
      notes.add((p, sc));
      if (sc >= 5) busy++;
      if (sc <= .5) paths++;
      if (of > 0) nat++;
      if (pq > 0) popn++;
      // les 150 premiers et derniers mètres ne comptent pas : c'est peut-être l'allée de la maison
      if (pv > 0 && i >= 6 && i < sm.length - 6) priv++;
    }
    if (cnt == 0) continue;
    final avg = sum / cnt;
    b.passantes = busy / cnt;
    b.chemins = paths / cnt;
    b.nature = nat / cnt;
    b.pop = popn / cnt;
    b.prive = priv * 25.0;
    _marqueBord(b, notes, 25);
    b.grade = _gradeOf(avg, b.passantes);
  }
}

class BouclesPage extends StatefulWidget {
  const BouclesPage({super.key, this.terrain, this.seance});
  final int? terrain; // choisi avec le coach
  final Seance? seance; // séance du coach : la boucle est à sa distance
  @override
  State<BouclesPage> createState() => _BouclesPageState();
}

class _BouclesPageState extends State<BouclesPage> {
  Pt? home;
  String? homeLabel;
  bool useHome = true;
  bool byTime = false;
  /// Le soir et la nuit : rappel de sécurité, sans limiter le choix
  bool get nuit => DateTime.now().hour >= 16 || DateTime.now().hour < 8;
  int tours = 1; // un seul tour, sauf si on en choisit plusieurs
  int terrain = 0; // 0 peu importe, 1 rues et pistes cyclables, 2 chemins, 3 rues du village, 4 mes rues manquantes
  bool get village => terrain >= 3;
  RangeValues kmR = const RangeValues(6, 9);
  RangeValues minR = const RangeValues(35, 55);
  bool busy = false;
  bool searched = false;
  String status = '';
  String warn = '';
  List<Boucle> res = [];

  @override
  void initState() {
    super.initState();
    final s = widget.seance;
    if (s != null) {
      terrain = widget.terrain ?? 0;
      // au plus près de la distance prévue par le coach
      kmR = RangeValues((s.km * .93).clamp(2.0, 20.0).toDouble(), (s.km * 1.07 + .3).clamp(2.5, 24.0).toDouble());
    }
    load().then((_) {
      if (mounted && s != null) search();
    });
  }

  Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final la = p.getDouble('home_lat'), lo = p.getDouble('home_lon');
      if (la != null && lo != null && mounted) {
        setState(() {
          home = Pt(la, lo);
          homeLabel = p.getString('home_label');
        });
      }
    } catch (_) {}
    if (myPace == null) {
      await loadMyPace();
      if (mounted) setState(() {});
    }
  }

  Future<Pt?> here() async {
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      final pos = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 12)));
      return Pt(pos.latitude, pos.longitude);
    } catch (_) {
      return null;
    }
  }

  void snack(String t) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  }

  /// Ouvre l'écran d'adresse ; rien n'est remplacé tant qu'on n'a pas enregistré
  Future<void> editHome() async {
    final a = await Navigator.push<FoundAddress>(context, MaterialPageRoute(builder: (_) => HomeAddressPage(current: homeLabel, currentAt: home)));
    if (a == null) return;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setDouble('home_lat', a.at.lat);
      await p.setDouble('home_lon', a.at.lon);
      await p.setString('home_label', a.label);
    } catch (_) {}
    if (mounted) {
      setState(() {
        home = a.at;
        homeLabel = a.label;
        useHome = true;
      });
    }
  }

  /// Un choix de départ : toute la ligne se touche
  Widget startChoice({required bool on, required IconData icon, required String title, required String sub, required VoidCallback onTap, Widget? trailing}) {
    return Material(
      color: on ? kYellow.withValues(alpha: .12) : Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: on ? kYellow : const Color(0x558E9197), width: on ? 2 : 1.2)),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
          child: Row(children: [
            Icon(icon, size: 28, color: on ? kYellow : kMuted),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                const SizedBox(height: 2),
                Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: kMuted, fontSize: 14, height: 1.25)),
              ]),
            ),
            if (trailing != null) trailing,
          ]),
        ),
      ),
    );
  }

  double _k(double m) => (m * 60 / (myPace ?? 390)).clamp(1.5, 30.0).toDouble();
  double get kLo => byTime ? _k(minR.start) : kmR.start;
  double get kHi => byTime ? _k(minR.end) : kmR.end;

  Future<void> search() async {
    if (useHome && home == null) {
      await editHome();
      if (!mounted || home == null) return;
    }
    final Pt? s = useHome ? home : await here();
    if (!mounted) return;
    if (s == null) {
      snack('Position introuvable. Active la localisation.');
      return;
    }
    // on cherche UN tour ; la distance demandée est le total
    final nbTours = tours;
    final lo = kLo / nbTours, hi = kHi / nbTours;
    if (hi < 1) {
      snack('Trop court pour $nbTours tours : augmente la distance ou choisis moins de tours.');
      return;
    }
    setState(() {
      busy = true;
      searched = true;
      res = [];
      warn = '';
      status = 'Recherche des boucles…';
    });
    final base = math.Random().nextDouble() * math.pi * 2;
    final found = <Boucle>[];
    var note = '';
    _mapErr = '';
    if (terrain == 4) {
      try {
        setState(() => status = 'Recherche de tes rues manquantes…');
        await Rues.refresh();
        final manque = [for (final v in Rues.manquantes.values) for (final p in v.$1) Pt(p[0], p[1])];
        if (Rues.total == 0) {
          note = 'Les rues de Porcelette ne se chargent pas : relance la recherche.';
        } else if (manque.isEmpty) {
          note = 'Bravo, tu as déjà couru toutes les rues de Porcelette ! 👑';
        } else {
          final rues = await _ruesVillage(s);
          Future<void> chercher(double a, double b) async {
            final cand = <Boucle>[];
            for (final t in (await toursVillage(s, rues, a, b, essais: 500, manque: manque)).take(40)) {
              final n = Rues.gagnees([for (final p in t.pts) [p.lat, p.lon]]);
              if (n.isNotEmpty) cand.add(Boucle(t.pts, t.km, t.repete)..nouvelles = n);
              await Future<void>.delayed(Duration.zero); // l'écran reste fluide
            }
            // le plus de nouvelles rues d'abord
            cand.sort((x, y) => y.nouvelles.length.compareTo(x.nouvelles.length));
            for (final x in cand) {
              if (found.length >= 5) break;
              if (!_similar(found, x, .85)) found.add(x);
            }
          }

          await chercher(lo, hi);
          if (found.isEmpty) {
            await chercher(.8, hi * 1.5);
            if (found.isNotEmpty) note = 'Rien à cette distance exacte : voici ce qui s\u2019en approche.';
          }
          final reste = '${Rues.done} rue${Rues.done > 1 ? 's' : ''} sur ${Rues.total} déjà courue${Rues.done > 1 ? 's' : ''}.';
          note = found.isEmpty
              ? '$reste Aucune boucle ne passe par une rue manquante d\u2019ici : augmente la distance, ou pars de plus près du village.'
              : note.isEmpty ? reste : '$reste $note';
        }
      } catch (_) {
        note = 'Les rues ne se chargent pas : relance la recherche.';
      }
    } else if (terrain == 3) {
      try {
        final rues = await _ruesVillage(s);
        var l = await toursVillage(s, rues, lo, hi);
        if (l.isEmpty && rues.isNotEmpty) {
          // village trop petit : le plus long tour possible, sans le répéter en cachette
          l = (await toursVillage(s, rues, .8, lo))..sort((a, b) => b.km.compareTo(a.km));
          l = l.take(12).toList();
          if (l.isNotEmpty) note = 'Pas de tour assez long sans repasser aux mêmes endroits : voici les plus longs. Pour aller plus loin, choisis plusieurs tours.';
        }
        // les plus différentes d'abord ; dans un petit village les tours partagent forcément des rues,
        // on accepte donc peu à peu des tours plus proches pour en proposer au moins 5
        void choisir(List<TourVillage> tv) {
          final cand = [for (final t in tv) Boucle(t.pts, t.km, t.repete)];
          for (final max in const [.7, .8, .88, .94]) {
            for (final b in cand) {
              if (found.length >= 6) return;
              if (!found.contains(b) && !_similar(found, b, max)) found.add(b);
            }
            if (found.length >= 5) return;
          }
        }

        choisir(l);
        if (found.length < 5 && rues.isNotEmpty) {
          if (!mounted) return;
          setState(() => status = 'On cherche d\u2019autres boucles…');
          choisir(await toursVillage(s, rues, lo, hi, essais: 500));
        }
        if (found.isNotEmpty && found.length < 5 && note.isEmpty) {
          // toujours pas assez : on élargit un peu la distance, et on le dit
          final avant = found.length;
          choisir(await toursVillage(s, rues, lo * .85, hi * 1.15, essais: 400));
          if (found.length > avant) note = 'Peu de boucles à cette distance exacte : certaines sont un peu plus courtes ou plus longues.';
        }
        if (found.isEmpty) {
          note = rues.isEmpty ? (_mapErr.isEmpty ? 'Pas de village autour de ce départ.' : 'Les rues ne se chargent pas (code ${_mapErr.trim()}) : relance la recherche.') : 'Pas de boucle possible dans ces rues à cette distance. Élargis la fourchette, ou choisis « Rues et pistes cyclables ».';
        }
      } catch (_) {
        note = 'Les rues ne se chargent pas : relance la recherche.';
      }
    } else {
      for (var k = 0; k < 6; k++) {
        final out = await Future.wait([for (var j = 0; j < 2; j++) _loop(s, lo + (hi - lo) * ((k * 2 + j) / 11), base + (k * 2 + j) * math.pi / 6, rues: terrain == 1)]);
        for (final b in out) {
          if (b != null && b.backtrack < .22 && b.km >= lo * .93 && b.km <= hi * 1.07 && !_similar(found, b)) found.add(b);
        }
        if (!mounted) return;
        setState(() {
          if (nbTours == 1) res = List.of(found);
          status = 'Recherche des boucles… ${found.length} trouvée${found.length > 1 ? 's' : ''}';
        });
      }
    }
    if (!mounted) return;
    setState(() => status = 'Calcul des chemins, du trafic et du dénivelé…');
    try {
      await _rate(found);
    } catch (_) {}
    // boucles qui longent une route : on cherche le même tour en passant ailleurs
    for (var essai = 0; !village && essai < 2; essai++) {
      final longe = found.where((b) => b.bord > _maxBord).toList();
      if (longe.isEmpty || (essai > 0 && found.length - longe.length >= 2)) break;
      if (!mounted) return;
      setState(() => status = 'On évite le bord des routes…');
      final neuves = <(Boucle, Boucle)>[];
      for (var i = 0; i < longe.length; i += 3) {
        final lot = longe.skip(i).take(3).toList();
        final out = await Future.wait(lot.map((b) => _sansBord(b, terrain == 1)));
        for (var k = 0; k < lot.length; k++) {
          final x = out[k];
          if (x != null && x.backtrack < .22 && x.km >= lo * .93 && x.km <= hi * 1.07) neuves.add((lot[k], x));
        }
      }
      if (neuves.isEmpty) break;
      try {
        await _rate([for (final x in neuves) x.$2]);
      } catch (_) {}
      for (final (vieille, neuve) in neuves) {
        if (neuve.grade == null || neuve.bord >= vieille.bord) continue;
        final autres = [for (final b in found) if (b != vieille) b];
        final i = found.indexOf(vieille);
        if (_similar(autres, neuve)) {
          if (i >= 0 && neuve.bord <= _maxBord) found.removeAt(i);
        } else if (i >= 0) {
          found[i] = neuve;
        }
      }
    }
    if (!mounted) return;
    try {
      await _elev(found);
    } catch (_) {}
    // on écarte les boucles qui passent par des voies privées
    final ok = found.where((b) => village || b.prive <= _maxPrive).toList();
    if (ok.isEmpty && found.isNotEmpty) {
      note = 'Toutes ces boucles passent par une voie privée, une usine ou un parking. Essaie une autre distance ou un autre départ.';
      ok.addAll(found);
    }
    var keep = ok;
    if (terrain == 1) {
      // jamais une boucle surtout en forêt quand on a demandé des rues
      keep = ok.where((b) => b.grade == null || b.nature < .08).toList();
      if (keep.isEmpty) {
        keep = ok.where((b) => b.nature < .25).toList();
        note = keep.isEmpty ? 'Aucune boucle par les rues à cette distance. Élargis la fourchette, ou choisis « Rues du village ».' : 'Ces boucles ont un petit bout de chemin.';
      }
    } else if (terrain == 2) {
      keep = [...ok]..sort((a, b) => (b.pop + b.nature * .6).compareTo(a.pop + a.nature * .6));
    }
    // on ne longe une route que si on n'a pas le choix
    if (!village) {
      final tranquilles = keep.where((b) => b.grade != null && b.bord <= _maxBord).toList();
      final longent = keep.where((b) => b.bord > _maxBord).toList();
      if (tranquilles.isNotEmpty) {
        keep = tranquilles;
      } else if (longent.isNotEmpty) {
        longent.sort((a, b) => a.bord.compareTo(b.bord));
        keep = longent.take(3).toList();
        note = '${note.isEmpty ? '' : '$note '}Pas de boucle sans longer une route ici : voici celles qui en longent le moins. Cours à gauche, face aux voitures.';
      }
    }
    if (terrain < 2) keep.sort((a, b) {
      if (a.bord > _maxBord || b.bord > _maxBord) return a.bord.compareTo(b.bord);
      final ga = a.grade ?? 'Z', gb = b.grade ?? 'Z';
      final c = ga.compareTo(gb);
      return c != 0 ? c : ((a.km - (lo + hi) / 2).abs()).compareTo((b.km - (lo + hi) / 2).abs());
    });
    final fin = [for (final b in keep) b.fois(nbTours)];
    warn = note;
    if (!mounted) return;
    setState(() {
      res = fin;
      busy = false;
      status = '';
    });
  }

  Future<void> go(Boucle b, int n) async {
    var pts = b.pts;
    final me = await here();
    if (me != null) {
      try {
        pts = await routeFromHere(b.pts, me);
      } catch (_) {}
    }
    if (!mounted) return;
    Navigator.push(context, MaterialPageRoute(builder: (_) => LiveScreen(
          run: Run(id: '', organizer: '', date: DateTime.now(), slot: '', km: lengthKm(pts), level: '', ids: <String>{}, joined: true),
          startAt: DateTime.now().add(const Duration(seconds: 5)),
          preset: pts,
          title: 'Boucle $n',
          seance: widget.seance,
        )));
  }

  void open(Boucle b, int n) {
    final g = b.grade;
    Navigator.push(context, MaterialPageRoute(builder: (_) => Scaffold(
          appBar: AppBar(title: Text('Boucle $n · ${b.km.toStringAsFixed(1).replaceAll('.', ',')} km', style: const TextStyle(fontWeight: FontWeight.w700))),
          body: Column(children: [
            Expanded(child: ApercuRelief(points: b.pts, km: b.km)),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(color: gradeColor(g), borderRadius: BorderRadius.circular(999)),
                      child: Text(gradeText(g), style: TextStyle(color: gradeInk(g), fontWeight: FontWeight.w800, fontSize: 13)),
                    ),
                    const SizedBox(width: 10),
                    const Expanded(child: Text('Appuie sur Play, ou glisse la barre avec ton doigt pour avancer et reculer.', style: TextStyle(color: kMuted, fontSize: 12.5))),
                  ]),
                  const SizedBox(height: 8),
                  stats(b),
                  if (b.nouvelles.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text('Nouvelles rues : ${b.nouvelles.join(', ')}', maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, height: 1.3)),
                  ],
                  const SizedBox(height: 10),
                  repart(b),
                  const SizedBox(height: 6),
                  if (g == null) Text(busy ? 'Calcul des chemins et des routes…' : 'Chemins et routes indisponibles : relance la recherche.${_mapErr.trim().isEmpty ? '' : ' (code ${_mapErr.trim()})'}', style: const TextStyle(color: kMuted, height: 1.3)),
                  const SizedBox(height: 10),
                  SizedBox(width: double.infinity, child: FilledButton.icon(onPressed: () => go(b, n), icon: const Icon(Icons.directions_run), label: const Text('Courir cette boucle'))),
                ]),
              ),
            ),
          ]),
        )));
  }

  Color gradeColor(String? g) => g == 'A' ? const Color(0xFF2E9E4F) : g == 'B' ? const Color(0xFFFFC83D) : g == 'C' ? const Color(0xFFD13B2E) : kMuted;

  /// Texte foncé sur le jaune, blanc sur les autres couleurs
  Color gradeInk(String? g) => g == 'B' ? kAsphalt : Colors.white;

  String gradeText(String? g) => g == 'A' ? 'Très calme' : g == 'B' ? 'Plutôt calme' : g == 'C' ? 'Routes passantes' : 'Trafic inconnu';

  Widget stats(Boucle b) {
    final df = _diff(b);
    final col = df == 'Facile' ? Colors.green : df == 'Moyen' ? Colors.orange : Colors.red;
    Widget chip(IconData i, String t, Color c) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          decoration: BoxDecoration(color: c.withOpacity(.12), borderRadius: BorderRadius.circular(999)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(i, size: 15, color: c), const SizedBox(width: 4), Text(t, style: TextStyle(color: c, fontWeight: FontWeight.w800, fontSize: 13))]),
        );
    final est = estimate(b.km);
    return Wrap(spacing: 6, runSpacing: 6, children: [
      if (b.nouvelles.isNotEmpty) chip(Icons.add_location_alt, '+${b.nouvelles.length} rue${b.nouvelles.length > 1 ? 's' : ''}', kOrange),
      if (b.tours > 1) chip(Icons.repeat, '${b.tours} tours', kMuted),
      if (df != null) chip(Icons.speed, df, col),
      if (b.dplus != null) chip(Icons.terrain, '+${b.dplus!.round()} m', kMuted),
      if (est.isNotEmpty) chip(Icons.timer_outlined, est.replaceAll('⏱ ', ''), kMuted),
    ]);
  }

  /// Répartition du trajet : chemins / routes calmes / routes passantes
  Widget repart(Boucle b) {
    if (b.grade == null) return const SizedBox();
    final ch = b.nature.clamp(0.0, 1.0).toDouble();
    final pa = b.passantes.clamp(0.0, 1.0 - ch).toDouble();
    final ca = (1 - ch - pa).clamp(0.0, 1.0).toDouble();
    const cc = Color(0xFF2E9E5B), cr = Color(0xFF8E9AAF), cp = Color(0xFFE0483C);
    int pc(double v) => (v * 100).round();
    Widget leg(Color c, String t) => Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 10, height: 10, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3))),
          const SizedBox(width: 5),
          Text(t, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
        ]);
    int fx(double v) => math.max(1, (v * 1000).round());
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: SizedBox(height: 10, child: Row(children: [
          if (ch > 0) Expanded(flex: fx(ch), child: Container(color: cc)),
          if (ca > 0) Expanded(flex: fx(ca), child: Container(color: cr)),
          if (pa > 0) Expanded(flex: fx(pa), child: Container(color: cp)),
        ])),
      ),
      const SizedBox(height: 6),
      Wrap(spacing: 12, runSpacing: 4, children: [
        leg(cc, 'Chemins ${pc(ch)} %'),
        leg(cr, 'Routes calmes ${pc(ca)} %'),
        leg(cp, 'Routes passantes ${pc(pa)} %'),
        if (b.bordPts.isNotEmpty) leg(cp, 'Au bord d’une route ${(b.bord * b.km * 1000 / 50).round() * 50} m'),
        if (b.prive > _maxPrive) leg(const Color(0xFF6B4BA3), 'Voie privée ou site d’usine ${b.prive.round()} m'),
        if (b.pop >= .15) leg(const Color(0xFFEC6A33), 'Sentiers fréquentés ${pc(b.pop)} %'),
      ]),
    ]);
  }

  Widget card(Boucle b, int n) {
    final g = b.grade;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Glass(
        padding: EdgeInsets.zero,
        // toute la carte s'ouvre : le plan comme les infos dessous
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => open(b, n),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Stack(children: [
              IgnorePointer(child: SatMap(points: b.pts, height: 150)),
              Positioned(right: 10, bottom: 10, child: Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5), decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(999)), child: const Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.zoom_out_map, size: 14, color: Colors.white), SizedBox(width: 5), Text('Voir en grand', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700))]))),
            ]),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text('Boucle $n · ${b.km.toStringAsFixed(1).replaceAll('.', ',')} km', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800))),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(color: gradeColor(g), borderRadius: BorderRadius.circular(999)),
                  child: Text(gradeText(g), style: TextStyle(color: gradeInk(g), fontWeight: FontWeight.w800, fontSize: 13)),
                ),
              ]),
              const SizedBox(height: 8),
              stats(b),
              const SizedBox(height: 10),
              repart(b),
              const SizedBox(height: 8),
              if (g == null) Text(busy ? 'Calcul des chemins et des routes…' : 'Chemins et routes indisponibles : relance la recherche.${_mapErr.trim().isEmpty ? '' : ' (code ${_mapErr.trim()})'}', style: const TextStyle(color: kMuted, height: 1.3)),
              const SizedBox(height: 10),
              SizedBox(width: double.infinity, child: FilledButton.icon(onPressed: () => go(b, n), icon: const Icon(Icons.directions_run), label: const Text('Courir cette boucle'))),
            ]),
          ),
        ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    String f1(double v) => v.toStringAsFixed(1).replaceAll('.', ',').replaceAll(',0', '');
    final label = byTime ? '${minR.start.round()} à ${minR.end.round()} min (≈ ${f1(kLo)}–${f1(kHi)} km)' : '${f1(kmR.start)} à ${f1(kmR.end)} km';
    return Scaffold(
      appBar: AppBar(title: const Text('Créer ma boucle', style: TextStyle(fontWeight: FontWeight.w700)), actions: [IconButton(tooltip: 'Voir comment faire', icon: const Icon(Icons.help_outline), onPressed: () => showBoucleVideo(context))]),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Glass(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Départ', style: TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            startChoice(
              on: useHome,
              icon: Icons.home,
              title: 'Chez moi',
              sub: home == null ? 'Touche ici pour taper ton adresse' : (homeLabel ?? 'Position enregistrée, sans adresse'),
              onTap: () => home == null ? editHome() : setState(() => useHome = true),
              trailing: home == null ? const Icon(Icons.chevron_right) : TextButton(onPressed: editHome, child: Text(homeLabel == null ? 'Taper' : 'Modifier', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15))),
            ),
            const SizedBox(height: 8),
            startChoice(
              on: !useHome,
              icon: Icons.my_location,
              title: 'Là où je suis',
              sub: 'Ma position GPS au moment de chercher',
              onTap: () => setState(() => useHome = false),
            ),
            const SizedBox(height: 14),
            const Text('Terrain', style: TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            for (final (v, ic, t, d) in const [
              (0, Icons.shuffle, 'Peu importe', 'Rues et chemins mélangés'),
              (3, Icons.holiday_village, 'Rues du village', 'Sans sortir du village, bien pour une nocturne'),
              (4, Icons.explore, 'Mes rues manquantes', 'Passe par les rues de Porcelette que tu n\u2019as pas encore courues'),
              (1, Icons.add_road, 'Rues et pistes cyclables', 'Sur le goudron, peut aller aux villages voisins'),
              (2, Icons.forest, 'Chemins', 'Forêt et champs'),
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: startChoice(on: terrain == v, icon: ic, title: t, sub: d, onTap: () => setState(() => terrain = v)),
              ),
            const SizedBox(height: 6),
            Row(children: [
              ChoiceChip(label: const Text('Distance'), selected: !byTime, onSelected: (_) => setState(() => byTime = false)),
              const SizedBox(width: 8),
              ChoiceChip(label: const Text('Durée'), selected: byTime, onSelected: (_) => setState(() => byTime = true)),
              const Spacer(),
              Text(label, style: const TextStyle(fontWeight: FontWeight.w800)),
            ]),
            if (!byTime) RangeSlider(values: kmR, min: 2, max: 24, divisions: 44, labels: RangeLabels(f1(kmR.start), f1(kmR.end)), onChanged: (v) => setState(() => kmR = v)),
            if (byTime) RangeSlider(values: minR, min: 15, max: 120, divisions: 21, labels: RangeLabels('${minR.start.round()} min', '${minR.end.round()} min'), onChanged: (v) => setState(() => minR = v)),
            if (byTime) Text(myPace == null ? 'Calculé avec une allure de 6’30 /km.' : 'Calculé avec ton allure récente.', style: const TextStyle(color: kMuted, fontSize: 12)),
            const SizedBox(height: 8),
            const Text('Nombre de tours', style: TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            Wrap(spacing: 8, children: [
              for (var n = 1; n <= 4; n++) ChoiceChip(label: Text(n == 1 ? '1 tour' : '$n tours'), selected: tours == n, onSelected: (_) => setState(() => tours = n)),
            ]),
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(tours == 1 ? 'Une seule grande boucle, sans la refaire.' : 'La même boucle $tours fois : ${f1(kLo / tours)} à ${f1(kHi / tours)} km par tour.', style: const TextStyle(color: kMuted, fontSize: 13)),
            ),
            const SizedBox(height: 12),
            SizedBox(width: double.infinity, child: FilledButton.icon(onPressed: busy ? null : search, icon: const Icon(Icons.loop), label: const Text('Chercher des boucles'))),
          ]),
        ),
        const SizedBox(height: 12),
        if (busy)
          Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Row(children: [const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)), const SizedBox(width: 10), Expanded(child: Text(status, style: const TextStyle(color: kMuted)))])),
        if ((nuit || village) && res.isNotEmpty && !busy) const Padding(padding: EdgeInsets.only(bottom: 8), child: Text('De nuit, même en ville : prends une frontale et un gilet réfléchissant. En forêt, pars à plusieurs.', style: TextStyle(color: kMuted, height: 1.3))),
        if (warn.isNotEmpty && !busy) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(warn, style: const TextStyle(color: kMuted))),
        for (var i = 0; i < res.length; i++) card(res[i], i + 1),
        if (searched && !busy && res.isEmpty && warn.isEmpty)
          const Padding(padding: EdgeInsets.all(20), child: Text('Aucune boucle trouvée. Essaie une autre distance, ou vérifie ta connexion.', textAlign: TextAlign.center, style: TextStyle(color: kMuted))),
        if (res.isNotEmpty && !busy)
          const Padding(
            padding: EdgeInsets.fromLTRB(4, 4, 4, 20),
            child: Text('Le niveau de trafic est une estimation d’après le type de routes (OpenStreetMap), pas le trafic en direct. Les voies privées, usines et parkings connus sont évités, mais la carte ne les connaît pas tous : si tu vois un panneau ou une barrière, fais demi-tour. Garde l’œil ouvert sur place, et porte une frontale ou du réfléchissant de nuit.', style: TextStyle(color: kMuted, fontSize: 12.5, height: 1.35)),
          ),
      ]),
    );
  }
}
