import 'dart:math' as math;
import 'package:flutter/material.dart';

const _yellow = Color(0xFFFF5A1F);

/// Fond « nuit topo » : noir profond, courbes de niveau et lueur vert fluo.
class StripesBackdrop extends StatelessWidget {
  const StripesBackdrop({super.key});
  @override
  Widget build(BuildContext context) {
    return const RepaintBoundary(child: CustomPaint(painter: _TopoPainter(), child: SizedBox.expand()));
  }
}

class _TopoPainter extends CustomPainter {
  const _TopoPainter();
  @override
  void paint(Canvas canvas, Size s) {
    canvas.drawRect(Offset.zero & s, Paint()..color = const Color(0xFFF2F2F0));
    // lueurs
    void glow(Offset c, double r, Color col) {
      canvas.drawCircle(c, r, Paint()..shader = RadialGradient(colors: [col, col.withValues(alpha: 0)]).createShader(Rect.fromCircle(center: c, radius: r)));
    }
    glow(Offset(s.width * .9, s.height * .08), s.width * .8, _yellow.withValues(alpha: .07));
    
    // courbes de niveau (formes ondulées emboîtées)
    void topo(Offset c, double base, int n, double rot, Color col) {
      final p = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..color = col;
      for (var k = 1; k <= n; k++) {
        final r = base * k;
        final path = Path();
        for (var i = 0; i <= 72; i++) {
          final a = i / 72 * math.pi * 2;
          final wob = 1 + .13 * math.sin(a * 3 + k * .7 + rot) + .07 * math.cos(a * 5 - k * .4);
          final pt = c + Offset(math.cos(a + rot) * r * wob * 1.15, math.sin(a + rot) * r * wob * .85);
          i == 0 ? path.moveTo(pt.dx, pt.dy) : path.lineTo(pt.dx, pt.dy);
        }
        path.close();
        canvas.drawPath(path, p);
      }
    }
    topo(Offset(s.width * .78, s.height * .22), s.width * .07, 11, .4, const Color(0x0D000000));
    topo(Offset(s.width * .15, s.height * .72), s.width * .08, 9, 1.3, const Color(0x0B000000));
    topo(Offset(s.width * .78, s.height * .22), s.width * .07, 2, .4, _yellow.withValues(alpha: .18));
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
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800));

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
      // toutes les empreintes apparaissent d'un coup, restent immobiles puis s'effacent
      final op = t < .08 ? t / .08 : (t < .45 ? 1.0 : 1 - (t - .45) / .55);
      if (op <= 0) continue;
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
    final fill = Paint()..color = _yellow.withValues(alpha: .4 * op);
    final glow = Paint()
      ..color = _yellow.withValues(alpha: .15 * op)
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

/// Guirlande de Noël sous la bannière météo (affichée seulement en décembre)
class Garland extends StatefulWidget {
  const Garland({super.key});
  @override
  State<Garland> createState() => _GarlandState();
}

class _GarlandState extends State<Garland> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(seconds: 2))..repeat();
  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(child: AnimatedBuilder(animation: c, builder: (_, __) => CustomPaint(size: Size.infinite, painter: _GarlandPainter(c.value))));
  }
}

class _GarlandPainter extends CustomPainter {
  _GarlandPainter(this.t);
  final double t;
  static const colors = [Color(0xFFE24B4A), Color(0xFFFAC775), Color(0xFF378ADD), Color(0xFF639922)];

  @override
  void paint(Canvas canvas, Size s) {
    final wire = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..color = const Color(0xFF27500A);
    const n = 9;
    final path = Path()..moveTo(4, 4);
    final seg = (s.width - 8) / n;
    for (var i = 0; i < n; i++) {
      final x0 = 4 + seg * i;
      path.quadraticBezierTo(x0 + seg / 2, s.height * .75, x0 + seg, 4);
    }
    canvas.drawPath(path, wire);
    for (var i = 0; i < n; i++) {
      final x = 4 + seg * i + seg / 2;
      final y = s.height * .45 + 4;
      final on = ((t * 4 + i) % 4) < 2.6;
      final col = colors[i % colors.length];
      if (on) canvas.drawCircle(Offset(x, y), 9, Paint()..color = col.withValues(alpha: .25));
      canvas.drawCircle(Offset(x, y), 5, Paint()..color = on ? col : col.withValues(alpha: .45));
    }
  }

  @override
  bool shouldRepaint(_GarlandPainter o) => o.t != t;
}
