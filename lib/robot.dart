import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/cupertino.dart' show CupertinoRouteTransitionMixin;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'ciel.dart';
import 'data.dart';
import 'defi.dart' show kTourDebut;
import 'fete.dart';
import 'look.dart';
import 'main.dart';
import 'prefs.dart';
import 'robot_reperes.dart';
import 'social.dart';

// Mon robot : le maillot prend une couleur avec les km de l'année, les accessoires se gagnent en courant.
// Les images sont de petites planches animées, une par pièce, empilées une seule fois puis gardées.

class Maillot {
  const Maillot(this.km, this.nom, this.couleur);
  final int km;
  final String nom;
  final Color couleur;
}

const kMaillots = [
  Maillot(0, 'blanc', Color(0xFFF2F4F7)),
  Maillot(25, 'vert', Color(0xFF22A552)),
  Maillot(50, 'bleu', Color(0xFF2476F2)),
  Maillot(100, 'violet', Color(0xFF8A3DEB)),
  Maillot(200, 'rouge', Color(0xFFF0323B)),
  Maillot(350, 'noir', Color(0xFF2A303A)),
  Maillot(500, 'en or', Color(0xFFFFC02B)),
];

int niveauMaillot(double km) => kMaillots.lastIndexWhere((m) => km >= m.km);

class Accessoire {
  const Accessoire(this.cle, this.nom, this.comment, this.couches);
  final String cle, nom, comment;
  final List<String> couches;
}

const kAccessoires = [
  Accessoire('chaussures', 'Chaussures', 'Fais ta première sortie', ['cC', 'cB']),
  Accessoire('bandeau', 'Bandeau', 'Enregistre 3 sorties', ['bC', 'bB']),
  Accessoire('lunettes', 'Lunettes', 'Cours entre midi et 14 h', ['lun']),
  Accessoire('montre', 'Montre', 'Importe une sortie de ta montre', ['mon']),
  Accessoire('casque', 'Casque', 'Envoie un encouragement', ['cas']),
  Accessoire('lampe', 'Lampe frontale', 'Cours quand il fait nuit', ['lam']),
  Accessoire('medaille', 'Médaille', 'Cours 10 km d\u2019un coup', ['med']),
  Accessoire('cape', 'Cape', 'Cours 4 semaines de suite', ['cape']),
];

/// Accessoires gagnés d'après mes sorties (depuis le 1er janvier 2027)
Set<String> accessoiresGagnes(List rows) {
  final g = <String>{};
  final semaines = <int>{};
  var n = 0;
  for (final x in rows) {
    final fin = DateTime.tryParse('${x['created_at']}')?.toLocal(), km = (x['km'] as num?)?.toDouble() ?? 0;
    if (fin == null || km <= 0 || x['sport'] == 'marche' || fin.isBefore(kTourDebut)) continue;
    n++;
    final debut = fin.subtract(Duration(seconds: (x['seconds'] as num?)?.toInt() ?? 0));
    final midi = DateTime(debut.year, debut.month, debut.day, 12);
    if (debut.isBefore(midi.add(const Duration(hours: 2))) && fin.isAfter(midi)) g.add('lunettes');
    if (!ilFaitJour(debut) || !ilFaitJour(fin)) g.add('lampe');
    if (x['source'] != null) g.add('montre');
    if (km >= 10) g.add('medaille');
    semaines.add(DateTime.utc(fin.year, fin.month, fin.day).difference(DateTime.utc(2024, 1, 1)).inDays ~/ 7);
  }
  if (n >= 1) g.add('chaussures');
  if (n >= 3) g.add('bandeau');
  if (semaines.any((s) => [1, 2, 3].every((i) => semaines.contains(s + i)))) g.add('cape');
  return g;
}

/// Kilomètres de l'année en cours
double kmAnnee(List rows, [DateTime? quand]) {
  final a = (quand ?? DateTime.now()).year;
  return rows.fold(0.0, (s, x) {
    final d = DateTime.tryParse('${x['created_at']}')?.toLocal();
    return d == null || d.year != a || x['sport'] == 'marche' ? s : s + ((x['km'] as num?)?.toDouble() ?? 0);
  });
}

class RobotEtat {
  const RobotEtat({this.km = 0, this.gagnes = const {}, this.enleves = const {}, this.genre});
  final double km;
  final Set<String> gagnes, enleves;

  /// Choix fait sur la page du robot : 'H', 'F', 'N' (sans cheveux) ; null : d'après le profil
  final String? genre;
  int get niveau => niveauMaillot(km);
  Set<String> get portes => gagnes.difference(enleves);
  String get cheveux => genre ?? me?.genre ?? 'N';
  RobotEtat avec({double? km, Set<String>? gagnes, Set<String>? enleves, String? genre}) => RobotEtat(km: km ?? this.km, gagnes: gagnes ?? this.gagnes, enleves: enleves ?? this.enleves, genre: genre ?? this.genre);
}

final robot = ValueNotifier<RobotEtat>(const RobotEtat());

Future<void> chargeRobotLocal() async {
  final p = await SharedPreferences.getInstance();
  robot.value = RobotEtat(km: p.getDouble('robotKm') ?? 0, gagnes: {...?p.getStringList('robotGagnes')}, enleves: {...?p.getStringList('robotEnleves')}, genre: p.getString('robotGenre'));
}

void _garde() {
  final r = robot.value;
  SharedPreferences.getInstance().then((p) async {
    await p.setDouble('robotKm', r.km);
    await p.setStringList('robotGagnes', r.gagnes.toList());
    await p.setStringList('robotEnleves', r.enleves.toList());
    if (r.genre != null) await p.setString('robotGenre', r.genre!);
  }).catchError((_) {});
}

