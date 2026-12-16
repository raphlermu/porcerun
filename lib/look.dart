import 'dart:math' as math;
import 'package:flutter/material.dart';

const _yellow = Color(0xFFF5C518);
const _asphalt = Color(0xFF1B1B1B);

/// Fond « Vitesse » : bandes diagonales jaune et noir, adouci pour rester lisible.
class StripesBackdrop extends StatelessWidget {
  const StripesBackdrop({super.key});
  @override
  Widget build(BuildContext context) {
    final dark = MediaQuery.platformBrightnessOf(context) == Brightness.dark;
    return Stack(children: [
      const Positioned.fill(child: RepaintBoundary(child: CustomPaint(painter: _StripesPainter()))),
      Positioned.fill(child: ColoredBox(color: dark ? const Color(0xA60E1014) : const Color(0x4DF5F1E8))),
    ]);
  }
}

class _StripesPainter extends CustomPainter {
  const _StripesPainter();
  @override
  void paint(Canvas canvas, Size s) {
    canvas.drawRect(Offset.zero & s, Paint()..color = _yellow);
    final w = s.width / 360, h = s.height;
    // pente commune des bandes (comme sur la maquette)
    final dx = h * 220 / 740;
    void band(double top, double width, double op) {
      final x = top * w;
      final p = Path()
        ..moveTo(x, 0)
        ..lineTo(x + width * w, 0)
        ..lineTo(x + width * w - dx, h)
        ..lineTo(x - dx, h)
        ..close();
      canvas.drawPath(p, Paint()..color = _asphalt.withValues(alpha: op));
    }
    band(250, 80, 1);
    band(350, 22, .85);
    band(200, 14, .6);
    band(420, 20, .5);
    band(160, 6, .35);
    final foot = Path()
      ..moveTo(0, h * .76)
      ..lineTo(s.width, h * .64)
      ..lineTo(s.width, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(foot, Paint()..color = _asphalt.withValues(alpha: .9));
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

/// Traces de pas qui traversent l'écran à chaque changement d'onglet.
class Footsteps extends StatefulWidget {
  const Footsteps({super.key, required this.trigger, required this.forward});
  final int trigger;
  final bool forward;
  @override
  State<Footsteps> createState() => _FootstepsState();
}

class _FootstepsState extends State<Footsteps> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));

  @override
  void didUpdateWidget(Footsteps old) {
    super.didUpdateWidget(old);
    if (old.trigger != widget.trigger) c.forward(from: 0);
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: c,
        builder: (_, __) => c.isAnimating || (c.value > 0 && c.value < 1)
            ? CustomPaint(size: Size.infinite, painter: _StepsPainter(c.value, widget.forward))
            : const SizedBox.expand(),
      ),
    );
  }
}

class _StepsPainter extends CustomPainter {
  _StepsPainter(this.t, this.forward);
  final double t;
  final bool forward;
  static const n = 8;

  @override
  void paint(Canvas canvas, Size s) {
    // trajet en diagonale, de bas en haut, vers la droite (ou la gauche si on revient en arrière)
    final a = Offset(forward ? s.width * .08 : s.width * .92, s.height * .92);
    final b = Offset(forward ? s.width * .92 : s.width * .08, s.height * .10);
    final dir = b - a;
    final ang = math.atan2(dir.dy, dir.dx) + math.pi / 2;
    final normal = Offset(-dir.dy, dir.dx) / dir.distance;
    final scale = s.shortestSide / 360;
    for (var i = 0; i < n; i++) {
      final start = i / n * .7;
      final local = ((t - start) / .35).clamp(0.0, 1.0);
      if (local <= 0) continue;
      // apparition rapide puis fondu
      final op = local < .25 ? local / .25 : 1 - (local - .25) / .75;
      if (op <= 0) continue;
      final left = i.isEven;
      final p = a + dir * (i / (n - 1)) + normal * (left ? -16 : 16) * scale;
      canvas.save();
      canvas.translate(p.dx, p.dy);
      canvas.rotate(ang);
      canvas.scale(left ? -scale : scale, scale);
      _print(canvas, op);
      canvas.restore();
    }
  }

  void _print(Canvas c, double op) {
    final fill = Paint()..color = _asphalt.withValues(alpha: .78 * op);
    final glow = Paint()
      ..color = _yellow.withValues(alpha: .55 * op)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5);
    // semelle (avant du pied) + talon + orteils, dessinés pointe vers le haut
    final sole = Rect.fromCenter(center: const Offset(0, -6), width: 17, height: 24);
    final heel = Rect.fromCenter(center: const Offset(-1, 15), width: 12, height: 13);
    for (final p in [glow, fill]) {
      c.drawOval(sole, p);
      c.drawOval(heel, p);
      c.drawCircle(const Offset(-6, -22), 3.6, p);
      c.drawCircle(const Offset(-1, -24.5), 3, p);
      c.drawCircle(const Offset(3.5, -23.5), 2.6, p);
      c.drawCircle(const Offset(7, -21), 2.2, p);
      c.drawCircle(const Offset(9.5, -17.5), 1.9, p);
    }
  }

  @override
  bool shouldRepaint(_StepsPainter o) => o.t != t || o.forward != forward;
}
