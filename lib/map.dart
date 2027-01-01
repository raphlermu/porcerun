import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'gpx.dart';
import 'prefs.dart';
import 'relief.dart';
import 'weather.dart' show wLat, wLon;

const _sat = 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}';
const _labels = 'https://server.arcgisonline.com/ArcGIS/rest/services/Reference/World_Boundaries_and_Places/MapServer/tile/{z}/{y}/{x}';

const kTrailOrange = Color(0xFFFF7A00);
const kRouteBlue = Color(0xFF2F7BFF);

LatLng ll(Pt p) => LatLng(p.lat, p.lon);

/// Lisse un tracé GPS (coins arrondis, façon Plans) : deux passes de Chaikin
List<LatLng> smoothLine(List<LatLng> p, {int rounds = 2}) {
  if (p.length < 3) return p;
  var a = p;
  if (a.length > 1500) {
    final step = (a.length / 1500).ceil();
    final b = <LatLng>[];
    for (var i = 0; i < a.length; i += step) {
      b.add(a[i]);
    }
    if ((a.length - 1) % step != 0) b.add(a.last);
    a = b;
  }
  for (var r = 0; r < rounds; r++) {
    final n = <LatLng>[a.first];
    for (var i = 0; i < a.length - 1; i++) {
      final p0 = a[i], p1 = a[i + 1];
      n.add(LatLng(p0.latitude * .75 + p1.latitude * .25, p0.longitude * .75 + p1.longitude * .25));
      n.add(LatLng(p0.latitude * .25 + p1.latitude * .75, p0.longitude * .25 + p1.longitude * .75));
    }
    n.add(a.last);
    a = n;
  }
  return a;
}

// Carte façon Plans d'Apple : fond clair (ou satellite au choix), tracé orange fluide, parcours bleu.
// En course (live), la carte suit le coureur avec un zoom doux ; à l'arrêt elle dézoome sur tout le parcours ;
// si on la déplace au doigt, elle arrête de suivre jusqu'à ce qu'on touche « Recentrer ».
/// Un tracé qu'on peut parcourir en mètres
class Trace {
  Trace(this.pts) : _cos = pts.isEmpty ? 1 : math.cos(pts.first.latitude * math.pi / 180) {
    for (var i = 1; i < pts.length; i++) {
      final dy = (pts[i].latitude - pts[i - 1].latitude) * 111320, dx = (pts[i].longitude - pts[i - 1].longitude) * 111320 * _cos;
      cum.add(cum.last + math.sqrt(dx * dx + dy * dy));
    }
  }
  final List<LatLng> pts;
  final double _cos;
  final cum = <double>[0];
  double get total => cum.last;

  int _avant(double x) {
    var lo = 0, hi = cum.length - 1;
    while (hi - lo > 1) {
      final m = (lo + hi) ~/ 2;
      if (cum[m] <= x) {
        lo = m;
      } else {
        hi = m;
      }
    }
    return lo;
  }

  LatLng at(double d) {
    if (pts.length < 2) return pts.first;
    final x = d.clamp(0.0, total).toDouble();
    final i = _avant(x), s = cum[i + 1] - cum[i], t = s <= 0 ? 0.0 : (x - cum[i]) / s;
    return LatLng(pts[i].latitude + (pts[i + 1].latitude - pts[i].latitude) * t, pts[i].longitude + (pts[i + 1].longitude - pts[i].longitude) * t);
  }

  /// Direction en radians, 0 = nord
  double cap(double d) {
    final a = at(d - 15), b = at(d + 15);
    return math.atan2((b.longitude - a.longitude) * _cos, b.latitude - a.latitude);
  }

  /// Le bout de tracé entre deux distances
  List<LatLng> morceau(double a, double b) {
    final i = _avant(a.clamp(0.0, total).toDouble()), j = _avant(b.clamp(0.0, total).toDouble());
    return [at(a), if (j > i) ...pts.sublist(i + 1, j + 1), at(b)];
  }

  List<LatLng> jusque(double d) => [...pts.take(_avant(d.clamp(0.0, total).toDouble()) + 1), at(d)];
}