/// Ce qui vient d'être gagné depuis la dernière fois (vide à la toute première ouverture)
Future<List<String>> majRobot() async {
  final uid = sb.auth.currentUser?.id;
  if (uid == null) return const [];
  final rows = dedupeActs(await sb.from('activities').select('user_id,km,seconds,created_at,sport,source').eq('user_id', uid).gte('created_at', kTourDebut.toUtc().toIso8601String()).order('created_at'));
  final g = {...robot.value.gagnes, ...accessoiresGagnes(rows)};
  if (!g.contains('casque')) {
    try {
      final m = await sb.from('messages').select('id').eq('from_id', uid).neq('to_id', uid).like('body', '📣 %').limit(1);
      if ((m as List).isNotEmpty) g.add('casque');
    } catch (_) {}
  }
  final km = kmAnnee(rows), avant = robot.value;
  robot.value = avant.avec(km: km, gagnes: g);
  _garde();
  final p = await SharedPreferences.getInstance();
  final connu = p.getBool('robotConnu') ?? false;
  await p.setBool('robotConnu', true);
  if (!connu) return const [];
  return [
    if (robot.value.niveau > avant.niveau) 'Maillot ${kMaillots[robot.value.niveau].nom}',
    for (final a in kAccessoires) if (g.contains(a.cle) && !avant.gagnes.contains(a.cle)) a.nom,
  ];
}

/// Un accessoire gagné tout de suite, sans attendre la prochaine ouverture
void gagneRobot(String cle) {
  if (robot.value.gagnes.contains(cle)) return;
  robot.value = robot.value.avec(gagnes: {...robot.value.gagnes, cle});
  _garde();
}

// ---------------------------------------------------------------- Les images

const _colonnes = 8, _cw = 300.0, _ch = 364.0;

/// Pièces à empiler, du fond vers l'avant, avec leur teinte
List<(String, Color?)> couchesRobot(int niveau, Set<String> portes, String cheveux) {
  final c = kMaillots[niveau].couleur;
  return [
    ('base', null),
    if (niveau == 0) ('nu', null),
    if (!portes.contains('chaussures')) ('pieds', null),
    if (niveau > 0) ...[('mC', c), ('mB', null)],
    if (portes.contains('chaussures')) ...[('cC', c), ('cB', null)],
    if (portes.contains('cape')) ('cape', null),
    if (portes.contains('medaille')) ('med', null),
    if (portes.contains('montre')) ('mon', null),
    if (cheveux == 'H') ('hH', null),
    if (cheveux == 'F') ('hF', null),
    if (portes.contains('bandeau')) ...[('bC', c), ('bB', null)],
    if (portes.contains('lunettes')) ('lun', null),
    if (portes.contains('casque')) ('cas', null),
    if (portes.contains('lampe')) ('lam', null),
  ];
}

Future<ui.Image> _lis(String n) async {
  final d = await rootBundle.load('assets/robot/$n.webp');
  final c = await ui.instantiateImageCodec(d.buffer.asUint8List(d.offsetInBytes, d.lengthInBytes));
  final i = (await c.getNextFrame()).image;
  c.dispose();
  return i;
}

/// Empile les pièces en une seule image ([grand] : la grande image fixe)
Future<ui.Image> composeRobot(int niveau, Set<String> portes, String cheveux, {bool grand = false}) async {
  ui.Image? tout;
  for (final (n, teinte) in couchesRobot(niveau, portes, cheveux)) {
    final i = await _lis(grand ? 'g_$n' : n);
    final r = ui.PictureRecorder(), c = Canvas(r);
    if (tout != null) c.drawImage(tout, Offset.zero, Paint());
    c.drawImage(i, Offset.zero, Paint()..colorFilter = teinte == null ? null : ColorFilter.mode(teinte, BlendMode.modulate));
    final pic = r.endRecording(), w = i.width, h = i.height;
    final suite = await pic.toImage(w, h);
    pic.dispose();
    i.dispose();
    tout?.dispose();
    tout = suite;
  }
  return tout!;
}

/// Planche animée de mon robot, prête à dessiner
final plancheRobot = ValueNotifier<ui.Image?>(null);
String _pret = '', _voulu = '';

Future<void> preparePlanche() async {
  final r = robot.value, cle = '${r.niveau} ${r.portes.toList()..sort()} ${r.cheveux}';
  if (cle == _voulu) return;
  _voulu = cle;
  try {
    final i = await composeRobot(r.niveau, r.portes, r.cheveux);
    if (_voulu != cle) return i.dispose();
    final vieux = plancheRobot.value;
    plancheRobot.value = i;
    _pret = cle;
    WidgetsBinding.instance.addPostFrameCallback((_) => vieux?.dispose());
  } catch (_) {
    _voulu = _pret;
  }
}

bool _branche = false;
Future<void> chargeRobot() async {
  if (!_branche) {
    _branche = true;
    try {
      await chargeRobotLocal();
    } catch (_) {}
    robot.addListener(preparePlanche);
  }
  await preparePlanche();
}

void dessineRobot(Canvas c, ui.Image planche, int image, Rect ou) => c.drawImageRect(
    planche, Rect.fromLTWH(image % _colonnes * _cw, image ~/ _colonnes * _ch, _cw, _ch), ou, Paint()..filterQuality = FilterQuality.medium);

/// Où est la lampe du robot à l'écran
Offset lampeRobot(Rect r, int image) {
  final (x, y) = kLampe[image.clamp(0, kLampe.length - 1)];
  return Offset(r.left + r.width * x, r.top + r.height * y);
}

// ---------------------------------------------------------------- La lumière

