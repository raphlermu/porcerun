import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'gpx.dart';
import 'look.dart';
import 'main.dart';
import 'parcours.dart';
import 'weather.dart' show wLat, wLon;

/// Types de surface (couleur sur la trace)
const _surfNames = ['Bitume', 'Gravier', 'Sentier', 'Chemin'];
const _surfColors = [Color(0xFF5B6B7C), Color(0xFFB8895A), Color(0xFF2E9B4F), Color(0xFFE0A100)];

int _surfaceOf(Map tags) {
  final hw = '${tags['highway'] ?? ''}', sf = '${tags['surface'] ?? ''}', tt = '${tags['tracktype'] ?? ''}';
  if (['asphalt', 'concrete', 'paved', 'paving_stones', 'sett'].contains(sf)) return 0;
  if (['gravel', 'fine_gravel', 'compacted', 'pebblestone'].contains(sf)) return 1;
  if (['dirt', 'earth', 'ground', 'mud', 'grass', 'sand', 'unpaved'].contains(sf)) return hw == 'track' ? 3 : 2;
  if (hw == 'path' || hw == 'bridleway') return 2;
  if (hw == 'track') return tt == 'grade1' ? 1 : 3;
  if (['residential', 'tertiary', 'secondary', 'primary', 'unclassified', 'service', 'living_street', 'cycleway', 'footway', 'pedestrian'].contains(hw)) return 0;
  return 2;
}

/// Écran « Tracer un parcours » : tracé aimanté aux chemins ou au doigt, annulation, distance et dénivelé en direct
class DrawRoutePage extends StatefulWidget {
  const DrawRoutePage({super.key});
  @override
  State<DrawRoutePage> createState() => _DrawRoutePageState();
}

class _DrawRoutePageState extends State<DrawRoutePage> {
  final ctl = MapController();
  final List<Pt> pts = [];
  final List<int> marks = []; // longueur de pts avant chaque action (pour « Annuler »)
  int mode = 0; // 0 aimanté, 1 au doigt, 2 déplacer la carte
  bool busy = false;
  double km = 0;
  int? elev;
  List<int> surf = []; // surface de chaque point
  Timer? deb;
  int stamp = 0;

  LatLng ll(Pt p) => LatLng(p.lat, p.lon);

  @override
  void dispose() {
    deb?.cancel();
    super.dispose();
  }

  void changed() {
    var d = 0.0;
    for (var i = 1; i < pts.length; i++) {
      d += metersBetween(pts[i - 1], pts[i]);
    }
    setState(() => km = d / 1000);
    deb?.cancel();
    final my = ++stamp;
    deb = Timer(const Duration(milliseconds: 1200), () => analyse(my));
  }

  Future<void> tap(LatLng p) async {
    if (mode != 0 || busy) return;
    final np = Pt(p.latitude, p.longitude);
    marks.add(pts.length);
    if (pts.isEmpty) {
      pts.add(np);
      changed();
      return;
    }
    setState(() => busy = true);
    final seg = await footPath(pts.last, np);
    if (!mounted) return;
    pts.addAll(seg.length > 1 ? seg.skip(1) : [np]);
    setState(() => busy = false);
    changed();
  }

  void undo() {
    if (marks.isEmpty) return;
    final n = marks.removeLast();
    pts.removeRange(math.min(n, pts.length), pts.length);
    surf = [];
    changed();
  }

  void clear() {
    pts.clear();
    marks.clear();
    surf = [];
    elev = null;
    changed();
  }

  // --- surfaces (OpenStreetMap) et dénivelé -------------------------------------------------------

  Future<void> analyse(int my) async {
    if (pts.length < 2) {
      setState(() {
        surf = [];
        elev = null;
      });
      return;
    }
    final s = await _surfaces(List.of(pts));
    final e = await _elevation(List.of(pts));
    if (!mounted || my != stamp) return;
    setState(() {
      surf = s;
      elev = e;
    });
  }