/// Flèches régulières le long d'un tracé : position et angle
List<(LatLng, double)> directionArrows(Trace t, int n) {
  if (t.pts.length < 2 || t.total < 100) return const [];
  return [for (var i = 0; i < n; i++) (t.at(t.total * (i + .5) / n), t.cap(t.total * (i + .5) / n))];
}

class SatMap extends StatefulWidget {
  const SatMap({super.key, this.points = const [], this.trail = const [], this.me, this.height = 220, this.live = false, this.speedKmh = 0, this.others = const [], this.start, this.progress, this.relief, this.curseur, this.haut = 0});

  /// Place prise en haut par la barre de la page : boutons et tracé restent dessous
  final double haut;

  /// Montées du tracé, dessinées en couleur, et endroit choisi sur la courbe d'altitude (0 à 1)
  final Relief? relief;
  final ValueNotifier<double?>? curseur;

  /// Lecture du parcours (0 à 1) : montre où on en est et le sens
  final Animation<double>? progress;
  final Pt? start;
  final List<Pt> points;
  final List<Pt> trail;
  final Pt? me;
  final double height;
  final bool live;
  final double speedKmh;
  final List<(Pt, String)> others;
  @override
  State<SatMap> createState() => _SatMapState();
}

class _SatMapState extends State<SatMap> with SingleTickerProviderStateMixin {
  final ctrl = MapController();
  late final AnimationController _anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 800));
  bool ready = false;
  bool follow = true;
  bool zoomedOut = false;
  DateTime lastMove = DateTime.now();

  // animation de caméra
  LatLng _from = const LatLng(0, 0);
  LatLng _to = const LatLng(0, 0);
  double _zFrom = 15;
  double _zTo = 15;

  // zoom choisi au doigt ou avec +/− : gardé 25 s avant de repasser en zoom automatique
  double? manualZoom;
  DateTime manualUntil = DateTime(2000);
  double _lastZoom = 15;

  // tracés lissés (recalculés seulement quand ils changent)
  int _trailLen = -1;
  List<LatLng> _trailSmooth = const [];
  int _ptsLen = -1;
  List<LatLng> _ptsSmooth = const [];
  List<(LatLng, double)> _arrows = const [];
  Trace _trace = Trace(const []);

  List<LatLng> get all => [...widget.points.map(ll), ...widget.trail.map(ll), if (widget.me != null) ll(widget.me!)];

  @override
  void initState() {
    super.initState();
    _anim.addListener(_tick);
    Prefs.satellite.addListener(_onStyle);
    widget.progress?.addListener(_suivre);
  }

  @override
  void dispose() {
    Prefs.satellite.removeListener(_onStyle);
    widget.progress?.removeListener(_suivre);
    _anim.removeListener(_tick);
    _anim.dispose();
    super.dispose();
  }

  /// Pendant la lecture, si on a zoomé, la carte glisse pour garder le coureur à l'écran
  void _suivre() {
    final p = widget.progress;
    if (!ready || p == null || _trace.pts.length < 2) return;
    try {
      final v = ctrl.camera.visibleBounds;
      final tout = LatLngBounds.fromPoints(_trace.pts);
      if (v.containsBounds(tout)) return;
      final q = _trace.at(_trace.total * p.value);
      final my = (v.north - v.south) * .28, mx = (v.east - v.west) * .28;
      var dy = 0.0, dx = 0.0;
      if (q.latitude > v.north - my) dy = q.latitude - (v.north - my);
      if (q.latitude < v.south + my) dy = q.latitude - (v.south + my);
      if (q.longitude > v.east - mx) dx = q.longitude - (v.east - mx);
      if (q.longitude < v.west + mx) dx = q.longitude - (v.west + mx);
      if (dx == 0 && dy == 0) return;
      final c = ctrl.camera.center;
      ctrl.move(LatLng(c.latitude + dy, c.longitude + dx), ctrl.camera.zoom);
    } catch (_) {}
  }

  void _onStyle() {
    if (mounted) setState(() {});
  }

  void _tick() {
    if (!ready) return;
    final t = Curves.easeInOut.transform(_anim.value);
    try {
      ctrl.move(
        LatLng(_from.latitude + (_to.latitude - _from.latitude) * t, _from.longitude + (_to.longitude - _from.longitude) * t),
        _zFrom + (_zTo - _zFrom) * t,
      );
    } catch (_) {}
  }

  void animateTo(LatLng dest, double zoom) {
    if (!ready) return;
    try {
      final cam = ctrl.camera;
      _from = cam.center;
      _zFrom = cam.zoom;
    } catch (_) {
      ctrl.move(dest, zoom);
      return;
    }
    _to = dest;
    _zTo = zoom;
    if ((_from.latitude - _to.latitude).abs() < 0.000005 && (_from.longitude - _to.longitude).abs() < 0.000005 && (_zFrom - _zTo).abs() < 0.05) return;
    _anim.forward(from: 0);
  }

  void fitAll() {
    final a = all;
    if (a.length >= 2) {
      try {
        ctrl.fitCamera(CameraFit.bounds(bounds: LatLngBounds.fromPoints(a), padding: EdgeInsets.fromLTRB(36, 36 + widget.haut, 36, 36)));
      } catch (_) {}
    } else if (a.length == 1) {
      ctrl.move(a.first, 16);
    }
  }

  double get autoZoom => widget.speedKmh < 7 ? 18.0 : 17.4;

  double get liveZoom => (manualZoom != null && DateTime.now().isBefore(manualUntil)) ? manualZoom! : autoZoom;

  void update() {
    if (!ready || !widget.live || !follow) return;
    final me = widget.me;
    if (me == null) return;
    if (widget.speedKmh > 2.5 || DateTime.now().difference(lastMove).inSeconds <= 6) {
      if (widget.speedKmh > 2.5) {
        lastMove = DateTime.now();
        zoomedOut = false;
      }
      animateTo(ll(me), liveZoom);
    } else if (!zoomedOut) {
      zoomedOut = true;
      fitAll();
    }
  }

  @override
  void didUpdateWidget(covariant SatMap old) {
    super.didUpdateWidget(old);
    if ((!widget.live || widget.me == null || zoomedOut) && old.points.length != widget.points.length && ready) fitAll();
    update();
  }

  void zoomBy(double d) {
    if (!ready) return;
    final cam = ctrl.camera;
    final z = (cam.zoom + d).clamp(3.0, 19.0);
    manualZoom = z;
    manualUntil = DateTime.now().add(const Duration(seconds: 25));
    animateTo(cam.center, z);
  }

  void recenter() {
    final me = widget.me;
    if (me == null) return;
    setState(() {
      follow = true;
      zoomedOut = false;
    });
    manualZoom = null;
    animateTo(ll(me), autoZoom);
  }

  @override
  Widget build(BuildContext context) {
    final a = all;
    final live = widget.live;
    // en course on part directement zoomé sur le coureur
    final initial = (live && widget.me != null) ? ll(widget.me!) : (a.isNotEmpty ? a.first : (widget.start != null ? ll(widget.start!) : LatLng(wLat, wLon)));
    if (widget.trail.length != _trailLen) {
      _trailLen = widget.trail.length;
      _trailSmooth = smoothLine(widget.trail.map(ll).toList());
    }
    if (widget.points.length != _ptsLen) {
      _ptsLen = widget.points.length;
      _ptsSmooth = smoothLine(widget.points.map(ll).toList());
      _trace = Trace(_ptsSmooth);
      _arrows = directionArrows(_trace, widget.height > 220 ? 16 : 7);
    }
    final sat = Prefs.satellite.value;
    final routeColor = live ? kRouteBlue : kTrailOrange;
    return SizedBox(
      height: widget.height,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: Stack(children: [
          FlutterMap(
            mapController: ctrl,
            options: MapOptions(
              initialCenter: initial,
              initialZoom: (live && widget.me != null) ? 17.5 : (a.isEmpty ? (widget.start != null ? 17 : 14) : 15),
              initialCameraFit: (!live || widget.me == null) && a.length >= 2 ? CameraFit.bounds(bounds: LatLngBounds.fromPoints(a), padding: EdgeInsets.fromLTRB(36, 36 + widget.haut, 36, 36)) : null,
              onMapReady: () {
                ready = true;
                update();
              },
              onPositionChanged: (camera, hasGesture) {
                final zoomMoved = (camera.zoom - _lastZoom).abs() > 0.01;
                _lastZoom = camera.zoom;
                if (!hasGesture || !widget.live) return;
                if (zoomMoved) {
                  manualZoom = camera.zoom;
                  manualUntil = DateTime.now().add(const Duration(seconds: 25));
                } else if (follow) {
                  setState(() => follow = false);
                }
              },
              interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
            ),
            children: [
              // plan classique dessous : visible si l'autre fond ne charge pas
              TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', userAgentPackageName: 'fr.raphael.runapp', maxNativeZoom: 19),
              if (sat) ...[
                TileLayer(urlTemplate: _sat, userAgentPackageName: 'fr.raphael.runapp', maxNativeZoom: 19, retinaMode: RetinaMode.isHighDensity(context)),
                TileLayer(urlTemplate: _labels, userAgentPackageName: 'fr.raphael.runapp', maxNativeZoom: 19),
              ],
              if (_ptsSmooth.length > 1)
                PolylineLayer(simplificationTolerance: 0, polylines: [ // 0 = tracé exact, virages compris
                  Polyline(points: _ptsSmooth, color: Colors.white, strokeWidth: live ? 8 : 4.4, strokeCap: StrokeCap.round, strokeJoin: StrokeJoin.round),
                  Polyline(points: _ptsSmooth, color: routeColor, strokeWidth: live ? 5 : 2.6, strokeCap: StrokeCap.round, strokeJoin: StrokeJoin.round),
                ]),
              if (_trailSmooth.length > 1)
                PolylineLayer(simplificationTolerance: 0, polylines: [ // sinon tout le trait se redessine autrement à chaque nouveau point, et tremble
                  Polyline(points: _trailSmooth, color: Colors.white, strokeWidth: 8, strokeCap: StrokeCap.round, strokeJoin: StrokeJoin.round),
                  Polyline(points: _trailSmooth, color: kTrailOrange, strokeWidth: 5, strokeCap: StrokeCap.round, strokeJoin: StrokeJoin.round),
                ]),
              // les montées, de la couleur de leur pente
              if (widget.relief != null && _trace.pts.length > 1)
                PolylineLayer(simplificationTolerance: 0, polylines: [
                  for (final m in widget.relief!.montees)
                    Polyline(points: _trace.morceau(m.debut / widget.relief!.total * _trace.total, m.fin / widget.relief!.total * _trace.total), color: couleurPente(m.pente), strokeWidth: live ? 6 : 3, borderColor: Colors.white, borderStrokeWidth: live ? 1.5 : .9, strokeCap: StrokeCap.round, strokeJoin: StrokeJoin.round),
                ]),
              // sens du parcours (aperçu avant de partir)
              if (!live)
                MarkerLayer(markers: [
                  for (final (at, angle) in _arrows)
                    Marker(
                      point: at,
                      width: 17,
                      height: 17,
                      child: Transform.rotate(
                        angle: angle,
                        child: Container(
                          decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle, border: Border.all(color: kTrailOrange, width: 1.5)),
                          child: const Icon(Icons.arrow_upward_rounded, size: 12, color: Color(0xFF2A2D32)),
                        ),
                      ),
                    ),
                ]),
              if (widget.progress != null && _trace.pts.length > 1)
                AnimatedBuilder(
                  animation: widget.progress!,
                  builder: (_, __) {
                    final d = _trace.total * widget.progress!.value;
                    // à la fin, on retrouve le tracé entier avec ses montées
                    if (d <= 0 || widget.progress!.value >= 1) return const SizedBox.shrink();
                    return Stack(fit: StackFit.expand, children: [
                      PolylineLayer(simplificationTolerance: 0, polylines: [
                        Polyline(points: _trace.jusque(d), color: kRouteBlue, strokeWidth: 3.8, strokeCap: StrokeCap.round, strokeJoin: StrokeJoin.round),
                      ]),
                      MarkerLayer(markers: [
                        Marker(
                          point: _trace.at(d),
                          width: 34,
                          height: 34,
                          child: Transform.rotate(
                            angle: _trace.cap(d),
                            child: Container(
                              decoration: BoxDecoration(color: kRouteBlue, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 3), boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 8)]),
                              child: const Icon(Icons.navigation, size: 18, color: Colors.white),
                            ),
                          ),
                        ),
                      ]),
                    ]);
                  },
                ),
              if (widget.curseur != null && _trace.pts.length > 1)
                ValueListenableBuilder<double?>(
                  valueListenable: widget.curseur!,
                  builder: (_, v, __) => v == null
                      ? const SizedBox.shrink()
                      : MarkerLayer(markers: [
                          Marker(
                            point: _trace.at(_trace.total * v),
                            width: 32,
                            height: 32,
                            child: Container(
                              decoration: BoxDecoration(color: const Color(0xFF2A2D32), shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 3), boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 8)]),
                              child: const Icon(Icons.terrain, size: 15, color: Colors.white),
                            ),
                          ),
                        ]),
                ),
              MarkerLayer(markers: [
                if (widget.points.isEmpty && widget.start != null) Marker(point: ll(widget.start!), width: 40, height: 40, child: const Icon(Icons.location_on, size: 40, color: Color(0xFFFF5A1F))),
                if (widget.points.isNotEmpty)
                  Marker(point: ll(widget.points.first), width: 26, height: 26, child: Container(decoration: BoxDecoration(color: const Color(0xFF2E9E5B), shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 3)), child: const Icon(Icons.flag, size: 12, color: Colors.white))),
                if (live && widget.points.length > 1)
                  Marker(point: ll(widget.points.last), width: 26, height: 26, child: Container(decoration: BoxDecoration(color: const Color(0xFF2A2D32), shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 3)), child: const Icon(Icons.sports_score, size: 12, color: Colors.white))),
                for (final o in widget.others)
                  Marker(point: ll(o.$1), width: 60, height: 40, child: Column(children: [
                    Container(padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(6)), child: Text(o.$2, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Colors.black))),
                    Container(width: 14, height: 14, decoration: BoxDecoration(color: const Color(0xFF6BA5D6), shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2))),
                  ])),
                if (widget.me != null)
                  Marker(
                    point: ll(widget.me!),
                    width: 44,
                    height: 44,
                    child: Stack(alignment: Alignment.center, children: [
                      Container(width: 44, height: 44, decoration: const BoxDecoration(color: Color(0x332F7BFF), shape: BoxShape.circle)),
                      Container(width: 22, height: 22, decoration: BoxDecoration(color: kRouteBlue, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 3.5), boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 8)])),
                    ]),
                  ),
              ]),
            ],
          ),
          Positioned(left: 8, bottom: 6, child: Text(sat ? 'Imagerie © Esri' : '© OpenStreetMap', style: TextStyle(fontSize: 9, color: sat ? Colors.white70 : Colors.black54))),
          Positioned(
            right: 8,
            top: 8 + widget.haut,
            child: Column(children: [
              _btn(sat ? Icons.map_outlined : Icons.satellite_alt, () => Prefs.set('pf_sat', Prefs.satellite, !Prefs.satellite.value)),
              const SizedBox(height: 6),
              _btn(Icons.zoom_out_map, () {
                setState(() => follow = false);
                fitAll();
              }),
              if (live) ...[
                const SizedBox(height: 6),
                _btn(Icons.add, () => zoomBy(1)),
                const SizedBox(height: 6),
                _btn(Icons.remove, () => zoomBy(-1)),
              ],
            ]),
          ),
          if (live && widget.me != null && !follow)
            Positioned(
              left: 0,
              right: 0,
              bottom: 10,
              child: Center(
                child: Material(
                  color: Colors.white,
                  elevation: 4,
                  shape: const StadiumBorder(),
                  child: InkWell(
                    customBorder: const StadiumBorder(),
                    onTap: recenter,
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(Icons.near_me, size: 18, color: kRouteBlue),
                        SizedBox(width: 6),
                        Text('Recentrer', style: TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF2A2D32))),
                      ]),
                    ),
                  ),
                ),
              ),
            ),
        ]),
      ),
    );
  }

  Widget _btn(IconData i, VoidCallback f) => Material(
        color: const Color(0xE6FFFFFF),
        shape: const CircleBorder(),
        elevation: 3,
        child: InkWell(customBorder: const CircleBorder(), onTap: f, child: Padding(padding: const EdgeInsets.all(8), child: Icon(i, size: 20, color: const Color(0xFF2A2D32)))),
      );
}