const _chaud = Color(0xFFFFEFC8);

/// Faisceau : fort au centre, doux sur les bords, qui s'efface au loin
Paint _faisceau(Offset a, double angle, double demi, double longueur, double force, {Color couleur = _chaud, BlendMode mode = BlendMode.plus}) {
  const bord = [-1.0, -.82, -.6, -.35, 0.0, .35, .6, .82, 1.0], lum = [0.0, .1, .42, .78, 1.0, .78, .42, .1, 0.0];
  final z = math.min(.24, demi / (2 * math.pi));
  return Paint()
    ..blendMode = mode
    ..shader = ui.Gradient.sweep(a, [for (final l in lum) couleur.withValues(alpha: (l * force).clamp(0.0, 1.0))], [for (final b in bord) .5 + b * z], TileMode.clamp, 0, 2 * math.pi, (Matrix4.identity()
          ..translateByDouble(a.dx, a.dy, 0, 1)
          ..rotateZ(angle - math.pi)
          ..translateByDouble(-a.dx, -a.dy, 0, 1))
        .storage);
}

void _rayon(Canvas c, Size s, Offset a, double angle, double demi, double longueur, double force, {Color couleur = _chaud, BlendMode mode = BlendMode.plus}) {
  if (force <= 0 || longueur <= 1) return;
  final tout = Offset.zero & s;
  c.saveLayer(tout, Paint()..blendMode = mode);
  c.drawRect(tout, _faisceau(a, angle, demi, longueur, force, couleur: couleur, mode: BlendMode.srcOver));
  c.drawRect(
      tout,
      Paint()
        ..blendMode = BlendMode.dstIn
        ..shader = ui.Gradient.radial(a, longueur, const [Color(0xFF000000), Color(0xB8000000), Color(0x5C000000), Color(0x00000000)], const [0, .3, .75, 1]));
  c.restore();
}

void _eclat(Canvas c, Offset a, double r, double f) {
  f = f.clamp(0.0, 1.0);
  if (f <= 0) return;
  c.drawCircle(
      a,
      r,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(a, r, [_blanc(f), const Color(0xFFFFF6D2).withValues(alpha: f * .75), const Color(0xFFFFE6A0).withValues(alpha: f * .2), const Color(0x00FFE6A0)], const [0, .18, .5, 1]));
  final p = Paint()
    ..blendMode = BlendMode.plus
    ..color = const Color(0xFFFFFAE1).withValues(alpha: f * .55)
    ..strokeCap = StrokeCap.round
    ..strokeWidth = 1.5;
  c.drawLine(a - Offset(r * .9, 0), a + Offset(r * .9, 0), p);
  c.drawLine(a - Offset(0, r * .5), a + Offset(0, r * .5), p);
}

Color _blanc(double a) => Color.fromRGBO(255, 255, 255, a);
final _hasard = math.Random(3);
final _poudre = [for (var i = 0; i < 60; i++) (_hasard.nextDouble(), _hasard.nextDouble() * 2 - 1, .6 + _hasard.nextDouble() * 1.8, .05 + _hasard.nextDouble() * .12)];

void _poussiere(Canvas c, Offset a, double angle, double demi, double longueur, double f, double t) {
  for (final (u0, v, r, vit) in _poudre) {
    final u = (u0 + t * vit) % 1, b = angle + v * demi * .7, d = u * longueur * .95;
    c.drawCircle(
        a + Offset(math.cos(b) * d, math.sin(b) * d),
        r,
        Paint()
          ..blendMode = BlendMode.plus
          ..color = const Color(0xFFFFFAE4).withValues(alpha: (f * (1 - u) * .9 * math.sin(t * 2 + u0 * 20).abs()).clamp(0.0, 1.0)));
  }
}

double _lisse(double x) {
  x = x.clamp(0.0, 1.0);
  return x * x * (3 - 2 * x);
}

/// Le robot tourne la tête vers ce qu'il éclaire
void _vise(Canvas c, Size s, Offset a, RRect cible, double f, double noir, double t) {
  final b = cible.outerRect, d = b.center - a, angle = d.direction;
  var demi = .26;
  for (final k in [b.topLeft, b.topRight, b.bottomRight, b.bottomLeft]) {
    final z = (k - a).direction - angle;
    demi = math.max(demi, math.atan2(math.sin(z), math.cos(z)).abs() * 1.35);
  }
  demi = math.min(1.45, demi);
  final long = (d.distance + math.max(b.height, 90) * .9) * f, tout = Offset.zero & s;
  if (noir > 0) {
    c.saveLayer(tout, Paint());
    c.drawRect(tout, Paint()..color = const Color(0xFF010309).withValues(alpha: noir));
    if (f > .02) _rayon(c, s, a, angle, demi, long * 1.15, .75, mode: BlendMode.dstOut);
    if (f > .6) {
      for (var i = 6; i >= 0; i--) {
        c.drawRRect(cible.inflate(i * 9), Paint()..blendMode = BlendMode.dstOut..color = Color.fromRGBO(0, 0, 0, i == 0 ? 1 : .16));
      }
    }
    c.restore();
  }
  if (f <= .02) return;
  if (f > .6) {
    final g = _lisse((f - .6) / .4);
    for (var i = 5; i > 0; i--) {
      c.drawRRect(cible.inflate(i * 6), Paint()..blendMode = BlendMode.plus..color = const Color(0xFFFFE0A0).withValues(alpha: .05 * g));
    }
    c.drawRRect(
        cible,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.radial(b.topRight, b.width * 1.25, [const Color(0xFFFFF6DC).withValues(alpha: .62 * g), const Color(0xFFFFDE9A).withValues(alpha: .36 * g), const Color(0xFFE0A850).withValues(alpha: .2 * g)], const [0, .5, 1]));
    c.drawRRect(
        cible,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = const Color(0xFFFFFBEA).withValues(alpha: .9 * g));
  }
  _rayon(c, s, a, angle, demi, long * 1.15, .6);
  _rayon(c, s, a, angle, demi * .45, long, .4, couleur: const Color(0xFFFFFAE6));
  _poussiere(c, a, angle, demi, long, f, t);
}

