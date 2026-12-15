import 'dart:math' as math;

class Pt {
  const Pt(this.lat, this.lon);
  final double lat, lon;
}

// Lit les points d'un fichier GPX (trace ou itinéraire)
List<Pt> parseGpx(String xml) {
  final out = <Pt>[];
  final tag = RegExp(r'<(?:trkpt|rtept)\b([^>]*)>');
  final la = RegExp(r'lat="([^"]+)"');
  final lo = RegExp(r'lon="([^"]+)"');
  for (final m in tag.allMatches(xml)) {
    final a = m.group(1) ?? '';
    final lat = double.tryParse(la.firstMatch(a)?.group(1) ?? '');
    final lon = double.tryParse(lo.firstMatch(a)?.group(1) ?? '');
    if (lat != null && lon != null) out.add(Pt(lat, lon));
  }
  return out;
}

double metersBetween(Pt a, Pt b) {
  const r = 6371000.0;
  final dLat = (b.lat - a.lat) * math.pi / 180;
  final dLon = (b.lon - a.lon) * math.pi / 180;
  final x = math.sin(dLat / 2) * math.sin(dLat / 2) + math.cos(a.lat * math.pi / 180) * math.cos(b.lat * math.pi / 180) * math.sin(dLon / 2) * math.sin(dLon / 2);
  return 2 * r * math.asin(math.min(1.0, math.sqrt(x)));
}

double lengthKm(List<Pt> p) {
  var m = 0.0;
  for (var i = 1; i < p.length; i++) {
    m += metersBetween(p[i - 1], p[i]);
  }
  return m / 1000;
}
