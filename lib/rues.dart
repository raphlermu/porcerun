import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:shared_preferences/shared_preferences.dart';
import 'data.dart';
import 'securite.dart';

/// Rues de Porcelette déjà parcourues par moi (d'après le tracé de mes sorties)
class Rues {
  static int done = 0; // rues parcourues
  static int total = 0; // rues de Porcelette (OpenStreetMap)
  static String _key = '';
  static Map<String, List<List<double>>>? _streets;

  /// Rues du village (nom → points tous les ~20 m), gardées en mémoire du téléphone
  static Future<Map<String, List<List<double>>>> streets() async {
    if (_streets != null) return _streets!;
    final p = await SharedPreferences.getInstance();
    final cached = p.getString('rues_v2');
    if (cached != null) {
      try {
        final m = jsonDecode(cached) as Map<String, dynamic>;
        _streets = {for (final e in m.entries) e.key: [for (final q in e.value as List) [for (final v in q as List) (v as num).toDouble()]]};
        if (_streets!.isNotEmpty) return _streets!;
      } catch (_) {}
    }
    // commune repérée par son code Insee : jamais les rues des villages voisins
    final els = await _overpass('[out:json][timeout:40];area["ref:INSEE"="57550"]["boundary"="administrative"]->.a;way(area.a)["highway"]["name"]["highway"!~"^(motorway|motorway_link|trunk|trunk_link|proposed|construction|bus_guideway|raceway)\$"];out tags geom;');
    final out = <String, List<List<double>>>{};
    for (final w in els) {
      final name = '${(w['tags'] as Map?)?['name'] ?? ''}'.trim();
      final g = w['geometry'] as List?;
      if (name.isEmpty || g == null || g.length < 2) continue;
      final pts = out.putIfAbsent(name, () => []);
      for (var i = 0; i < g.length - 1; i++) {
        final a = g[i] as Map, b = g[i + 1] as Map;
        final la = (a['lat'] as num).toDouble(), lo = (a['lon'] as num).toDouble();
        final lb = (b['lat'] as num).toDouble(), ob = (b['lon'] as num).toDouble();
        final d = _dist(la, lo, lb, ob);
        final n = math.max(1, (d / 20).ceil());
        for (var k = 0; k < n; k++) {
          pts.add([la + (lb - la) * k / n, lo + (ob - lo) * k / n]);
        }
      }
      pts.add([(g.last as Map)['lat'] * 1.0, (g.last as Map)['lon'] * 1.0]);
    }
    if (out.isNotEmpty) {
      _streets = out;
      await p.setString('rues_v2', jsonEncode({for (final e in out.entries) e.key: [for (final q in e.value) [double.parse(q[0].toStringAsFixed(5)), double.parse(q[1].toStringAsFixed(5))]]}));
    }
    return out;
  }

  static Future<List<Map>> _overpass(String q) async {
    // le serveur principal est souvent surchargé : on essaie les suivants
    const hosts = ['https://overpass-api.de/api/interpreter', 'https://overpass.kumi.systems/api/interpreter', 'https://overpass.private.coffee/api/interpreter'];
    for (final h in hosts) {
      final c = HttpClient()..connectionTimeout = const Duration(seconds: 10);
      try {
        final rq = await c.postUrl(Uri.parse(h));
        rq.headers.set('User-Agent', 'Porcerun/1.0 (fr.raphael.runapp)'); // sans nom d'appli, le serveur refuse (406)
        rq.headers.contentType = ContentType('application', 'x-www-form-urlencoded', charset: 'utf-8');
        rq.write('data=${Uri.encodeQueryComponent(q)}');
        final rs = await rq.close().timeout(const Duration(seconds: 25));
        final body = await rs.transform(utf8.decoder).join().timeout(const Duration(seconds: 25));
        if (rs.statusCode != 200) continue;
        final els = [for (final x in ((jsonDecode(body) as Map)['elements'] as List? ?? [])) x as Map];
        if (els.isNotEmpty) return els;
      } catch (_) {
      } finally {
        c.close(force: true);
      }
    }
    return [];
  }

