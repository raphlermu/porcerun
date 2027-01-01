import 'package:flutter/material.dart';
import 'gpx.dart';
import 'look.dart';
import 'map.dart';
import 'relief.dart';

/// Carte d'un parcours avec lecture : Play / Pause, barre à glisser au doigt, trois vitesses
class RoutePreview extends StatefulWidget {
  const RoutePreview({super.key, required this.points, required this.km, this.relief, this.curseur});

  /// La courbe d'altitude suit la lecture, et la lecture suit le doigt posé sur la courbe
  final Relief? relief;
  final ValueNotifier<double?>? curseur;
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

  @override
  void initState() {
    super.initState();
    anim.addListener(_dit);
    widget.curseur?.addListener(_ecoute);
  }

  void _dit() => widget.curseur?.value = anim.value;

  void _ecoute() {
    final v = widget.curseur?.value;
    if (v == null || (v - anim.value).abs() < .0001) return;
    if (anim.isAnimating) anim.stop();
    anim.value = v;
  }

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
    widget.curseur?.removeListener(_ecoute);
    anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    String f(double x) => x.toStringAsFixed(1).replaceAll('.', ',');
    return Column(children: [
      Expanded(
        child: LayoutBuilder(builder: (_, k) => SatMap(points: widget.points, height: k.maxHeight, start: widget.points.isEmpty ? null : widget.points.first, progress: anim, relief: widget.relief)),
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

/// Aperçu d'une boucle avec sa courbe d'altitude dessous
class ApercuRelief extends StatefulWidget {
  const ApercuRelief({super.key, required this.points, required this.km});
  final List<Pt> points;
  final double km;
  @override
  State<ApercuRelief> createState() => _ApercuReliefState();
}

class _ApercuReliefState extends State<ApercuRelief> {
  Relief? relief;
  final curseur = ValueNotifier<double?>(null);

  @override
  void initState() {
    super.initState();
    reliefReseau(widget.points).then((r) {
      if (mounted && r != null) setState(() => relief = r);
    });
  }

  @override
  void dispose() {
    curseur.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(children: [
        Expanded(child: RoutePreview(points: widget.points, km: widget.km, relief: relief, curseur: curseur)),
        if (relief != null) Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 0), child: ReliefCarte(relief: relief!, curseur: curseur, liste: false, hauteur: 80)),
      ]);
}
