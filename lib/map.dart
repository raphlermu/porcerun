import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'gpx.dart';
import 'weather.dart' show wLat, wLon;

const _sat = 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}';
const _labels = 'https://server.arcgisonline.com/ArcGIS/rest/services/Reference/World_Boundaries_and_Places/MapServer/tile/{z}/{y}/{x}';

LatLng ll(Pt p) => LatLng(p.lat, p.lon);

// Carte satellite : tracé prévu (blanc), parcours réalisé (jaune), position (point jaune).
// En course (live), la carte suit le coureur et zoome ; à l'arrêt elle dézoome sur tout le parcours ;
// si on la déplace au doigt, elle arrête de suivre jusqu'à ce qu'on touche « Recentrer ».
class SatMap extends StatefulWidget {
  const SatMap({super.key, this.points = const [], this.trail = const [], this.me, this.height = 220, this.live = false, this.speedKmh = 0, this.others = const [], this.start});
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

class _SatMapState extends State<SatMap> {
  final ctrl = MapController();
  bool ready = false;
  bool follow = true;
  bool zoomedOut = false;
  DateTime lastMove = DateTime.now();

  List<LatLng> get all => [...widget.points.map(ll), ...widget.trail.map(ll), if (widget.me != null) ll(widget.me!)];

  void fitAll() {
    final a = all;
    if (a.length >= 2) {
      try {
        ctrl.fitCamera(CameraFit.bounds(bounds: LatLngBounds.fromPoints(a), padding: const EdgeInsets.all(36)));
      } catch (_) {}
    } else if (a.length == 1) {
      ctrl.move(a.first, 16);
    }
  }

  void update() {
    if (!ready || !widget.live || !follow) return;
    final me = widget.me;
    if (me == null) return;
    if (widget.speedKmh > 2.5) {
      lastMove = DateTime.now();
      zoomedOut = false;
      ctrl.move(ll(me), 17.2);
    } else if (DateTime.now().difference(lastMove).inSeconds > 6 && !zoomedOut) {
      zoomedOut = true;
      fitAll();
    }
  }

  @override
  void didUpdateWidget(covariant SatMap old) {
    super.didUpdateWidget(old);
    if (!widget.live && old.points.length != widget.points.length && ready) fitAll();
    update();
  }

  @override
  Widget build(BuildContext context) {
    final a = all;
    final initial = a.isNotEmpty ? a.first : (widget.start != null ? ll(widget.start!) : LatLng(wLat, wLon));
    return SizedBox(
      height: widget.height,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: Stack(children: [
          FlutterMap(
            mapController: ctrl,
            options: MapOptions(
              initialCenter: initial,
              initialZoom: a.isEmpty ? (widget.start != null ? 17 : 14) : 15,
              initialCameraFit: a.length >= 2 ? CameraFit.bounds(bounds: LatLngBounds.fromPoints(a), padding: const EdgeInsets.all(36)) : null,
              onMapReady: () {
                ready = true;
                update();
              },
              onPositionChanged: (camera, hasGesture) {
                if (hasGesture && widget.live && follow) setState(() => follow = false);
              },
              interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
            ),
            children: [
              // plan classique dessous : visible si le satellite ne charge pas
              TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', userAgentPackageName: 'fr.raphael.runapp', maxNativeZoom: 19),
              TileLayer(urlTemplate: _sat, userAgentPackageName: 'fr.raphael.runapp', maxNativeZoom: 19, retinaMode: RetinaMode.isHighDensity(context)),
              TileLayer(urlTemplate: _labels, userAgentPackageName: 'fr.raphael.runapp', maxNativeZoom: 19),
              if (widget.points.length > 1)
                PolylineLayer(polylines: [
                  Polyline(points: widget.points.map(ll).toList(), color: Colors.white, strokeWidth: widget.live ? 10 : 8, strokeCap: StrokeCap.round, strokeJoin: StrokeJoin.round),
                  Polyline(points: widget.points.map(ll).toList(), color: widget.live ? const Color(0xFF1E88FF) : const Color(0xFFFC4C02), strokeWidth: widget.live ? 6 : 5, strokeCap: StrokeCap.round, strokeJoin: StrokeJoin.round),
                ]),
              if (widget.trail.length > 1)
                PolylineLayer(polylines: [
                  Polyline(points: widget.trail.map(ll).toList(), color: const Color(0xFFFF5A1F), strokeWidth: 6),
                ]),
              MarkerLayer(markers: [
                if (widget.points.isEmpty && widget.start != null) Marker(point: ll(widget.start!), width: 40, height: 40, child: const Icon(Icons.location_on, size: 40, color: Color(0xFFFF5A1F))),
                if (widget.points.isNotEmpty)
                  Marker(point: ll(widget.points.first), width: 26, height: 26, child: Container(decoration: BoxDecoration(color: const Color(0xFFB8400F), shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 3)), child: const Icon(Icons.flag, size: 12, color: Colors.white))),
                for (final o in widget.others)
                  Marker(point: ll(o.$1), width: 60, height: 40, child: Column(children: [
                    Container(padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(6)), child: Text(o.$2, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Colors.black))),
                    Container(width: 14, height: 14, decoration: BoxDecoration(color: const Color(0xFF6BA5D6), shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2))),
                  ])),
                if (widget.me != null)
                  Marker(point: ll(widget.me!), width: 28, height: 28, child: Container(decoration: BoxDecoration(color: const Color(0xFFF5C518), shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 4), boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 8)]))),
              ]),
            ],
          ),
          const Positioned(left: 8, bottom: 6, child: Text('Imagerie © Esri', style: TextStyle(fontSize: 9, color: Colors.white70))),
          Positioned(
            right: 8,
            top: 8,
            child: Column(children: [
              _btn(Icons.zoom_out_map, () {
                setState(() => follow = false);
                fitAll();
              }),
              if (widget.live && widget.me != null) ...[
                const SizedBox(height: 6),
                _btn(follow ? Icons.navigation : Icons.my_location, () {
                  setState(() {
                    follow = true;
                    zoomedOut = false;
                  });
                  ctrl.move(ll(widget.me!), 17.2);
                }),
              ],
            ]),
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