// ---------------------------------------------------------------- Le robot posé en haut à droite de l'accueil

/// Place du robot dans la carte « Ma semaine »
final _ancre = GlobalKey();
Rect? _rectRobot; // à l'écran ; null : pas affiché
bool _cache = false; // pendant une transition, c'est elle qui le dessine
const kHautRobot = 104.0, kLargeRobot = kHautRobot * _cw / _ch;

class AncreRobot extends StatelessWidget {
  const AncreRobot({super.key});
  @override
  Widget build(BuildContext context) => SizedBox(key: _ancre, width: kLargeRobot, height: kHautRobot);
}

bool lampeActive(BuildContext c) => Prefs.lampe.value && !Prefs.batterySaver.value && cielPause == 0 && !MediaQuery.disableAnimationsOf(c);
bool get _nuit => nuitEssai ?? !ilFaitJour(DateTime.now());

/// Nuit imposée par les contrôles ; null : la vraie
bool? nuitEssai;

class RobotFlottant extends StatefulWidget {
  const RobotFlottant({super.key});
  @override
  State<RobotFlottant> createState() => _RobotFlottantState();
}

class _RobotFlottantState extends State<RobotFlottant> with SingleTickerProviderStateMixin {
  late final Ticker ticker;
  final image = ValueNotifier<int>(0), zone = ValueNotifier<Rect?>(null);
  double t = 0, dernier = -1, saut = 0;
  double? tap; // instant du dernier appui éclairé
  RRect? cible;
  Offset vu = Offset.zero;

  @override
  void initState() {
    super.initState();
    chargeRobot();
    ticker = createTicker((d) {
      final n = d.inMicroseconds / 1e6;
      if (n - dernier < .03) return; // 30 images par seconde suffisent
      saut = math.max(0, saut - (n - dernier) * 1.6);
      dernier = t = n;
      _rectRobot = plancheRobot.value == null ? null : place();
      zone.value = _rectRobot;
      image.value++;
    })
      ..start();
    GestureBinding.instance.pointerRouter.addGlobalRoute(pointe);
    majRobot().then((g) {
      if (!mounted || g.isEmpty) return;
      saut = 1;
      annonceRobot(context, g);
    }).catchError((_) {});
  }

  @override
  void dispose() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(pointe);
    ticker.dispose();
    image.dispose();
    zone.dispose();
    _rectRobot = null;
    super.dispose();
  }

  /// Un petit coup de lampe sur ce qu'on touche, la nuit
  void pointe(PointerEvent e) {
    if (e is PointerDownEvent) vu = e.position;
    if (e is! PointerUpEvent || (e.position - vu).distance > 12 || !mounted) return;
    if (!TickerMode.of(context) || !_nuit || !lampeActive(context) || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
    cible = _touche?.$1;
    tap = t;
  }

  Rect? place() {
    final b = _ancre.currentContext?.findRenderObject(), moi = context.findRenderObject();
    if (b is! RenderBox || !b.attached || !b.hasSize || moi is! RenderBox || !moi.hasSize) return null;
    final o = b.localToGlobal(Offset.zero, ancestor: moi), haut = MediaQuery.viewPaddingOf(context).top + 4;
    if (o.dy >= haut) return o & b.size;
    if (!Prefs.robotFixe.value) return o.dy < -b.size.height ? null : o & b.size;
    // on descend dans la page : il reste en haut et rapetisse
    final k = 1 - .38 * _lisse((haut - o.dy) / 110), w = b.size.width * k, h = b.size.height * k;
    return Rect.fromLTWH(o.dx + b.size.width - w + 4 * (1 - k), haut, w, h);
  }

  @override
  Widget build(BuildContext context) => Stack(fit: StackFit.expand, children: [
        IgnorePointer(child: RepaintBoundary(child: CustomPaint(size: Size.infinite, painter: _RobotPeintre(this)))),
        // la zone à toucher suit le robot
        ValueListenableBuilder<Rect?>(
          valueListenable: zone,
          builder: (_, r, __) {
            if (r == null) return const SizedBox();
            return Stack(children: [
              Positioned.fromRect(
                rect: r,
                child: Semantics(
                  button: true,
                  label: 'Mon robot',
                  child: GestureDetector(behavior: HitTestBehavior.translucent, onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const RobotPage()))),
                ),
              ),
            ]);
          },
        ),
      ]);
}

