import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

/// Thème Noël (choix enregistré, activé par défaut en décembre)
final noelTheme = ValueNotifier<bool>(DateTime.now().month == 12);
Future<void> loadTheme() async {
  final p = await SharedPreferences.getInstance();
  noelTheme.value = p.getBool('noel') ?? DateTime.now().month == 12;
}

Future<void> setNoel(bool v) async {
  noelTheme.value = v;
  (await SharedPreferences.getInstance()).setBool('noel', v);
}

/// Guirlande de sapin lumineuse autour de la bannière
class Garland extends StatefulWidget {
  const Garland({super.key});
  @override
  State<Garland> createState() => _GarlandState();
}

class _GarlandState extends State<Garland> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(seconds: 3))..repeat();
  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      IgnorePointer(child: AnimatedBuilder(animation: c, builder: (_, __) => CustomPaint(size: Size.infinite, painter: _GarlandPainter(c.value))));
}

class _GarlandPainter extends CustomPainter {
  _GarlandPainter(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size s) {
    const m = 6.0;
    final w = s.width - 2 * m, h = s.height - 2 * m - 8;
    final pts = <Offset>[];
    for (double x = 0; x <= w; x += 2) pts.add(Offset(m + x, m + math.sin(math.pi * x / w) * 5));
    for (double y = 0; y <= h; y += 2) pts.add(Offset(m + w, m + y));
    for (double x = w; x >= 0; x -= 2) pts.add(Offset(m + x, m + h + math.sin(math.pi * x / w) * 10));
    for (double y = h; y >= 0; y -= 2) pts.add(Offset(m, m + y));
    final r = math.Random(7);
    final greens = [const Color(0xFF1F3D14), const Color(0xFF2E5A1C), const Color(0xFF3E7026)];
    final needle = Paint()
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    for (final p in pts) {
      for (var k = 0; k < 3; k++) {
        final a = r.nextDouble() * 6.28, l = 4 + r.nextDouble() * 4;
        canvas.drawLine(p, p + Offset(math.cos(a) * l, math.sin(a) * l), needle..color = greens[k]);
      }
    }
    final step = (t * 3).floor();
    for (var i = 0; i < pts.length; i++) {
      final p = pts[i];
      if (i % 5 == 0) {
        final o = p + Offset((r.nextDouble() - .5) * 6, (r.nextDouble() - .5) * 6);
        final on = (i ~/ 5 + step) % 3 != 0;
        canvas.drawCircle(o, on ? 5 : 3, Paint()..color = const Color(0xFFFFD678).withValues(alpha: on ? .35 : .1));
        canvas.drawCircle(o, 1.8, Paint()..color = on ? const Color(0xFFFFE8A3) : const Color(0xFFB89A5A));
      }
      if (i % 23 == 11) {
        canvas.drawCircle(p + const Offset(2, 3), 3.2, Paint()..color = const Color(0xFFD42F2F));
        canvas.drawCircle(p + const Offset(1, 2), 1, Paint()..color = Colors.white.withValues(alpha: .6));
      }
    }
  }

  @override
  bool shouldRepaint(_GarlandPainter o) => o.t != t;
}
