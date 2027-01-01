import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'gpx.dart';
import 'look.dart';
import 'main.dart' show kMuted;

/// Une montée du tracé, en mètres depuis le départ
class Montee {
  const Montee(this.debut, this.fin, this.gain);
  final double debut, fin, gain;
  double get long => fin - debut;

  /// Pente moyenne en %
  double get pente => long <= 0 ? 0 : gain / long * 100;

  /// Pour comparer : une côte est dure si elle monte beaucoup, et si elle est raide
  double get durete => gain * pente;
}

/// Altitude le long d'un tracé, lissée, avec ses montées
class Relief {
  Relief._(this.pas, this.y, this.total, this.montees, this.dplus, this.dmoins);
  final double pas, total;
  final List<double> y;
  final List<Montee> montees;
  final int dplus, dmoins;

  /// [x] : mètres depuis le départ, [alt] : altitude au même point. Null s'il n'y a pas assez de points
  static Relief? de(List<double> x, List<double> alt) {
    if (x.length < 4 || x.length != alt.length || x.last < 300) return null;
    final total = x.last, n = math.max(12, math.min(400, (total / 25).round())), pas = total / n;
    final brut = <double>[];
    var j = 0;
    for (var i = 0; i <= n; i++) {
      final d = math.min(total, i * pas);
      while (j < x.length - 2 && x[j + 1] < d) {
        j++;
      }
      final e = x[j + 1] - x[j], t = e <= 0 ? 0.0 : ((d - x[j]) / e).clamp(0.0, 1.0);
      brut.add(alt[j] + (alt[j + 1] - alt[j]) * t);
    }
    // moyenne sur une centaine de mètres : le bruit du GPS ne compte pas comme une côte
    final k = math.max(1, (50 / pas).round());
    final y = <double>[
      for (var i = 0; i < brut.length; i++)
        () {
          var s = 0.0, p = 0.0;
          for (var q = math.max(0, i - k); q <= math.min(brut.length - 1, i + k); q++) {
            final w = k + 1.0 - (q - i).abs();
            s += brut[q] * w;
            p += w;
          }
          return s / p;
        }(),
    ];
    var up = 0.0, down = 0.0, ref = y.first;
    for (final a in y) {
      if (a - ref >= 2) {
        up += a - ref;
        ref = a;
      } else if (ref - a >= 2) {
        down += ref - a;
        ref = a;
      }
    }
    return Relief._(pas, y, total, _cherche(y, pas), up.round(), down.round());
  }

  static List<Montee> _cherche(List<double> y, double pas) {
    final out = <Montee>[];
    final saut = math.max(1, (50 / pas).round()), trou = math.max(1, (150 / pas).round());
    void note(int a, int b) {
      final m = Montee(a * pas, b * pas, y[b] - y[a]);
      if (m.gain >= 8 && m.pente >= 2.5) out.add(m);
    }

    // un long plat coupe la côte en deux ; le faux plat avant et après n'en fait pas partie
    void garde(int a, int b, [int? ecart]) {
      final e = ecart ?? trou;
      void tente(int i, int j) {
        final g = y[j] - y[i], l = (j - i) * pas;
        // un replat au milieu adoucit trop la moyenne : on cherche les vraies côtes de chaque côté
        if (g >= 8 && l > 0 && g / l < .025 && e > 1) return garde(i, j, e ~/ 2);
        note(i, j);
      }

      int? de, a2;
      for (var i = a; i < b; i++) {
        final g = math.max(a, i - saut ~/ 2), h = math.min(b, g + saut);
        if (h <= g || (y[h] - y[g]) / ((h - g) * pas) < .015) continue;
        if (de != null && i - a2! > e) {
          tente(de, a2);
          de = null;
        }
        de ??= i;
        a2 = i + 1;
      }
      if (de != null) tente(de, a2!);
    }

    var bas = 0, haut = 0;
    for (var i = 1; i < y.length; i++) {
      if (y[i] > y[haut]) {
        haut = i;
      } else if (y[i] <= y[bas]) {
        if (haut > bas) garde(bas, haut);
        bas = haut = i;
      } else if (y[haut] - y[i] > math.max(4, (y[haut] - y[bas]) * .25)) {
        garde(bas, haut);
        bas = haut = i;
      }
    }
    if (haut > bas) garde(bas, haut);
    return out;
  }

