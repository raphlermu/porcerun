import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'prefs.dart';

const _yellow = Color(0xFFFF5A1F);

/// Fond « nuit topo » : noir profond, courbes de niveau et lueur vert fluo.
class StripesBackdrop extends StatelessWidget {
  const StripesBackdrop({super.key});
  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(child: ValueListenableBuilder<bool>(valueListenable: Prefs.nouvelleVue, builder: (_, v, __) => CustomPaint(painter: _TopoPainter(Theme.of(context).brightness == Brightness.dark, v), child: const SizedBox.expand())));
  }
}

class _TopoPainter extends CustomPainter {
  const _TopoPainter(this.dark, this.nouvelle);
  final bool dark, nouvelle;
  @override
  void paint(Canvas canvas, Size s) {
    canvas.drawRect(Offset.zero & s, Paint()..color = dark ? (nouvelle ? const Color(0xFF0F131C) : const Color(0xFF121418)) : const Color(0xFFF2F2F0));
    // lueurs
    void glow(Offset c, double r, Color col) {
      canvas.drawCircle(c, r, Paint()..shader = RadialGradient(colors: [col, col.withValues(alpha: 0)]).createShader(Rect.fromCircle(center: c, radius: r)));
    }
    glow(Offset(s.width * .9, s.height * .08), s.width * .8, _yellow.withValues(alpha: dark && nouvelle ? .16 : .07));
    if (dark && nouvelle) glow(Offset(s.width * .05, s.height * .95), s.width * .7, _yellow.withValues(alpha: .10));
    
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
    topo(Offset(s.width * .78, s.height * .22), s.width * .07, 11, .4, dark ? const Color(0x0DFFFFFF) : const Color(0x0D000000));
    topo(Offset(s.width * .15, s.height * .72), s.width * .08, 9, 1.3, dark ? const Color(0x0BFFFFFF) : const Color(0x0B000000));
    topo(Offset(s.width * .78, s.height * .22), s.width * .07, 2, .4, _yellow.withValues(alpha: .18));
  }

  @override
  bool shouldRepaint(covariant _TopoPainter old) => old.dark != dark || old.nouvelle != nouvelle;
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

Color kYellow = const Color(0xFFFF5A1F);

/// Thèmes (Original + 5 thèmes de Noël), choix enregistré
class NoelTheme {
  const NoelTheme(this.name, this.accent, {this.fir = false, this.ice = false, this.cane = false, this.bow = false, this.snow = false, this.lights = const [Color(0xFFFFE8A3)], this.ball});
  final String name;
  final Color accent;
  final bool fir, ice, cane, bow, snow;
  final List<Color> lights;
  final Color? ball;
}

const kThemes = [
  NoelTheme('Original', Color(0xFFFF5A1F), lights: []),
  NoelTheme('Sapin doré', Color(0xFFFF5A1F), fir: true, ball: Color(0xFFD42F2F)),
  NoelTheme('Multicolore', Color(0xFFD42F2F), fir: true, snow: true, lights: [Color(0xFFFF5A5A), Color(0xFFFFD34D), Color(0xFF5AB0FF), Color(0xFF7BD66B), Color(0xFFFF8AD0)]),
  NoelTheme('Givre', Color(0xFF2F7FD4), ice: true, snow: true, lights: [Color(0xFFFFFFFF), Color(0xFFBFE3FF)]),
  NoelTheme('Rouge et or', Color(0xFFB3122E), fir: true, bow: true, lights: [Color(0xFFFFD87A)], ball: Color(0xFFE8B84A)),
  NoelTheme("Sucre d'orge", Color(0xFFE0313B), cane: true),
];

final themeIdx = ValueNotifier<int>(DateTime.now().month == 12 ? 1 : 0);
NoelTheme get curTheme => kThemes[themeIdx.value.clamp(0, kThemes.length - 1)];
Future<void> loadTheme() async {
  final p = await SharedPreferences.getInstance();
  themeIdx.value = p.getInt('theme') ?? (DateTime.now().month == 12 ? 1 : 0);
  kYellow = curTheme.accent;
}

Future<void> setTheme(int i) async {
  kYellow = kThemes[i].accent;
  themeIdx.value = i;
  // redessine tout l'écran en place (on reste sur la page actuelle)
  void r(Element e) {
    e.markNeedsBuild();
    e.visitChildren(r);
  }
  WidgetsBinding.instance.rootElement?.visitChildren(r);
  (await SharedPreferences.getInstance()).setInt('theme', i);
}

/// Guirlande autour de la bannière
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
      IgnorePointer(child: AnimatedBuilder(animation: c, builder: (_, __) => CustomPaint(size: Size.infinite, painter: _GarlandPainter(c.value, curTheme))));
}

