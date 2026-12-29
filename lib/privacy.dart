import 'package:shared_preferences/shared_preferences.dart';
import 'gpx.dart';
import 'prefs.dart';
import 'social.dart' show me;

/// Distance masquée au départ et à l'arrivée sur les sorties des autres coureurs
const kHideMeters = 200.0;

/// Retire le début et la fin du tracé (domicile, point de départ habituel).
/// Pour un tracé très court, on masque au plus un tiers de chaque côté.
List<Pt> hideEnds(List<Pt> p, {double meters = kHideMeters}) {
  if (p.length < 4) return p;
  final cum = <double>[0];
  for (var i = 1; i < p.length; i++) {
    cum.add(cum.last + metersBetween(p[i - 1], p[i]));
  }
  final total = cum.last;
  if (total <= 0) return p;
  final m = total / 3 < meters ? total / 3 : meters;
  // on coupe tant qu'on est à moins de 200 m du départ (à vol d'oiseau), sans dépasser un tiers du tracé
  var a = 0;
  while (a < p.length - 1 && cum[a] < total / 3 && (cum[a] < m || metersBetween(p.first, p[a]) < m)) {
    a++;
  }
  var b = p.length - 1;
  while (b > a && total - cum[b] < total / 3 && (total - cum[b] < m || metersBetween(p.last, p[b]) < m)) {
    b--;
  }
  if (b - a < 1) return p;
  return p.sublist(a, b + 1);
}

/// Tracé à afficher : le mien en entier, celui des autres sans départ ni arrivée
List<Pt> shownTrace(List<Pt> t, String? ownerId, {bool showEnds = false}) {
  if (ownerId != null && ownerId == me?.id) return t;
  if (showEnds) return t; // l'auteur a choisi de montrer son départ (ex. parking public)
  return hideEnds(t);
}

/// Tracé à enregistrer pour tout le village : sans le départ ni l'arrivée, sauf si on a coupé le floutage
List<Pt> tracePublique(List<Pt> t) => Prefs.blurEnds.value ? hideEnds(t) : t;

/// Vrai si ce point est tout près du domicile enregistré (et que le floutage est actif)
Future<bool> presDeChezMoi(Pt p) async {
  if (!Prefs.blurEnds.value) return false;
  try {
    final s = await SharedPreferences.getInstance();
    final la = s.getDouble('home_lat'), lo = s.getDouble('home_lon');
    return la != null && lo != null && metersBetween(p, Pt(la, lo)) < kHideMeters;
  } catch (_) {
    return false;
  }
}

/// Position arrondie à quelques centaines de mètres : assez pour l'heure d'arrivée, pas pour trouver la maison
Pt approx(Pt p) => Pt((p.lat * 200).round() / 200, (p.lon * 200).round() / 200);