  Montee? get plusDure => montees.isEmpty ? null : montees.reduce((a, b) => b.durete > a.durete ? b : a);
  double get altMax => y.reduce(math.max);

  double altitude(double d) {
    final q = (d / pas).clamp(0.0, y.length - 1.0), i = math.min(q.floor(), y.length - 2);
    return y[i] + (y[i + 1] - y[i]) * (q - i);
  }

  /// Pente en % autour de ce point
  double penteEn(double d) {
    final a = math.max(0.0, d - 40), b = math.min(total, d + 40);
    return b <= a ? 0 : (altitude(b) - altitude(a)) / (b - a) * 100;
  }
}

/// Relief à partir des altitudes enregistrées : points [lat, lon, altitude, …]
Relief? reliefEnregistre(List<List<double>> raw) {
  final x = <double>[], a = <double>[];
  var d = 0.0;
  for (var i = 0; i < raw.length; i++) {
    if (i > 0) d += metersBetween(Pt(raw[i - 1][0], raw[i - 1][1]), Pt(raw[i][0], raw[i][1]));
    if (raw[i].length > 2 && raw[i][2] != 0) {
      x.add(d);
      a.add(raw[i][2]);
    }
  }
  if (x.length < raw.length * .6 || x.isEmpty) return null;
  // le tout début peut manquer d'altitude : on prolonge la première et la dernière connues
  if (x.first > 0) {
    x.insert(0, 0);
    a.insert(0, a.first);
  }
  if (x.last < d) {
    x.add(d);
    a.add(a.last);
  }
  return Relief.de(x, a);
}

final _deja = <String, Relief>{};

/// Relief d'un tracé sans altitude (Open-Meteo) ; null hors connexion
Future<Relief?> reliefReseau(List<Pt> pts) async {
  if (pts.length < 2) return null;
  final cle = '${pts.length} ${pts.first.lat} ${pts.first.lon} ${pts[pts.length ~/ 2].lat} ${pts[pts.length ~/ 2].lon} ${pts.last.lat}';
  if (_deja[cle] != null) return _deja[cle];
  final c = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  try {
    final cum = <double>[0];
    for (var i = 1; i < pts.length; i++) {
      cum.add(cum.last + metersBetween(pts[i - 1], pts[i]));
    }
    final total = cum.last, n = (total / 45).round().clamp(8, 199);
    final x = <double>[], p = <Pt>[];
    var j = 0;
    for (var i = 0; i <= n; i++) {
      final d = total * i / n;
      while (j < pts.length - 2 && cum[j + 1] < d) {
        j++;
      }
      final e = cum[j + 1] - cum[j], t = e <= 0 ? 0.0 : ((d - cum[j]) / e).clamp(0.0, 1.0);
      x.add(d);
      p.add(Pt(pts[j].lat + (pts[j + 1].lat - pts[j].lat) * t, pts[j].lon + (pts[j + 1].lon - pts[j].lon) * t));
    }
    final alt = <double>[];
    // 100 points maximum par demande
    for (var i = 0; i < p.length; i += 100) {
      final l = p.sublist(i, math.min(p.length, i + 100));
      final la = l.map((q) => q.lat.toStringAsFixed(5)).join(','), lo = l.map((q) => q.lon.toStringAsFixed(5)).join(',');
      final r = await (await c.getUrl(Uri.parse('https://api.open-meteo.com/v1/elevation?latitude=$la&longitude=$lo'))).close().timeout(const Duration(seconds: 12));
      final b = jsonDecode(await r.transform(utf8.decoder).join()) as Map;
      alt.addAll([for (final v in b['elevation'] as List) (v as num).toDouble()]);
    }
    final r = Relief.de(x, alt);
    if (r != null) _deja[cle] = r;
    return r;
  } catch (_) {
    return null;
  } finally {
    c.close();
  }
}

/// Vert : plat ou descente. Rouge de plus en plus foncé : ça monte (l'orange est déjà la couleur du tracé)
Color couleurPente(double p) => p < 2.5 ? const Color(0xFF3FAE6A) : p < 6 ? const Color(0xFFE5383B) : p < 10 ? const Color(0xFFB01E28) : const Color(0xFF6F0F18);

String _v(double x) => x.toStringAsFixed(1).replaceAll('.', ',');
int _dix(double x) => (x / 10).round() * 10;

/// Annonces vocales des côtes pendant la course
class AnnonceMontees {
  AnnonceMontees(this.r, double longueur) : e = r.total <= 0 ? 1 : longueur / r.total;
  final Relief r;

