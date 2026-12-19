import 'gpx.dart';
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
  var a = 0;
  while (a < p.length - 1 && cum[a] < m) {
    a++;
  }
  var b = p.length - 1;
  while (b > a && total - cum[b] < m) {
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
