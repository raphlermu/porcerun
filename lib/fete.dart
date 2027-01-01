import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'prefs.dart';

/// Endroit du dernier appui : l'explosion part du bouton touché
Offset dernierAppui = Offset.zero;

/// Confettis et vibration quand on s'inscrit ou qu'on vote
void explose(BuildContext context) {
  if (Prefs.haptics.value) {
    HapticFeedback.heavyImpact();
    for (final (ms, f) in [(90, HapticFeedback.mediumImpact), (190, HapticFeedback.heavyImpact), (300, HapticFeedback.lightImpact)]) {
      Future.delayed(Duration(milliseconds: ms), f);
    }
  }
  if (MediaQuery.disableAnimationsOf(context)) return;
  final o = Overlay.maybeOf(context, rootOverlay: true);
  if (o == null) return;
  final ou = dernierAppui == Offset.zero ? MediaQuery.sizeOf(context).center(Offset.zero) : dernierAppui;
  late final OverlayEntry e;
  e = OverlayEntry(builder: (_) => Positioned.fill(child: IgnorePointer(child: _Explosion(ou, () => e.remove()))));
  o.insert(e);
}

class _Explosion extends StatefulWidget {
  const _Explosion(this.ou, this.fini);
  final Offset ou;
  final VoidCallback fini;
  @override
  State<_Explosion> createState() => _ExplosionState();
}

class _ExplosionState extends State<_Explosion> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2200));
  @override
  void initState() {
    super.initState();
    c.forward().whenComplete(() {
      if (mounted) widget.fini();
    });
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.infinite, painter: _ExplosionPeintre(c, widget.ou));
}

class _ExplosionPeintre extends CustomPainter {
  _ExplosionPeintre(this.c, this.ou) : super(repaint: c);
  final Animation<double> c;
  final Offset ou;
  static const couleurs = [Color(0xFFFF5A1F), Color(0xFFFFD23F), Color(0xFF2BC77A), Color(0xFF3DA5FF), Color(0xFFFF5C93), Color(0xFFFFFFFF)];

  @override
  void paint(Canvas canvas, Size s) {
    final t = c.value * 2.2, o = 1 - t / .55;
    if (o > 0) {
      final r = (1 - o) * 190;
      canvas.drawCircle(ou, r, Paint()..style = PaintingStyle.stroke..strokeWidth = 11 * o..color = Color.fromRGBO(255, 255, 255, o));
      canvas.drawCircle(ou, r * .66, Paint()..style = PaintingStyle.stroke..strokeWidth = 7 * o..color = Color.fromRGBO(255, 90, 31, o));
    }
    final g = math.Random(ou.dx.round() * 31 + ou.dy.round());
    for (var i = 0; i < 110; i++) {
      final a = g.nextDouble() * 6.283, v = 110 + g.nextDouble() * 520, w = 5 + g.nextDouble() * 6, h = 7 + g.nextDouble() * 7, rond = g.nextDouble() < .25, ph = g.nextDouble() * 6.283, col = couleurs[g.nextInt(6)];
      // vitesse freinée par l'air, puis chute
      final f = (1 - math.exp(-1.7 * t)) / 1.7;
      final p = ou + Offset(math.cos(a) * v * f + (g.nextDouble() - .5) * 60, (math.sin(a) * v - 260) * f + 250 * t * t);
      if (p.dy > s.height + 20) continue;
      final q = math.cos(ph + t * 9), alpha = ((2.2 - t) * 1.8).clamp(0.0, 1.0);
      canvas.save();
      canvas.translate(p.dx, p.dy);
      canvas.rotate(ph + t * 4);
      canvas.scale(1, .15 + .85 * q.abs());
      final paint = Paint()..color = Color.lerp(col, q > 0 ? Colors.white : Colors.black, .2)!.withValues(alpha: alpha);
      rond ? canvas.drawCircle(Offset.zero, w * .6, paint) : canvas.drawRect(Rect.fromCenter(center: Offset.zero, width: w, height: h), paint);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ExplosionPeintre o) => false;
}
