import 'package:flutter/material.dart';
import 'gpx.dart';
import 'look.dart';
import 'map.dart';

/// Carte d'un parcours avec lecture : Play / Pause, barre à glisser au doigt, trois vitesses
class RoutePreview extends StatefulWidget {
  const RoutePreview({super.key, required this.points, required this.km});
  final List<Pt> points;
  final double km;
  @override
  State<RoutePreview> createState() => _RoutePreviewState();
}

class _RoutePreviewState extends State<RoutePreview> with SingleTickerProviderStateMixin {
  static const noms = ['Lent', 'Normal', 'Rapide'];
  static const vitesses = [.4, 1.0, 2.5];
  int v = 1;

  // preserve : la lecture garde sa durée même si le téléphone réduit les animations
  late final anim = AnimationController(vsync: this, duration: duree, animationBehavior: AnimationBehavior.preserve);

  /// À vitesse normale : 4 secondes par kilomètre
  Duration get duree => Duration(milliseconds: (widget.km.clamp(1.0, 42.0) * 4000 / vitesses[v]).round());

  void play() {
    if (anim.isAnimating) {
      anim.stop();
    } else if (anim.value >= 1) {
      anim.forward(from: 0);
    } else {
      anim.forward();
    }
    setState(() {});
  }

  void vitesse() {
    setState(() => v = (v + 1) % noms.length);
    anim.duration = duree;
    if (anim.isAnimating) anim.forward();
  }

  void glisse(double x) {
    if (anim.isAnimating) anim.stop();
    anim.value = x;
  }

  @override
  void dispose() {
    anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    String f(double x) => x.toStringAsFixed(1).replaceAll('.', ',');
    return Column(children: [
      Expanded(
        child: LayoutBuilder(builder: (_, k) => SatMap(points: widget.points, height: k.maxHeight, start: widget.points.isEmpty ? null : widget.points.first, progress: anim)),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 10, 0),
        child: AnimatedBuilder(
          animation: anim,
          builder: (_, __) {
            final fini = anim.value >= 1, joue = anim.isAnimating;
            return Row(children: [
              IconButton.filled(
                tooltip: joue ? 'Pause' : (fini ? 'Revoir' : 'Voir le parcours'),
                style: IconButton.styleFrom(backgroundColor: kYellow, foregroundColor: Colors.white, minimumSize: const Size(52, 52)),
                onPressed: play,
                icon: Icon(joue ? Icons.pause : (fini ? Icons.replay : Icons.play_arrow), size: 30),
              ),
              Expanded(
                child: Slider(
                  value: anim.value,
                  activeColor: kRouteBlue,
                  semanticFormatterCallback: (x) => '${f(widget.km * x)} kilomètres',
                  onChanged: glisse,
                ),
              ),
              Column(mainAxisSize: MainAxisSize.min, children: [
                Text('${f(widget.km * anim.value)} / ${f(widget.km)} km', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14, fontFeatures: [FontFeature.tabularFigures()])),
                TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(84, 40), padding: EdgeInsets.zero),
                  onPressed: vitesse,
                  child: Text(noms[v], style: TextStyle(color: kYellow, fontWeight: FontWeight.w800, fontSize: 15)),
                ),
              ]),
            ]);
          },
        ),
      ),
    ]);
  }
}