class _RobotPeintre extends CustomPainter {
  _RobotPeintre(this.e) : super(repaint: Listenable.merge([e.image, plancheRobot]));
  final _RobotFlottantState e;
  @override
  void paint(Canvas c, Size s) {
    final p = plancheRobot.value, r0 = e.mounted ? e.place() : null;
    if (p == null || r0 == null || _cache) return;
    final calme = MediaQuery.disableAnimationsOf(e.context) || Prefs.batterySaver.value;
    final dt = e.tap == null ? 9.0 : e.t - e.tap!;
    final vise = dt < .75 && e.cible != null;
    final i = calme
        ? 3
        : vise
            ? 31 + (8 * (dt < .5 ? _lisse(dt / .16) : 1 - _lisse((dt - .5) / .25))).round()
            : (e.t * 12).floor() % 32;
    final h = e.saut > 0 ? (math.sin(e.saut * math.pi * 3)).abs() * 26 * e.saut : 0.0, r = r0.translate(0, -h);
    final nuit = _nuit && lampeActive(e.context) && robot.value.portes.contains('lampe');
    final a = lampeRobot(r, i), k = r.height / kHautRobot;
    if (_nuit && lampeActive(e.context)) {
      if (vise) {
        final f = _lisse(dt / .18) * (1 - _lisse((dt - .5) / .25));
        _vise(c, s, a, e.cible!, f, 0, e.t);
      } else if (nuit) {
        _rayon(c, s, a, 1.82 + math.sin(e.t * 2.1) * .06, .36, 170 * k, .36);
      }
    }
    dessineRobot(c, p, i, r);
    if (vise || nuit) _eclat(c, a, (vise ? 52 : 26) * k, vise ? 1 - _lisse((dt - .5) / .25) * .4 : .75 + .08 * math.sin(e.t * 2.3));
  }

  @override
  bool shouldRepaint(_RobotPeintre o) => true;
}

(RRect, DateTime)? _touche;

/// À chaque doigt posé, partout dans l'appli : ce que la lampe devra éclairer
void noteAppui(BuildContext context, Offset ou) {
  if (plancheRobot.value != null && Prefs.lampe.value && cielPause == 0) _touche = (cibleTouchee(context, ou), DateTime.now());
}

/// La carte ou le bouton sous le doigt
RRect cibleTouchee(BuildContext context, Offset ou) {
  final h = MediaQuery.sizeOf(context);
  try {
    final r = HitTestResult();
    WidgetsBinding.instance.hitTestInView(r, ou, View.of(context).viewId);
    for (final x in r.path) {
      final t = x.target;
      if (t is! RenderDecoratedBox || !t.hasSize || t.size.height < 40 || t.size.width < 44 || t.size.height > h.height * .55) continue;
      final b = t.localToGlobal(Offset.zero) & t.size;
      return RRect.fromRectAndRadius(b, Radius.circular(math.min(20, b.shortestSide / 2)));
    }
  } catch (_) {}
  return RRect.fromRectAndRadius(Rect.fromCenter(center: ou, width: 84, height: 60), const Radius.circular(24));
}

// ---------------------------------------------------------------- Passer d'une page à l'autre

/// Le changement de page en cours, partagé par la page qui arrive et celle qui part :
/// le décor est le même derrière les deux, chacune ne montre donc que sa part d'écran
class _Passage {
  _Passage(this.animation, this.cible, this.place, this.present, this.nuit);
  final Animation<double> animation;
  final RRect cible;
  final Rect place;
  final bool present; // le robot était déjà à l'écran
  final bool nuit;
  bool get retour => animation.status == AnimationStatus.reverse;

  /// La part d'écran de la page du dessus
  Path dessus(Size s) {
    final v = animation.value;
    if (!retour) return Path()..addOval(Rect.fromCircle(center: cible.outerRect.center, radius: _ouverture(v, nuit, s, cible)));
    const fin = 2 * math.pi - .25;
    final a = lampeRobot(place, 39), g = _angle(1 - v);
    return Path()
      ..moveTo(a.dx, a.dy)
      ..arcTo(Rect.fromCircle(center: a, radius: s.width + s.height), g, math.max(0, fin - g), false)
      ..close();
  }
}

_Passage? _passage;

/// Avancée de la transition en cours (pour les contrôles)
double? get avanceLampe => _passage?.animation.value;

class LampeTransition extends PageTransitionsBuilder {
  const LampeTransition();

  /// Coupé dans les réglages, pendant une course, ou page ouverte sans toucher l'écran : transition habituelle
  static bool get active =>
      Prefs.lampe.value &&
      !Prefs.batterySaver.value &&
      cielPause == 0 &&
      plancheRobot.value != null &&
      _touche != null &&
      !WidgetsBinding.instance.platformDispatcher.accessibilityFeatures.disableAnimations;

  @override
  Duration get transitionDuration => Duration(milliseconds: !active ? 300 : !_nuit ? 420 : _rectRobot != null && cielPages.pile.length < 2 ? 950 : 620);
  @override
  Duration get reverseTransitionDuration => Duration(milliseconds: !active ? 300 : 600);

  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation, Widget child) {
    final ios = Theme.of(context).platform == TargetPlatform.iOS;
    final habituel = !active || route.fullscreenDialog || Navigator.of(context).userGestureInProgress;
    // iPhone : on garde le glissement du bord gauche pour revenir
    final Widget page = ios
        ? CupertinoRouteTransitionMixin.buildPageTransitions<T>(route, context, habituel ? animation : kAlwaysCompleteAnimation, habituel ? secondaryAnimation : kAlwaysDismissedAnimation, child)
        : habituel
            ? const PageTransitionsTheme().buildTransitions<T>(route, context, animation, secondaryAnimation, child)
            : child;
    return _LampePage(animation: animation, dessous: secondaryAnimation, actif: !habituel, child: page);
  }
}

class _LampePage extends StatefulWidget {
  const _LampePage({required this.animation, required this.dessous, required this.actif, required this.child});
  final Animation<double> animation, dessous;
  final bool actif;
  final Widget child;
  @override
  State<_LampePage> createState() => _LampePageState();
}

class _LampePageState extends State<_LampePage> {
  _Passage? mien;

  @override
  void initState() {
    super.initState();
    widget.animation.addStatusListener(etat);
    etat(widget.animation.status);
  }

  @override
  void didUpdateWidget(_LampePage o) {
    super.didUpdateWidget(o);
    if (o.animation == widget.animation) return;
    o.animation.removeStatusListener(etat);
    widget.animation.addStatusListener(etat);
  }