  static double _dist(double la, double lo, double lb, double ob) {
    final dy = (lb - la) * 111320, dx = (ob - lo) * 111320 * math.cos(la * math.pi / 180);
    return math.sqrt(dx * dx + dy * dy);
  }

  /// Recalcule (seulement si mes sorties ont changé)
  static Future<void> refresh() async {
    final uid = sb.auth.currentUser?.id;
    if (uid == null) return;
    final rows = await sb.from('activities').select('id,trace,created_at').eq('user_id', uid).not('trace', 'is', null);
    final key = '${rows.length}-${rows.isEmpty ? '' : rows.map((r) => '${r['created_at']}').reduce((a, b) => a.compareTo(b) > 0 ? a : b)}';
    if (key == _key && total > 0) return;
    final st = await streets();
    if (st.isEmpty) return;
    final complets = await mesTraces(); // avec le départ et l'arrivée
    final grid = _grille([for (final r in rows) if ((complets['${r['id']}'] ?? r['trace']) case final List t) t]);
    var n = 0;
    final reste = <String, (List<List<double>>, int, int)>{};
    for (final e in st.entries) {
      if (e.value.isEmpty) continue;
      final loin = [for (final s in e.value) if (!_pres(grid, s)) s];
      final hit = e.value.length - loin.length;
      if (hit / e.value.length >= 0.6) {
        n++;
      } else {
        reste[e.key] = (loin, hit, e.value.length);
      }
    }
    manquantes = reste;
    done = n;
    total = st.length;
    _key = key;
  }

  /// Rues pas encore parcourues : nom → (points à couvrir, points déjà couverts, points au total)
  static Map<String, (List<List<double>>, int, int)> manquantes = {};

  /// Rues manquantes qui seraient validées en courant ce trajet
  static List<String> gagnees(List<List<double>> trajet) {
    final grid = _grille([trajet]);
    return [
      for (final e in manquantes.entries)
        if ((e.value.$2 + e.value.$1.where((s) => _pres(grid, s)).length) / e.value.$3 >= 0.6) e.key,
    ];
  }

  static String _case(int i, int j) => '$i:$j';

  /// Points des tracés rangés par cases d'environ 45 m
  static Map<String, List<List<double>>> _grille(List<List> traces) {
    final grid = <String, List<List<double>>>{};
    for (final t in traces) {
      double? pa, po;
      for (final p in t) {
        if (p is! List || p.length < 2) continue;
        final la = (p[0] as num).toDouble(), lo = (p[1] as num).toDouble();
        // les longues sorties n'ont qu'un point tous les 20 à 50 m : on comble entre deux points
        final d = pa == null ? 0.0 : _dist(pa, po!, la, lo);
        final m = d > 15 && d < 150 ? (d / 15).ceil() : 1;
        for (var k = 1; k <= m; k++) {
          final x = m == 1 ? la : pa! + (la - pa) * k / m, y = m == 1 ? lo : po! + (lo - po) * k / m;
          grid.putIfAbsent(_case((x * 2500).floor(), (y * 1700).floor()), () => []).add([x, y]);
        }
        pa = la;
        po = lo;
      }
    }
    return grid;
  }

  /// Un de mes tracés passe-t-il à moins de 25 m de ce point ?
  static bool _pres(Map<String, List<List<double>>> grid, List<double> s) {
    final ci = (s[0] * 2500).floor(), cj = (s[1] * 1700).floor();
    for (var i = -1; i <= 1; i++) {
      for (var j = -1; j <= 1; j++) {
        for (final q in grid[_case(ci + i, cj + j)] ?? const <List<double>>[]) {
          if (_dist(s[0], s[1], q[0], q[1]) <= 25) return true;
        }
      }
    }
    return false;
  }
}
