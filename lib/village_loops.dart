import 'dart:math' as math;
import 'gpx.dart';

/// Une rue du village (données OpenStreetMap)
class Rue {
  const Rue(this.nodes, this.pts, this.facteur);
  final List<int> nodes;
  final List<Pt> pts;

  /// 1 = rue calme ; plus la rue est passante, plus on l'évite
  final double facteur;
}

class TourVillage {
  const TourVillage(this.pts, this.km, this.repete, [this.neuf = 0]);
  final List<Pt> pts;
  final double km;

  /// part du tour courue deux fois au même endroit
  final double repete;

  /// mètres de rues pas encore parcourues
  final double neuf;
}

class _Arc {
  const _Arc(this.to, this.len, this.f, this.id);
  final int to, id;
  final double len, f;
}

double _dist(Pt a, Pt b) {
  final dy = (a.lat - b.lat) * 111320, dx = (a.lon - b.lon) * 111320 * math.cos(a.lat * math.pi / 180);
  return math.sqrt(dx * dx + dy * dy);
}

/// Boucles qui restent dans les rues données, sans impasse. Calcul fait sur le téléphone.
/// [manque] : points des rues pas encore parcourues ; la boucle va alors les chercher, impasses comprises.
Future<List<TourVillage>> toursVillage(Pt depart, List<Rue> rues, double lo, double hi, {int essais = 210, int? graine, List<Pt> manque = const []}) async {
  final at = <int, Pt>{};
  final g = <int, List<_Arc>>{};
  var nb = 0;
  for (final r in rues) {
    for (var i = 1; i < r.nodes.length && i < r.pts.length; i++) {
      final a = r.nodes[i - 1], b = r.nodes[i];
      if (a == b) continue;
      at[a] = r.pts[i - 1];
      at[b] = r.pts[i];
      final len = _dist(r.pts[i - 1], r.pts[i]);
      g.putIfAbsent(a, () => []).add(_Arc(b, len, r.facteur, nb));
      g.putIfAbsent(b, () => []).add(_Arc(a, len, r.facteur, nb));
      nb++;
    }
  }
  if (g.isEmpty) return const [];

  // groupe de rues reliées entre elles le plus long, parmi celles qui passent près du départ
  final vu = <int>{};
  Set<int>? zone;
  int? start;
  var plusLong = 0.0;
  for (final n0 in g.keys) {
    if (vu.contains(n0)) continue;
    final comp = <int>{n0};
    final pile = <int>[n0];
    var len = 0.0, best = 400.0;
    int? near;
    while (pile.isNotEmpty) {
      final n = pile.removeLast();
      final d = _dist(at[n]!, depart);
      if (d < best) {
        best = d;
        near = n;
      }
      for (final a in g[n]!) {
        len += a.len;
        if (comp.add(a.to)) pile.add(a.to);
      }
    }
    vu.addAll(comp);
    if (near != null && len > plusLong) {
      plusLong = len;
      zone = comp;
      start = near;
    }
  }
  if (zone == null || start == null) return const [];

  // on retire les impasses, sauf le bout de rue où l'on habite
  final deg = <int, int>{for (final n in zone) n: g[n]!.length};
  final morts = <int>{};
  final file = <int>[if (manque.isEmpty) for (final n in zone) if (deg[n]! <= 1 && n != start) n];
  while (file.isNotEmpty) {
    final n = file.removeLast();
    if (!morts.add(n)) continue;
    for (final a in g[n]!) {
      if (morts.contains(a.to)) continue;
      deg[a.to] = deg[a.to]! - 1;
      if (deg[a.to]! <= 1 && a.to != start) file.add(a.to);
    }
  }
  final libres = <int>[for (final n in zone) if (!morts.contains(n)) n];
  if (libres.length < 4) return const [];

  // tronçons de rues manquantes, et carrefours à viser
  final neufs = <int>{};
  final cibles = <int>{};
  if (manque.isNotEmpty) {
    for (final n in zone) {
      for (final a in g[n]!) {
        if (neufs.contains(a.id)) continue;
        final p = at[n]!, q = at[a.to]!;
        final mid = Pt((p.lat + q.lat) / 2, (p.lon + q.lon) / 2);
        if (manque.any((m) => _dist(m, mid) <= 15)) {
          neufs.add(a.id);
          cibles.addAll([n, a.to]);
        }
      }
    }
    if (neufs.isEmpty) return const [];
  }
  final viser = cibles.toList();

  final compte = <int, int>{};
  // plus court chemin, en évitant les rues déjà prises
  List<(int, _Arc)>? chemin(int de, int vers) {
    final cout = <int, double>{de: 0};
    final avant = <int, (int, _Arc)>{};
    final fini = <int>{};
    final tas = _Tas()..add(0, de);
    while (tas.isNotEmpty) {
      final n = tas.pop();
      if (n == vers) break;
      if (!fini.add(n)) continue;
      for (final a in g[n]!) {
        if (morts.contains(a.to) || fini.contains(a.to)) continue;
        final c = cout[n]! + a.len * a.f * (neufs.contains(a.id) && (compte[a.id] ?? 0) == 0 ? .4 : 1) * (1 + 8 * (compte[a.id] ?? 0));
        if (c < (cout[a.to] ?? double.infinity)) {
          cout[a.to] = c;
          avant[a.to] = (n, a);
          tas.add(c, a.to);
        }
      }
    }
    if (!avant.containsKey(vers)) return null;
    final out = <(int, _Arc)>[];
    var n = vers;
    while (n != de) {
      final p = avant[n]!;
      out.add(p);
      n = p.$1;
    }
    return out.reversed.toList();
  }

  final rnd = math.Random(graine);
  final res = <TourVillage>[];
  for (var t = 0; t < essais; t++) {
    if (t % 4 == 3) await Future<void>.delayed(Duration.zero); // l'écran reste fluide
    final nw = 2 + t % (hi > 5 ? 14 : 7); // plus de points de passage pour un long tour unique
    final w = [for (var i = 0; i < nw; i++) viser.isNotEmpty ? viser[rnd.nextInt(viser.length)] : libres[rnd.nextInt(libres.length)]]..removeWhere((n) => n == start);
    if (w.isEmpty) continue;
    // on tourne dans le même sens autour du milieu
    var cy = at[start]!.lat, cx = at[start]!.lon;
    for (final n in w) {
      cy += at[n]!.lat;
      cx += at[n]!.lon;
    }
    cy /= w.length + 1;
    cx /= w.length + 1;
    double ang(int n) => math.atan2(at[n]!.lat - cy, at[n]!.lon - cx);
    final a0 = ang(start);
    double rel(int n) => (ang(n) - a0) % (2 * math.pi);
    w.sort((a, b) => rel(a).compareTo(rel(b)));

    compte.clear();
    final arcs = <(int, _Arc)>[];
    var cur = start, ok = true;
    for (final n in [...w, start]) {
      if (n == cur) continue;
      final c = chemin(cur, n);
      if (c == null) {
        ok = false;
        break;
      }
      for (final x in c) {
        // demi-tour sur place : on annule l'aller au lieu de revenir
        if (arcs.isNotEmpty && arcs.last.$2.id == x.$2.id && !neufs.contains(x.$2.id)) {
          final v = arcs.removeLast();
          compte[v.$2.id] = compte[v.$2.id]! - 1;
        } else {
          arcs.add(x);
          compte[x.$2.id] = (compte[x.$2.id] ?? 0) + 1;
        }
      }
      cur = n;
    }
    if (!ok || arcs.length < 4) continue;
    var len = 0.0, rep = 0.0, neuf = 0.0;
    final deja = <int>{};
    for (final x in arcs) {
      len += x.$2.len;
      if (!deja.add(x.$2.id)) {
        rep += x.$2.len;
      } else if (neufs.contains(x.$2.id)) {
        neuf += x.$2.len;
      }
    }
    final km = len / 1000;
    if (km < .8 || rep / len > (manque.isEmpty ? .35 : .55)) continue;
    if (km < lo * .97 || km > hi * 1.03) continue;
    res.add(TourVillage([at[start]!, for (final x in arcs) at[x.$2.to]!], km, rep / len, neuf));
  }
  res.sort((a, b) => manque.isEmpty ? a.repete.compareTo(b.repete) : b.neuf.compareTo(a.neuf));
  return res;
}

class _Tas {
  final _c = <double>[];
  final _n = <int>[];
  bool get isNotEmpty => _c.isNotEmpty;
  void _swap(int i, int j) {
    final c = _c[i], n = _n[i];
    _c[i] = _c[j];
    _n[i] = _n[j];
    _c[j] = c;
    _n[j] = n;
  }

  void add(double c, int n) {
    _c.add(c);
    _n.add(n);
    var i = _c.length - 1;
    while (i > 0) {
      final p = (i - 1) ~/ 2;
      if (_c[p] <= _c[i]) break;
      _swap(i, p);
      i = p;
    }
  }

  int pop() {
    _swap(0, _c.length - 1);
    _c.removeLast();
    final n = _n.removeLast();
    var i = 0;
    while (true) {
      var m = i;
      for (final k in [2 * i + 1, 2 * i + 2]) {
        if (k < _c.length && _c[k] < _c[m]) m = k;
      }
      if (m == i) break;
      _swap(i, m);
      i = m;
    }
    return n;
  }
}