  @override
  void dispose() {
    widget.animation.removeStatusListener(etat);
    if (_passage == mien) _fini();
    super.dispose();
  }

  void _fini() {
    _passage = null;
    _cache = false;
  }

  void etat(AnimationStatus s) {
    if (!s.isAnimating) {
      if (mien != null && _passage == mien) _fini();
      return;
    }
    if (!widget.actif || _touche == null) return;
    final t = View.of(context).physicalSize / View.of(context).devicePixelRatio, h = View.of(context).viewPadding.top / View.of(context).devicePixelRatio;
    final recent = DateTime.now().difference(_touche!.$2).inMilliseconds < 1500, avant = mien;
    if (s == AnimationStatus.forward && avant == null && !recent) return; // ouverte toute seule (notification…)
    final r = avant == null && cielPages.pile.length <= 2 ? _rectRobot : null;
    mien = _Passage(
      widget.animation,
      avant?.cible ?? _touche!.$1,
      avant?.place ?? r ?? Rect.fromLTWH(t.width - kLargeRobot * .8 - 10, h + 6, kLargeRobot * .8, kHautRobot * .8),
      avant?.present ?? r != null,
      _nuit,
    );
    _passage = mien;
    _cache = true;
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: Listenable.merge([widget.animation, widget.dessous]),
        child: widget.child,
        builder: (context, page) {
          final p = _passage, joue = p != null && p == mien && widget.animation.status.isAnimating && plancheRobot.value != null;
          final sous = !joue && p != null && widget.dessous.status.isAnimating && plancheRobot.value != null;
          return Stack(fit: StackFit.passthrough, children: [
            ClipPath(
              clipper: joue || sous ? _Part(p!, sous, p.animation.value) : null,
              clipBehavior: joue || sous ? Clip.antiAlias : Clip.none,
              child: page,
            ),
            if (joue) Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _LampePeintre(p!.animation.value, p.retour, p.nuit, p.cible, p.place, plancheRobot.value!, p.present)))),
          ]);
        },
      );
}

class _Part extends CustomClipper<Path> {
  const _Part(this.p, this.sous, this.v);
  final _Passage p;
  final bool sous;
  final double v;
  @override
  Path getClip(Size size) => sous
      ? (Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(Offset.zero & size)
        ..addPath(p.dessus(size), Offset.zero))
      : p.dessus(size);
  @override
  bool shouldReclip(_Part o) => o.v != v || o.sous != sous || o.p != p;
}

/// Rayon du cercle où la nouvelle page apparaît
double _ouverture(double v, bool nuit, Size s, RRect c) {
  final u = _lisse(nuit ? (v - .6) / .4 : (v - .12) / .88), grand = math.sqrt(s.width * s.width + s.height * s.height);
  if (u <= 0) return 0;
  final r0 = nuit ? c.shortestSide * .5 : 0.0;
  return r0 + (grand - r0) * u * u;
}

double _angle(double e) => -.25 + _lisse((e - .1) / .8) * (math.pi + .95);

class _LampePeintre extends CustomPainter {
  _LampePeintre(this.v, this.retour, this.nuit, this.cible, this.robotEn, this.planche, this.present);
  final double v;
  final bool retour, nuit, present;
  final RRect cible;
  final Rect robotEn;
  final ui.Image planche;

  void _anneau(Canvas c, Offset o, double r, double f, Color co) {
    for (final (w, a) in const [(46.0, .1), (22.0, .2), (7.0, .6)]) {
      c.drawCircle(
          o,
          r,
          Paint()
            ..blendMode = nuit ? BlendMode.plus : BlendMode.srcOver
            ..style = PaintingStyle.stroke
            ..strokeWidth = w
            ..color = co.withValues(alpha: (a * f).clamp(0.0, 1.0)));
    }
  }

  @override
  void paint(Canvas c, Size s) {
    final tout = Offset.zero & s;
    if (retour) {
      // la lampe balaie l'écran ; la page d'avant réapparaît derrière la lumière
      final e = 1 - v, i = 31 + (8 * _lisse(e / .7)).round(), a = lampeRobot(robotEn, i), angle = _angle(e), d = s.width + s.height;
      final f = _lisse(e / .2) * (1 - _lisse((e - .8) / .2));
      if (nuit) {
        c.saveLayer(tout, Paint());
        c.drawRect(tout, Paint()..color = const Color(0xFF010309).withValues(alpha: .7 * _lisse(e / .22) * (1 - _lisse((e - .7) / .3))));
        _rayon(c, s, a, angle, .62, d * .8, 1, mode: BlendMode.dstOut);
        c.drawPath(
            Path()
              ..moveTo(a.dx, a.dy)
              ..arcTo(Rect.fromCircle(center: a, radius: d), -.25, math.max(0, angle - .12 + .25), false)
              ..close(),
            Paint()..blendMode = BlendMode.dstOut);
        c.restore();
        _rayon(c, s, a, angle, .42, d * .75, .85 * f);
        _rayon(c, s, a, angle, .15, d * .8, .8 * f, couleur: const Color(0xFFFFFCEE));
        _poussiere(c, a, angle, .4, d * .5, f, e * 2);
      } else {
        _rayon(c, s, a, angle, .3, d * .8, .9 * f, couleur: kYellow, mode: BlendMode.srcOver);
      }
      _robot(c, a, i, present ? 1 : f, nuit ? math.max(.5, f) : 0);
      return;
    }
    final o = cible.outerRect.center, r = _ouverture(v, nuit, s, cible), i = 31 + (8 * _lisse(v / .2)).round(), a = lampeRobot(robotEn, i);
    final vu = present ? 1 - _lisse((v - .8) / .2) : _lisse(v / .1) * (1 - _lisse((v - .8) / .2));
    if (!nuit) {
      _anneau(c, o, r, 1 - v, kYellow);
      _robot(c, a, i, vu, 0);
      return;
    }
    final noir = .84 * _lisse(v / .22), f = _lisse((v - .14) / .24), clign = v > .05 && v < .12 ? .25 : 1.0;
    if (r <= 0) {
      _vise(c, s, a, cible, f, noir, v);
    } else {
      final u = _lisse((v - .6) / .4);
      c.drawPath(
          Path()
            ..fillType = PathFillType.evenOdd
            ..addRect(tout)
            ..addOval(Rect.fromCircle(center: o, radius: r)),
          Paint()..color = const Color(0xFF010309).withValues(alpha: .84 * (1 - u)));
      final k = math.pow(1 - u, 1.6).toDouble();
      c.drawCircle(o, r, Paint()..shader = ui.Gradient.radial(o, r, [const Color(0xFFFFFAE8).withValues(alpha: .96 * k), const Color(0xFFFFEEBE).withValues(alpha: .95 * k), const Color(0xFFFFE296).withValues(alpha: math.min(1, 1.3 * k))], const [0, .7, 1]));
      _anneau(c, o, r, 1 - u * .7, _chaud);
    }
    _robot(c, a, i, vu, clign * vu);
  }