  /// Le guidage et le relief ne mesurent pas le tracé exactement pareil
  final double e;
  final dites = <int>{}, finies = <int>{};
  double ou(double d) => d * e;

  /// Au départ : ce qui attend le coureur
  String get resume {
    final m = r.plusDure;
    if (m == null) return 'Ton parcours est plutôt plat.';
    final n = r.montees.length;
    return '${n == 1 ? 'Ton parcours a une montée. Elle' : 'Ton parcours a $n montées. La plus dure'} commence au kilomètre ${_v(ou(m.debut) / 1000)} : ${m.gain.round()} mètres de dénivelé sur ${_dix(ou(m.long))} mètres.';
  }

  /// [d] : mètres parcourus sur le tracé. Renvoie la phrase à dire, s'il y en a une
  String? tick(double d) {
    for (var i = 0; i < r.montees.length; i++) {
      final m = r.montees[i], a = ou(m.debut), b = ou(m.fin), dure = identical(m, r.plusDure);
      if (!dites.contains(i) && d >= a - 150) {
        dites.add(i);
        if (d > a + (b - a) * .4) {
          finies.add(i); // rejointe trop tard pour l'annoncer
          continue;
        }
        final quand = a - d > 30 ? 'Dans ${_dix(a - d)} mètres' : 'Maintenant';
        final quoi = '${_dix(b - a)} mètres de montée, ${m.gain.round()} mètres de dénivelé, pente ${m.pente.round()} pour cent';
        return dure && r.montees.length > 1 ? '$quand, la montée la plus dure du parcours. $quoi. Petites foulées, garde du souffle.' : '$quand, ça monte. $quoi.';
      }
      if (dites.contains(i) && !finies.contains(i) && d >= b - 10) {
        finies.add(i);
        return dure && r.montees.length > 1 ? 'Bravo, la montée la plus dure est derrière toi.' : 'Fin de la montée, récupère.';
      }
    }
    return null;
  }

  /// À l'écran : la montée en cours ou la prochaine à moins de 500 m
  String? affiche(double d) {
    for (final m in r.montees) {
      final a = ou(m.debut), b = ou(m.fin);
      if (d >= a && d < b) return '⛰ Encore ${_dix(b - d)} m de montée';
      if (d < a && a - d <= 500) return '⛰ Montée dans ${_dix(a - d)} m · +${m.gain.round()} m';
    }
    return null;
  }
}

/// Profil du parcours : on glisse le doigt dessus et la carte montre l'endroit
class ReliefCarte extends StatelessWidget {
  const ReliefCarte({super.key, required this.relief, required this.curseur, this.dplus, this.liste = true, this.hauteur = 120});
  final Relief relief;

  /// Endroit choisi, de 0 (départ) à 1 (arrivée) ; null : aucun
  final ValueNotifier<double?> curseur;

  /// Dénivelé mesuré par la montre, s'il existe
  final int? dplus;
  final bool liste;
  final double hauteur;