class _GarlandPainter extends CustomPainter {
  _GarlandPainter(this.t, this.th);
  final double t;
  final NoelTheme th;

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
    if (th.cane) {
      final rr = RRect.fromRectAndRadius(Rect.fromLTWH(m - 2, m - 2, w + 4, h + 4), const Radius.circular(20));
      canvas.drawRRect(rr, Paint()..style = PaintingStyle.stroke..strokeWidth = 7..color = Colors.white);
      final path = Path()..addRRect(rr);
      final red = Paint()..style = PaintingStyle.stroke..strokeWidth = 7..color = const Color(0xFFE0313B);
      for (final mt in path.computeMetrics()) {
        for (double d = (t * 14) % 14; d < mt.length; d += 14) canvas.drawPath(mt.extractPath(d, d + 7), red);
      }
    }
    if (th.fir || th.ice) {
      final greens = th.ice ? const [Color(0xFFDDEBF5), Color(0xFFFFFFFF), Color(0xFFB9D3E8)] : const [Color(0xFF1F3D14), Color(0xFF2E5A1C), Color(0xFF3E7026)];
      final needle = Paint()..strokeWidth = 1.6..strokeCap = StrokeCap.round;
      for (final p in pts) {
        for (var k = 0; k < 3; k++) {
          final a = r.nextDouble() * 6.28, l = 4 + r.nextDouble() * 4;
          canvas.drawLine(p, p + Offset(math.cos(a) * l, math.sin(a) * l), needle..color = greens[k]);
        }
      }
    }
    final step = (t * 3).floor();
    for (var i = 0; i < pts.length; i++) {
      final p = pts[i];
      if (th.lights.isNotEmpty && i % 5 == 0) {
        final o = p + Offset((r.nextDouble() - .5) * 6, (r.nextDouble() - .5) * 6);
        final on = (i ~/ 5 + step) % 3 != 0;
        final col = th.lights[(i ~/ 5) % th.lights.length];
        canvas.drawCircle(o, on ? 5.5 : 3, Paint()..color = col.withValues(alpha: on ? .35 : .1));
        canvas.drawCircle(o, 2, Paint()..color = col.withValues(alpha: on ? 1 : .4));
      }
      if (th.ball != null && i % 23 == 11) {
        canvas.drawCircle(p + const Offset(2, 3), 3.4, Paint()..color = th.ball!);
        canvas.drawCircle(p + const Offset(1, 2), 1, Paint()..color = Colors.white.withValues(alpha: .6));
      }
    }
    if (th.bow) {
      for (final c in [Offset(s.width / 2, m), Offset(s.width / 2, m + h + 10)]) {
        final red = Paint()..color = const Color(0xFFC8102E);
        canvas.save();
        canvas.translate(c.dx, c.dy);
        canvas.drawOval(Rect.fromCenter(center: const Offset(-9, 0), width: 18, height: 10), red);
        canvas.drawOval(Rect.fromCenter(center: const Offset(9, 0), width: 18, height: 10), red);
        canvas.drawPath(Path()..moveTo(-2, 0)..lineTo(-8, 16)..lineTo(-3, 14)..close()..moveTo(2, 0)..lineTo(8, 16)..lineTo(3, 14)..close(), red);
        canvas.drawCircle(Offset.zero, 3.5, Paint()..color = const Color(0xFFE8B84A));
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(_GarlandPainter o) => true;
}

/// Neige qui tombe (derrière le contenu)
class Snow extends StatefulWidget {
  const Snow({super.key});
  @override
  State<Snow> createState() => _SnowState();
}

class _SnowState extends State<Snow> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(seconds: 12))..repeat();
  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(child: AnimatedBuilder(animation: c, builder: (_, __) => CustomPaint(size: Size.infinite, painter: _SnowPainter(c.value, curTheme.ice))));
}

class _SnowPainter extends CustomPainter {
  _SnowPainter(this.t, this.ice);
  final double t;
  final bool ice;
  @override
  void paint(Canvas canvas, Size s) {
    final r = math.Random(3);
    final fill = Paint()..color = ice ? const Color(0xB39DBEDC) : Colors.white;
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .6
      ..color = const Color(0x22000000);
    for (var i = 0; i < 45; i++) {
      final x0 = r.nextDouble() * s.width, sp = .5 + r.nextDouble(), ph = r.nextDouble(), rad = 1.2 + r.nextDouble() * 2.2;
      final y = ((t * sp + ph) % 1) * (s.height + 20) - 10;
      final x = x0 + math.sin((t * 6.28 * 2) + i) * 8;
      canvas.drawCircle(Offset(x, y), rad, fill);
      if (!ice) canvas.drawCircle(Offset(x, y), rad, edge);
    }
  }

  @override
  bool shouldRepaint(_SnowPainter o) => true;
}