  void _robot(Canvas c, Offset a, int i, double visible, double lumiere) {
    if (visible <= 0) return;
    c.saveLayer(robotEn.inflate(4), Paint()..color = _blanc(visible.clamp(0.0, 1.0)));
    dessineRobot(c, planche, i, robotEn);
    c.restore();
    _eclat(c, a, 78 * robotEn.height / kHautRobot, lumiere);
  }

  @override
  bool shouldRepaint(_LampePeintre o) => o.v != v || o.retour != retour;
}

// ---------------------------------------------------------------- Annonce et page du robot

Future<void> annonceRobot(BuildContext context, List<String> gagnes) async {
  explose(context);
  await showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(gagnes.length == 1 ? '${gagnes.first} !' : 'Ton robot évolue !', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w900)),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        const SizedBox(height: 220, child: GrandRobot()),
        const SizedBox(height: 10),
        Text(gagnes.length == 1 ? 'Ton robot le porte déjà.' : gagnes.join(', '), textAlign: TextAlign.center, style: const TextStyle(fontSize: 16)),
      ]),
      actionsAlignment: MainAxisAlignment.center,
      actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Super !'))],
    ),
  );
}

/// Le robot en grand, qui respire et saute quand on le change
class GrandRobot extends StatefulWidget {
  const GrandRobot({super.key, this.niveau, this.portes, this.cheveux});
  final int? niveau;
  final Set<String>? portes;
  final String? cheveux;
  @override
  State<GrandRobot> createState() => _GrandRobotState();
}

class _GrandRobotState extends State<GrandRobot> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(seconds: 4))..repeat();
  ui.Image? image;
  String voulu = '';
  DateTime change = DateTime(2000);

  @override
  void initState() {
    super.initState();
    robot.addListener(charge);
    charge();
  }

  @override
  void didUpdateWidget(GrandRobot o) {
    super.didUpdateWidget(o);
    charge();
  }

  @override
  void dispose() {
    robot.removeListener(charge);
    c.dispose();
    image?.dispose();
    super.dispose();
  }

  Future<void> charge() async {
    final r = robot.value, n = widget.niveau ?? r.niveau, p = widget.portes ?? r.portes, g = widget.cheveux ?? r.cheveux;
    final cle = '$n ${p.toList()..sort()} $g';
    if (cle == voulu) return;
    voulu = cle;
    try {
      final i = await composeRobot(n, p, g, grand: true);
      if (!mounted || voulu != cle) return i.dispose();
      final vieux = image;
      setState(() {
        image = i;
        change = DateTime.now();
      });
      WidgetsBinding.instance.addPostFrameCallback((_) => vieux?.dispose());
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) => AspectRatio(
        aspectRatio: _cw / _ch,
        child: image == null
            ? const SizedBox()
            : AnimatedBuilder(
                animation: c,
                builder: (_, __) {
                  final calme = MediaQuery.disableAnimationsOf(context), e = DateTime.now().difference(change).inMilliseconds / 600;
                  final saut = calme || e > 1 ? 0.0 : math.sin(e * math.pi) * .07, t = calme ? 0.0 : c.value * 2 * math.pi;
                  return Transform(
                    alignment: const Alignment(0, .9),
                    transform: Matrix4.identity()
                      ..translateByDouble(0, -saut * 320, 0, 1)
                      ..rotateZ(math.sin(t) * .018)
                      ..scaleByDouble(1 + math.sin(t * 2) * .004, 1 - math.sin(t * 2) * .008 + saut * .3, 1, 1),
                    child: RawImage(image: image, fit: BoxFit.contain, filterQuality: FilterQuality.medium),
                  );
                },
              ),
      );
}

class RobotPage extends StatefulWidget {
  const RobotPage({super.key});
  @override
  State<RobotPage> createState() => _RobotPageState();
}

class _RobotPageState extends State<RobotPage> {
  int? essaiNiveau; // maillot pas encore gagné, juste pour voir
  final essais = <String>{};