  Future<List<int>> _surfaces(List<Pt> p) async {
    try {
      var s = p.first.lat, n = s, w = p.first.lon, e = w;
      for (final x in p) {
        s = math.min(s, x.lat);
        n = math.max(n, x.lat);
        w = math.min(w, x.lon);
        e = math.max(e, x.lon);
      }
      if ((n - s) > 0.3 || (e - w) > 0.3) return [];
      final q = '[out:json][timeout:25];way[highway]($s,$w,$n,$e);out tags geom;';
      final c = HttpClient()..connectionTimeout = const Duration(seconds: 10);
      final rq = await c.postUrl(Uri.parse('https://overpass-api.de/api/interpreter'));
      rq.headers.set('User-Agent', 'Porcerun/1.0 (fr.raphael.runapp)'); // sans nom d'appli, le serveur refuse (406)
      rq.headers.contentType = ContentType('application', 'x-www-form-urlencoded', charset: 'utf-8');
      rq.write('data=${Uri.encodeQueryComponent(q)}');
      final j = jsonDecode(await (await rq.close()).transform(utf8.decoder).join()) as Map<String, dynamic>;
      c.close();
      final ways = [for (final x in (j['elements'] as List? ?? [])) x as Map];
      final out = List<int>.filled(p.length, 0);
      var last = 2;
      for (var i = 0; i < p.length; i++) {
        // on regarde un point sur 3 pour rester rapide
        if (i % 3 != 0 && i != p.length - 1) {
          out[i] = last;
          continue;
        }
        Map? best;
        var bd = 35.0;
        for (final wy in ways) {
          for (final g in (wy['geometry'] as List? ?? [])) {
            final dLat = ((g['lat'] as num).toDouble() - p[i].lat) * 111000;
            final dLon = ((g['lon'] as num).toDouble() - p[i].lon) * 111000 * math.cos(p[i].lat * math.pi / 180);
            final d = math.sqrt(dLat * dLat + dLon * dLon);
            if (d < bd) {
              bd = d;
              best = wy;
            }
          }
        }
        last = best == null ? last : _surfaceOf((best['tags'] as Map?) ?? {});
        out[i] = last;
      }
      return out;
    } catch (_) {
      return [];
    }
  }

  Future<int?> _elevation(List<Pt> p) async {
    try {
      final step = math.max(1, (p.length / 90).ceil());
      final sample = [for (var i = 0; i < p.length; i += step) p[i]];
      final lat = sample.map((x) => x.lat.toStringAsFixed(5)).join(',');
      final lon = sample.map((x) => x.lon.toStringAsFixed(5)).join(',');
      final c = HttpClient()..connectionTimeout = const Duration(seconds: 8);
      final r = await c.getUrl(Uri.parse('https://api.open-meteo.com/v1/elevation?latitude=$lat&longitude=$lon'));
      final j = jsonDecode(await (await r.close()).transform(utf8.decoder).join()) as Map<String, dynamic>;
      c.close();
      final el = [for (final v in (j['elevation'] as List)) (v as num).toDouble()];
      var up = 0.0;
      for (var i = 1; i < el.length; i++) {
        final d = el[i] - el[i - 1];
        if (d > 2) up += d;
      }
      return up.round();
    } catch (_) {
      return null;
    }
  }

  // --- affichage ------------------------------------------------------------------------------------

  List<Polyline> lines() {
    if (pts.length < 2) return [];
    if (surf.length != pts.length) {
      return [Polyline(points: [for (final p in pts) ll(p)], strokeWidth: 5, color: kOrange, strokeCap: StrokeCap.round, strokeJoin: StrokeJoin.round)];
    }
    final out = <Polyline>[];
    var from = 0;
    for (var i = 1; i <= pts.length; i++) {
      if (i == pts.length || surf[i] != surf[from]) {
        final end = math.min(i, pts.length - 1);
        out.add(Polyline(points: [for (var k = from; k <= end; k++) ll(pts[k])], strokeWidth: 5, color: _surfColors[surf[from]], strokeCap: StrokeCap.round, strokeJoin: StrokeJoin.round));
        from = i;
      }
    }
    return out;
  }

  Widget modeChip(int m, IconData ic, String t) => ChoiceChip(
        avatar: Icon(ic, size: 18),
        label: Text(t),
        selected: mode == m,
        onSelected: (_) => setState(() => mode = m),
      );