  @override
  Widget build(BuildContext context) {
    final dure = relief.plusDure;
    return ValueListenableBuilder<double?>(
      valueListenable: curseur,
      builder: (context, v, _) {
        final d = v == null ? null : v * relief.total, p = d == null ? 0.0 : relief.penteEn(d);
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.terrain, color: kYellow, size: 22),
            const SizedBox(width: 6),
            Expanded(child: Text('Dénivelé +${dplus ?? relief.dplus} m', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17))),
          ]),
          const SizedBox(height: 2),
          Text(
            d == null
                ? 'Glisse ton doigt sur la courbe pour voir l\u2019endroit sur la carte.'
                : 'Km ${_v(d / 1000)} · ${relief.altitude(d).round()} m · ${p >= 1.5 ? 'ça monte à ${p.round()} %' : p <= -1.5 ? 'ça descend à ${(-p).round()} %' : 'plat'}',
            style: TextStyle(fontSize: 15, height: 1.3, fontWeight: d == null ? FontWeight.w400 : FontWeight.w800, color: d == null ? kMuted : (p >= 1.5 ? couleurPente(p) : null)),
          ),
          const SizedBox(height: 6),
          LayoutBuilder(builder: (_, k) {
            void pose(double x) => curseur.value = (x / k.maxWidth).clamp(0.0, 1.0).toDouble();
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (e) => pose(e.localPosition.dx),
              onHorizontalDragStart: (e) => pose(e.localPosition.dx),
              onHorizontalDragUpdate: (e) => pose(e.localPosition.dx),
              child: CustomPaint(size: Size(k.maxWidth, hauteur), painter: _ReliefPeintre(relief, v, Theme.of(context).brightness == Brightness.dark)),
            );
          }),
          if (liste && relief.montees.isEmpty) const Padding(padding: EdgeInsets.only(top: 6), child: Text('Pas de vraie montée sur ce tracé.', style: TextStyle(fontSize: 15, color: kMuted))),
          if (liste)
            for (final m in relief.montees)
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => curseur.value = ((m.debut + m.fin) / 2 / relief.total).clamp(0.0, 1.0).toDouble(),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  child: Row(children: [
                    Container(width: 12, height: 12, decoration: BoxDecoration(color: couleurPente(m.pente), shape: BoxShape.circle)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text('Km ${_v(m.debut / 1000)} à ${_v(m.fin / 1000)} : +${m.gain.round()} m, ${m.pente.round()} %${identical(m, dure) && relief.montees.length > 1 ? ' · la plus dure' : ''}', style: TextStyle(fontSize: 16, fontWeight: identical(m, dure) ? FontWeight.w800 : FontWeight.w600)),
                    ),
                  ]),
                ),
              ),
        ]);
      },
    );
  }
}

class _ReliefPeintre extends CustomPainter {
  _ReliefPeintre(this.r, this.v, this.nuit);
  final Relief r;
  final double? v;
  final bool nuit;

  @override
  void paint(Canvas c, Size s) {
    const bas = 18.0;
    final h = s.height - bas, lo = r.y.reduce(math.min), hi = r.y.reduce(math.max);
    // au moins 30 m d'écart à l'échelle : un parcours plat doit avoir l'air plat
    final e = math.max(30.0, hi - lo) * 1.15;
    double py(double a) => h - (a - lo) / e * h * .95 - 3;
    double px(double d) => d / r.total * s.width;
    final n = r.y.length - 1;
    for (var i = 0; i < n; i++) {
      final x0 = px(i * r.pas), x1 = px((i + 1) * r.pas), d = (i + .5) * r.pas;
      final enCote = r.montees.any((m) => d >= m.debut && d <= m.fin);
      final col = enCote ? couleurPente(math.max(2.5, r.penteEn(d))) : const Color(0xFF3FAE6A);
      c.drawPath(
        Path()
          ..moveTo(x0, h)
          ..lineTo(x0, py(r.y[i]))
          ..lineTo(x1, py(r.y[i + 1]))
          ..lineTo(x1, h)
          ..close(),
        Paint()
          ..isAntiAlias = false // pas de rayures entre les tranches
          ..color = col.withValues(alpha: enCote ? .7 : .35),
      );
      c.drawLine(Offset(x0, py(r.y[i])), Offset(x1, py(r.y[i + 1])), Paint()
        ..color = col
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round);
    }
    void txt(String t, double x, double y, {bool droite = false}) {
      final tp = TextPainter(text: TextSpan(text: t, style: const TextStyle(color: kMuted, fontSize: 12)), textDirection: TextDirection.ltr)..layout();
      tp.paint(c, Offset((droite ? x - tp.width : x - tp.width / 2).clamp(0.0, math.max(0.0, s.width - tp.width)), y));
    }

    final km = r.total / 1000, saut = km <= 6 ? 1 : km <= 14 ? 2 : 5;
    for (var k = saut; k < km - saut * .35; k += saut) {
      txt('$k', px(k * 1000.0), h + 3);
    }
    txt('0', 0, h + 3);
    txt('${_v(km)} km', s.width, h + 3, droite: true);
    final q = v;
    if (q != null) {
      final x = q * s.width, y = py(r.altitude(q * r.total)), col = nuit ? Colors.white : const Color(0xFF2A2D32);
      c.drawLine(Offset(x, 0), Offset(x, h), Paint()
        ..color = col
        ..strokeWidth = 1.5);
      c.drawCircle(Offset(x, y), 7, Paint()..color = Colors.white);
      c.drawCircle(Offset(x, y), 5, Paint()..color = kYellow);
    }
  }

  @override
  bool shouldRepaint(_ReliefPeintre o) => o.v != v || o.r != r || o.nuit != nuit;
}