  void change(RobotEtat e) {
    robot.value = e;
    _garde();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final r = robot.value, suivant = r.niveau + 1 < kMaillots.length ? kMaillots[r.niveau + 1] : null;
    final sombre = isDark(context) ? const Color(0xFFC6CEDA) : const Color(0xFF47525D);
    return Scaffold(
      appBar: AppBar(title: const Text('Mon robot', style: TextStyle(fontWeight: FontWeight.w800))),
      body: ListView(padding: EdgeInsets.fromLTRB(16, 0, 16, 24 + MediaQuery.paddingOf(context).bottom), children: [
        SizedBox(height: 300, child: Center(child: GrandRobot(niveau: essaiNiveau, portes: {...r.portes, ...essais}))),
        const SizedBox(height: 8),
        Glass(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(essaiNiveau != null ? 'Maillot ${kMaillots[essaiNiveau!].nom}, pour voir' : 'Maillot ${kMaillots[r.niveau].nom}', style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w900)),
            const SizedBox(height: 2),
            Text(suivant == null ? '${km1(r.km)} km cette année. Tu as le plus beau maillot !' : '${km1(r.km)} km cette année. Maillot ${suivant.nom} dans ${km1(suivant.km - r.km)} km.', style: TextStyle(fontSize: 15.5, color: sombre)),
            const SizedBox(height: 14),
            Row(children: [
              for (final (i, m) in kMaillots.indexed)
                Expanded(
                  child: Semantics(
                    button: true,
                    label: 'Maillot ${m.nom}, ${m.km} km${i <= r.niveau ? ', gagné' : ''}',
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => setState(() => essaiNiveau = i == r.niveau ? null : i),
                      child: Column(children: [
                        Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), color: (essaiNiveau ?? r.niveau) == i ? kYellow.withValues(alpha: .28) : null),
                          child: PetitMaillot(i, taille: 32, gagne: i <= r.niveau),
                        ),
                        const SizedBox(height: 3),
                        Text('${m.km}', style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
                      ]),
                    ),
                  ),
                ),
            ]),
          ]),
        ),
        const SizedBox(height: 14),
        Wrap(spacing: 8, children: [
          for (final (g, n) in const [('H', 'Homme'), ('F', 'Femme'), ('N', 'Sans cheveux')]) ChoiceChip(label: Text(n), selected: r.cheveux == g, onSelected: (_) => change(r.avec(genre: g))),
        ]),
        const SizedBox(height: 14),
        Glass(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(children: [
            for (final a in kAccessoires)
              if (r.gagnes.contains(a.cle))
                SwitchListTile(
                  tileColor: Colors.transparent,
                  title: Text(a.nom, style: const TextStyle(fontWeight: FontWeight.w800)),
                  subtitle: const Text('Gagné'),
                  value: !r.enleves.contains(a.cle),
                  onChanged: (v) => change(r.avec(enleves: v ? r.enleves.difference({a.cle}) : {...r.enleves, a.cle})),
                )
              else
                ListTile(
                  tileColor: Colors.transparent,
                  title: Text(a.nom, style: const TextStyle(fontWeight: FontWeight.w800)),
                  subtitle: Text(a.comment),
                  trailing: TextButton(onPressed: () => setState(() => essais.contains(a.cle) ? essais.remove(a.cle) : essais.add(a.cle)), child: Text(essais.contains(a.cle) ? 'Enlever' : 'Essayer')),
                ),
          ]),
        ),
        const SizedBox(height: 14),
        const ReglagesRobot(),
      ]),
    );
  }
}

/// Les deux réglages, ici et dans Préférences
class ReglagesRobot extends StatelessWidget {
  const ReglagesRobot({super.key});
  @override
  Widget build(BuildContext context) => Glass(
        padding: EdgeInsets.zero,
        child: Column(children: [
          for (final (t, d, k, n) in [
            ('Effet de lampe', 'Le robot éclaire ce que tu touches et ouvre les pages avec sa lumière', 'pf_lampe', Prefs.lampe),
            ('Robot toujours visible', 'Il reste en haut à droite quand tu descends sur l\u2019accueil', 'pf_robot_fixe', Prefs.robotFixe),
          ])
            ValueListenableBuilder<bool>(
              valueListenable: n,
              builder: (_, v, __) => SwitchListTile(tileColor: Colors.transparent, title: Text(t, style: const TextStyle(fontWeight: FontWeight.w700)), subtitle: Text(d), value: v, onChanged: (x) => Prefs.set(k, n, x)),
            ),
        ]),
      );
}

/// Petit maillot de couleur : où en est un coureur
class PetitMaillot extends StatelessWidget {
  const PetitMaillot(this.niveau, {super.key, this.taille = 20, this.gagne = true});
  final int niveau;
  final double taille;
  final bool gagne;
  @override
  Widget build(BuildContext context) => Opacity(opacity: gagne ? 1 : .35, child: CustomPaint(size: Size(taille, taille * .95), painter: _MaillotPeintre(kMaillots[niveau].couleur)));
}

class _MaillotPeintre extends CustomPainter {
  const _MaillotPeintre(this.couleur);
  final Color couleur;
  @override
  void paint(Canvas c, Size s) {
    c.scale(s.width / 40);
    final p = Path()
      ..moveTo(13, 3)
      ..quadraticBezierTo(20, 9, 27, 3)
      ..lineTo(38, 10)
      ..lineTo(33, 19)
      ..lineTo(28, 16)
      ..lineTo(28, 36)
      ..lineTo(12, 36)
      ..lineTo(12, 16)
      ..lineTo(7, 19)
      ..lineTo(2, 10)
      ..close();
    c.drawPath(p, Paint()..color = couleur);
    c.drawPath(
        p,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8
          ..strokeJoin = StrokeJoin.round
          ..color = const Color(0xB3FFFFFF));
  }

  @override
  bool shouldRepaint(_MaillotPeintre o) => o.couleur != couleur;
}