  @override
  Widget build(BuildContext context) {
    final used = <int>{...surf};
    return Scaffold(
      appBar: AppBar(title: const Text('Tracer un parcours', style: TextStyle(fontWeight: FontWeight.w700)), actions: [
        IconButton(tooltip: 'Annuler le dernier point', onPressed: marks.isEmpty ? null : undo, icon: const Icon(Icons.undo)),
        IconButton(tooltip: 'Tout effacer', onPressed: pts.isEmpty ? null : clear, icon: const Icon(Icons.delete_outline)),
      ]),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: Wrap(spacing: 8, children: [
            modeChip(0, Icons.alt_route, 'Aimanté'),
            modeChip(1, Icons.draw, 'Au doigt'),
            modeChip(2, Icons.pan_tool_alt_outlined, 'Carte'),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Text(
            mode == 0 ? 'Touche la carte : le tracé suit les chemins entre deux points.' : mode == 1 ? 'Dessine avec le doigt, trait libre. Passe sur « Carte » pour déplacer la vue.' : 'Déplace et zoome la carte.',
            style: const TextStyle(color: kMuted, fontSize: 12),
          ),
        ),
        Expanded(
          child: Stack(children: [
            FlutterMap(
              mapController: ctl,
              options: MapOptions(
                initialCenter: LatLng(wLat, wLon),
                initialZoom: 14.5,
                onTap: (_, p) => tap(p),
              ),
              children: [
                TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', userAgentPackageName: 'fr.raphael.runapp', maxNativeZoom: 19),
                PolylineLayer(polylines: lines()),
                if (pts.isNotEmpty)
                  MarkerLayer(markers: [
                    Marker(point: ll(pts.first), width: 22, height: 22, child: Container(decoration: BoxDecoration(color: const Color(0xFF2E9B4F), shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 3)))),
                    if (pts.length > 1) Marker(point: ll(pts.last), width: 22, height: 22, child: Container(decoration: BoxDecoration(color: const Color(0xFFD42F2F), shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 3)))),
                  ]),
                const RichAttributionWidget(attributions: [TextSourceAttribution('© OpenStreetMap')]),
              ],
            ),
            if (mode == 1)
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanStart: (d) {
                    marks.add(pts.length);
                    _addAt(d.localPosition);
                  },
                  onPanUpdate: (d) => _addAt(d.localPosition),
                  onPanEnd: (_) => changed(),
                ),
              ),
            if (busy) const Positioned(top: 10, right: 10, child: CircularProgressIndicator(strokeWidth: 3)),
          ]),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
          decoration: const BoxDecoration(color: Colors.white, boxShadow: [BoxShadow(color: Color(0x22000000), blurRadius: 10)]),
          child: SafeArea(
            top: false,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Text('${km.toStringAsFixed(2).replaceAll('.', ',')} km', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
                const SizedBox(width: 14),
                Text(elev == null ? '↗ …' : '↗ $elev m', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: kMuted)),
                const Spacer(),
                FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: kOrange),
                  onPressed: km < 0.2
                      ? null
                      : () async {
                          await askSaveParcours(context, km, List.of(pts), elev: elev);
                        },
                  child: const Text('Enregistrer', style: TextStyle(fontWeight: FontWeight.w800)),
                ),
              ]),
              if (used.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(spacing: 12, children: [
                  for (final s in used.toList()..sort())
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      Container(width: 14, height: 5, decoration: BoxDecoration(color: _surfColors[s], borderRadius: BorderRadius.circular(3))),
                      const SizedBox(width: 5),
                      Text(_surfNames[s], style: const TextStyle(fontSize: 12, color: kMuted)),
                    ]),
                ]),
              ],
            ]),
          ),
        ),
      ]),
    );
  }

  void _addAt(Offset o) {
    final p = ctl.camera.pointToLatLng(math.Point(o.dx, o.dy));
    final np = Pt(p.latitude, p.longitude);
    if (pts.isNotEmpty && metersBetween(pts.last, np) < 6) return;
    setState(() => pts.add(np));
  }
}
