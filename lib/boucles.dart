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
  String? grade;
  double chemins = 0; // part du trajet sur chemins / voies piétonnes
  double passantes = 0; // part du trajet sur routes passantes
  double nature = 0; // part du trajet sur chemins non goudronnés
  double? dplus; // dénivelé positif en mètres (null = indisponible)
  double prive = 0; // mètres sur des voies signalées privées ou des allées de propriété (hors départ et arrivée)
  double pop = 0; // part du trajet sur sentiers balisés / très fréquentés par les coureurs et randonneurs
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

bool _similar(List<Boucle> l, Boucle b) {
  for (final o in l) {
    final inter = b.cells.where(o.cells.contains).length;
    if (b.cells.isNotEmpty && inter / b.cells.length > .7) return true;
  }
  return false;
}

/// Itinéraire à pied passant par plusieurs points
Future<(List<Pt>, double)?> _foot(List<Pt> w) async {
  for (var t = 0; t < 2; t++) {
    try {
      final c = HttpClient()..connectionTimeout = const Duration(seconds: 8);
      final q = w.map((p) => '${p.lon.toStringAsFixed(6)},${p.lat.toStringAsFixed(6)}').join(';');
      final r = await c.getUrl(Uri.parse('https://routing.openstreetmap.de/routed-foot/route/v1/driving/$q?overview=full&geometries=geojson'));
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
/// Enlève les culs-de-sac : quand le tracé revient aussitôt sur ses pas, on coupe l'aller-retour
List<Pt> _sansDemiTour(List<Pt> l) {
  final out = <Pt>[];
  for (final p in l) {
    if (out.isNotEmpty && _m(out.last, p) < 1) continue;
    if (out.length >= 2 && _m(out[out.length - 2], p) < 1) {
      out.removeLast();
      continue;
    }
    out.add(p);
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

Future<Boucle?> _loop(Pt home, double targetKm, double bearing) async {
  var r = targetKm * 1000 / (3 * 1.35);
  for (var it = 0; it < 3; it++) {
    final w = [home, _dest(home, bearing - math.pi / 6, r), _dest(home, bearing + math.pi / 6, r), home];
    final x = await _foot(w);
    if (x == null) return null;
    final pts = _sansDemiTour(x.$1);
    final km = _lenKm(pts);
    if (pts.length < 10 || km < .3) return null;
    final err = (km - targetKm).abs() / targetKm;
    if (err < .12 || it == 2) {
      if (err > .3) return null;
      return Boucle(pts, km, _backtrack(pts));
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
        'attributes': ['edge.length', 'edge.road_class', 'edge.use', 'edge.surface', 'edge.speed_limit'],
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
    for (final x in ((jsonDecode(body) as Map)['edges'] as List? ?? [])) {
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
    b.grade = _gradeOf(avg, b.passantes);
  }
}

class BouclesPage extends StatefulWidget {
  const BouclesPage({super.key});
  @override
  State<BouclesPage> createState() => _BouclesPageState();
}

class _BouclesPageState extends State<BouclesPage> {
  Pt? home;
  String? homeLabel;
  bool useHome = true;
  bool byTime = false;
  int terrain = 0; // 0 peu importe, 1 routes seulement, 2 chemins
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
    load();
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
    final lo = kLo, hi = kHi;
    setState(() {
      busy = true;
      searched = true;
      res = [];
      warn = '';
      status = 'Recherche des boucles…';
    });
    final base = math.Random().nextDouble() * math.pi * 2;
    final found = <Boucle>[];
    for (var k = 0; k < 6; k++) {
      final out = await Future.wait([for (var j = 0; j < 2; j++) _loop(s, lo + (hi - lo) * ((k * 2 + j) / 11), base + (k * 2 + j) * math.pi / 6)]);
      for (final b in out) {
        if (b != null && b.backtrack < .3 && b.km >= lo * .93 && b.km <= hi * 1.07 && !_similar(found, b)) found.add(b);
      }
      if (!mounted) return;
      setState(() {
        res = List.of(found);
        status = 'Recherche des boucles… ${found.length} trouvée${found.length > 1 ? 's' : ''}';
      });
    }
    if (!mounted) return;
    setState(() => status = 'Calcul des chemins, du trafic et du dénivelé…');
    _mapErr = '';
    try {
      await _rate(found);
    } catch (_) {}
    try {
      await _elev(found);
    } catch (_) {}
    // on écarte les boucles qui passent par des voies privées
    final ok = found.where((b) => b.prive <= _maxPrive).toList();
    var note = '';
    if (ok.isEmpty && found.isNotEmpty) {
      note = 'Toutes ces boucles passent par une voie privée, une usine ou un parking. Essaie une autre distance ou un autre départ.';
      ok.addAll(found);
    }
    var keep = ok;
    if (terrain == 1) {
      final r = ok.where((b) => b.grade == null || b.nature < .06).toList();
      if (r.isNotEmpty) {
        keep = r;
      } else if (ok.isNotEmpty) {
        note = '${note.isEmpty ? '' : '$note '}Aucune boucle 100 % route ici : ce sont les moins boisées.';
        keep = [...ok]..sort((a, b) => a.nature.compareTo(b.nature));
      }
    } else if (terrain == 2) {
      keep = [...ok]..sort((a, b) => (b.pop + b.nature * .6).compareTo(a.pop + a.nature * .6));
    }
    if (terrain != 2) keep.sort((a, b) {
      final ga = a.grade ?? 'Z', gb = b.grade ?? 'Z';
      final c = ga.compareTo(gb);
      return c != 0 ? c : ((a.km - (lo + hi) / 2).abs()).compareTo((b.km - (lo + hi) / 2).abs());
    });
    final fin = List<Boucle>.of(keep);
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
        )));
  }

  void open(Boucle b, int n) {
    final g = b.grade;
    Navigator.push(context, MaterialPageRoute(builder: (_) => Scaffold(
          appBar: AppBar(title: Text('Boucle $n · ${b.km.toStringAsFixed(1).replaceAll('.', ',')} km', style: const TextStyle(fontWeight: FontWeight.w700))),
          body: Column(children: [
            Expanded(child: LayoutBuilder(builder: (c, k) => SatMap(points: b.pts, height: k.maxHeight, start: b.pts.first))),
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
                    const Expanded(child: Text('Zoome et déplace la carte avec les doigts pour voir le parcours.', style: TextStyle(color: kMuted, fontSize: 12.5))),
                  ]),
                  const SizedBox(height: 8),
                  stats(b),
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
            Wrap(spacing: 8, children: [
              ChoiceChip(label: const Text('🛣 Routes seulement'), selected: terrain == 1, onSelected: (_) => setState(() => terrain = 1)),
              ChoiceChip(label: const Text('🌳 Chemins'), selected: terrain == 2, onSelected: (_) => setState(() => terrain = 2)),
              ChoiceChip(label: const Text('Peu importe'), selected: terrain == 0, onSelected: (_) => setState(() => terrain = 0)),
            ]),
            const SizedBox(height: 14),
            Row(children: [
              ChoiceChip(label: const Text('Distance'), selected: !byTime, onSelected: (_) => setState(() => byTime = false)),
              const SizedBox(width: 8),
              ChoiceChip(label: const Text('Durée'), selected: byTime, onSelected: (_) => setState(() => byTime = true)),
              const Spacer(),
              Text(label, style: const TextStyle(fontWeight: FontWeight.w800)),
            ]),
            if (!byTime) RangeSlider(values: kmR, min: 2, max: 20, divisions: 36, labels: RangeLabels(f1(kmR.start), f1(kmR.end)), onChanged: (v) => setState(() => kmR = v)),
            if (byTime) RangeSlider(values: minR, min: 15, max: 120, divisions: 21, labels: RangeLabels('${minR.start.round()} min', '${minR.end.round()} min'), onChanged: (v) => setState(() => minR = v)),
            if (byTime) Text(myPace == null ? 'Calculé avec une allure de 6’30 /km.' : 'Calculé avec ton allure récente.', style: const TextStyle(color: kMuted, fontSize: 12)),
            const SizedBox(height: 8),
            SizedBox(width: double.infinity, child: FilledButton.icon(onPressed: busy ? null : search, icon: const Icon(Icons.loop), label: const Text('Chercher des boucles'))),
          ]),
        ),
        const SizedBox(height: 12),
        if (busy)
          Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Row(children: [const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)), const SizedBox(width: 10), Expanded(child: Text(status, style: const TextStyle(color: kMuted)))])),
        if (warn.isNotEmpty && !busy) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(warn, style: const TextStyle(color: kMuted))),
        for (var i = 0; i < res.length; i++) card(res[i], i + 1),
        if (searched && !busy && res.isEmpty)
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
