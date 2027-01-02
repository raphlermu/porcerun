import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'look.dart';
import 'main.dart';
import 'prefs.dart';
import 'update.dart' show kBuild;
import 'weather.dart';

/// Thème « Météo en live » : le fond suit la météo, le jour, la nuit et la saison.
/// Tout se dessine derrière les cartes et les textes : rien ne passe devant.
enum Temps { pluie, orage, neige, soleil, eclaircies, nuages, vent, brouillard }

Temps tempsDe(WeatherNow w) => switch (w.sky) {
      Sky.storm => Temps.orage,
      Sky.snow => Temps.neige,
      Sky.rain => Temps.pluie,
      Sky.fog => Temps.brouillard,
      _ when (w.wind ?? 0) >= 38 => Temps.vent,
      Sky.clear => Temps.soleil,
      Sky.partly => Temps.eclaircies,
      Sky.cloudy => Temps.nuages,
    };

// Lever et coucher du soleil en Moselle, heure locale, milieu de chaque mois
const _lever = [8.4, 7.7, 6.8, 6.7, 5.8, 5.4, 5.7, 6.4, 7.1, 7.9, 7.6, 8.3];
const _coucher = [17.0, 17.9, 18.6, 20.4, 21.1, 21.7, 21.5, 20.8, 19.7, 18.6, 16.9, 16.6];
bool ilFaitJour(DateTime d) {
  final h = d.hour + d.minute / 60;
  return h >= _lever[d.month - 1] && h < _coucher[d.month - 1];
}

/// 0 hiver, 1 printemps, 2 été, 3 automne
int saisonDe(DateTime d) => d.month == 12 || d.month < 3 ? 0 : d.month ~/ 3;

/// Météo choisie à la main pour l'essai ; null : la vraie
(Temps, bool)? cielEssai;
Temps _dernier = Temps.nuages;
final ciel = ValueNotifier<(Temps, bool)>((Temps.nuages, ilFaitJour(DateTime.now())));

void majCiel() {
  final w = meteoActuelle.value;
  if (w != null && tempsDe(w) != _dernier) {
    _dernier = tempsDe(w);
    SharedPreferences.getInstance().then((p) => p.setInt('ciel', _dernier.index)).catchError((_) => false);
  }
  ciel.value = cielEssai ?? (_dernier, ilFaitJour(DateTime.now()));
}

Future<void> chargeCiel() async {
  final i = (await SharedPreferences.getInstance()).getInt('ciel') ?? Temps.nuages.index;
  _dernier = Temps.values[i.clamp(0, Temps.values.length - 1)];
  meteoActuelle.addListener(majCiel);
  majCiel();
}

/// Sur les pages ouvertes par-dessus l'accueil, un voile adoucit le décor : on y lit plus de texte
final cielVoile = ValueNotifier<bool>(false);
final cielPages = _Pages();

class _Pages extends NavigatorObserver {
  final pile = <Route<dynamic>>[];
  void _maj() => WidgetsBinding.instance.addPostFrameCallback((_) => cielVoile.value = pile.length > 1 && pile.last.settings.name != 'essaiMeteo');
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PageRoute) pile.add(route);
    _maj();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => didRemove(route, previousRoute);
  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pile.remove(route);
    _maj();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final i = pile.indexWhere((r) => r == oldRoute);
    if (i >= 0) pile.removeAt(i);
    if (newRoute is PageRoute) pile.insert(i < 0 ? pile.length : i, newRoute);
    _maj();
  }
}

/// Écrans de course ouverts : le fond se fige, pour la lisibilité et la batterie
int cielPause = 0;

/// Fond d'une ligne de liste ou d'un petit titre posé sur le décor ; null en thème standard
Color? fondLisible(BuildContext c) => themeIdx.value != 1 ? null : isDark(c) ? const Color(0xD9222B39) : const Color(0xEBFFFFFF);

/// Ligne de liste : une carte en « Météo en live », un simple trait dessous en standard
BoxDecoration ligneListe(BuildContext c) => fondLisible(c) == null
    ? BoxDecoration(border: Border(bottom: BorderSide(color: isDark(c) ? const Color(0x1FFFFFFF) : const Color(0xFFE2E2DE))))
    : BoxDecoration(color: fondLisible(c), borderRadius: BorderRadius.circular(18));
EdgeInsets margeListe() => EdgeInsets.only(bottom: themeIdx.value == 1 ? 8 : 0);

/// Petit titre ou texte posé sur le décor : un fond clair ou foncé dessous
Widget surDecor(BuildContext c, Widget child) => fondLisible(c) == null
    ? child
    : Container(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7), decoration: BoxDecoration(color: fondLisible(c), borderRadius: BorderRadius.circular(14)), child: child);

// ---------------------------------------------------------------- Cartes : la pluie y rebondit, la neige s'y pose

final _bords = <_BordCielState>{};

class BordCiel extends StatefulWidget {
  const BordCiel({super.key, required this.child});
  final Widget child;
  @override
  State<BordCiel> createState() => _BordCielState();
}

class _BordCielState extends State<BordCiel> {
  bool visible = true;
  ScrollableState? liste;
  @override
  void initState() {
    super.initState();
    _bords.add(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    visible = TickerMode.of(context); // faux quand une autre page recouvre celle-ci
    liste = Scrollable.maybeOf(context);
  }

  @override
  void dispose() {
    _bords.remove(this);
    super.dispose();
  }

  /// Bord haut de la carte à l'écran ; null si elle est cachée
  Rect? bord(double hauteur) {
    if (!visible || !mounted) return null;
    final b = context.findRenderObject();
    if (b is! RenderBox || !b.attached || !b.hasSize || b.size.width < 90) return null;
    final o = b.localToGlobal(Offset.zero);
    if (o.dy < 20 || o.dy > hauteur - 60) return null;
    final l = liste;
    if (l != null && l.mounted) {
      final v = l.context.findRenderObject();
      if (v is RenderBox && v.attached && v.hasSize) {
        final h = v.localToGlobal(Offset.zero).dy;
        if (o.dy < h + 8 || o.dy > h + v.size.height - 4) return null;
      }
    }
    return o & b.size;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

// ---------------------------------------------------------------- Couleurs

Color _c(int v) => Color(0xFF000000 | v);
Color _mix(Color a, Color b, double t) => Color.lerp(a, b, t)!;
const _b = Color(0xFFFFFFFF), _n = Color(0xFF000000);

class _Pal {
  const _Pal(this.ciel, this.colline, this.mur, this.sol, this.nuage);
  final List<int> ciel, colline, mur, nuage; // mur : éclairé, à l'ombre, toit
  final int sol;
}

const _jour = {
  Temps.pluie: _Pal([0xA6B9C5, 0xC6D3DB, 0xE4EAED], [0x93AB9E, 0x6F8F7F], [0xCDD2D0, 0x9BA6AB, 0x8A625A], 0x5F7C6C, [0xE0E7EB, 0xB4C1CA, 0x8C9DA9]),
  Temps.orage: _Pal([0x8B92A8, 0xAFB5C6, 0xD8DBE4], [0x7D8F8C, 0x5D7370], [0xB8B9C2, 0x85879A, 0x655560], 0x4F6463, [0xABB0C1, 0x7C8298, 0x5A5F77]),
  Temps.neige: _Pal([0xB2C3D6, 0xD1DDE8, 0xF1F5F9], [0xE0E9F1, 0xF5F8FB], [0xDCCDBC, 0xA79C9E, 0xFFFFFF], 0xEDF2F7, [0xFFFFFF, 0xDCE4EE, 0xADBCCD]),
  Temps.soleil: _Pal([0x6FB8EE, 0xABD7F6, 0xE8F6FE], [0xA2CF8B, 0x74B566], [0xFFF1D6, 0xDCC29A, 0xCE6747], 0x5BA553, [0xFFFFFF, 0xE6EFF6, 0xB2C7D8]),
  Temps.eclaircies: _Pal([0x86BEE6, 0xB6D8EE, 0xE9F4FA], [0xA2CB90, 0x77B06C], [0xF9ECD3, 0xD3BC98, 0xC36449], 0x5E9F58, [0xFFFFFF, 0xE2EBF2, 0xACC0D0]),
  Temps.nuages: _Pal([0x9FB4C3, 0xC2D0DA, 0xE6ECF0], [0xA3BBA0, 0x7C9F80], [0xE8DFCC, 0xB7AA94, 0xA4614D], 0x648A6B, [0xFFFFFF, 0xDCE4EA, 0xA5B5C2]),
  Temps.vent: _Pal([0xA3B9C9, 0xCBD7DC, 0xEFEADD], [0xAFBC94, 0x8BA06F], [0xEFE0C6, 0xBFA88A, 0xAF6549], 0x748B57, [0xFFFFFF, 0xE2E6E6, 0xB0BCC2]),
  Temps.brouillard: _Pal([0xB6C0C4, 0xCDD5D7, 0xE5EAEB], [0xB3BEC0, 0x9CA9AC], [0xC6CDCE, 0xA0A9AC, 0x8C979B], 0x8C9A9E, [0xE6EBEC, 0xC6CFD2, 0xA4B0B4]),
};
const _nuit = {
  Temps.pluie: _Pal([0x15212B, 0x273A47, 0x435A67], [0x2F4A50, 0x20363C], [0x4A5D6C, 0x303F4D, 0x1E2B36], 0x13212A, [0x536774, 0x364753, 0x1E2B35]),
  Temps.orage: _Pal([0x0F111A, 0x222538, 0x45445C], [0x282C3F, 0x1B1E2D], [0x3C4059, 0x262A3D, 0x171926], 0x0D0F18, [0x4E516B, 0x2E3147, 0x181A28]),
  Temps.neige: _Pal([0x1C2740, 0x34435F, 0x64759A], [0x8E9EBB, 0xA9B7CF], [0x85839A, 0x585C78, 0xD3DDEE], 0x93A3C0, [0x7A89A8, 0x4E5C7E, 0x2E3A58]),
  Temps.soleil: _Pal([0x050A1E, 0x13204C, 0x40528C], [0x22315F, 0x172446], [0x3B4C82, 0x233261, 0x141E40], 0x0D1530, [0x45558A, 0x2A3869, 0x182349]),
  Temps.eclaircies: _Pal([0x080E22, 0x18264E, 0x445688], [0x24335C, 0x182545], [0x3D4E80, 0x25345F, 0x161F3F], 0x0E1630, [0x50608F, 0x313F6C, 0x1A254A]),
  Temps.nuages: _Pal([0x121B2B, 0x25344A, 0x485A75], [0x26384A, 0x1A2936], [0x42506B, 0x2B374D, 0x1A2436], 0x101A26, [0x596A85, 0x394860, 0x202B3F]),
  Temps.vent: _Pal([0x191A26, 0x343140, 0x665560], [0x35363F, 0x26272F], [0x51495A, 0x352F3E, 0x201C28], 0x16161D, [0x6A6070, 0x453E4E, 0x28242F]),
  Temps.brouillard: _Pal([0x1D262C, 0x38454C, 0x66747B], [0x4B585E, 0x394549], [0x55626A, 0x3F4A51, 0x2B353B], 0x232D32, [0x6B7980, 0x4B585F, 0x303B42]),
};
// Feuillage : en lumière, moyen, à l'ombre
const _arbres = [
  [0xB5A58C, 0x8A7A64, 0x5E5142],
  [0xFFE4EC, 0xF4B0C5, 0xC6758F],
  [0xA9DE88, 0x62B154, 0x317738],
  [0xF9C35E, 0xDC8136, 0x8F4721],
];
const _feuilles = [
  [0xC07A35, 0xD9A03E, 0x9C5A2C, 0x8A6A3C], // hiver : les dernières feuilles mortes
  [0xFBC4D4, 0xFFE1EA, 0xF6A8BF, 0xFFFFFF], // printemps : pétales de cerisier
  [0x6FB554, 0x93CC6B, 0x4E9A47, 0xA9D67C], // été : feuilles vertes
  [0xE8772E, 0xF2B33D, 0xC4472A, 0xA0662E], // automne
];

// ---------------------------------------------------------------- Décor fixe, dessiné une fois puis gardé en image

class _Decor {
  _Decor(this.cle, this.pal);
  final String cle;
  final _Pal pal;
  late final ui.Image fond, loin, pres;
  final nuages = <ui.Image>[], gouttes = <ui.Image>[], flocons = <ui.Image>[];
  void dispose() {
    for (final i in [fond, loin, pres, ...nuages, ...gouttes, ...flocons]) {
      i.dispose();
    }
  }
}

Future<ui.Image> _image(double w, double h, double z, void Function(Canvas) f) async {
  final r = ui.PictureRecorder(), c = Canvas(r);
  c.scale(z);
  f(c);
  final p = r.endRecording();
  final i = await p.toImage((w * z).ceil(), (h * z).ceil());
  p.dispose();
  return i;
}

void _pose(Canvas c, ui.Image i, Rect r, [double a = 1]) =>
    c.drawImageRect(i, Rect.fromLTWH(0, 0, i.width.toDouble(), i.height.toDouble()), r, Paint()..filterQuality = FilterQuality.medium..color = Color.fromRGBO(0, 0, 0, a));

/// Boule éclairée d'en haut à gauche
void _boule(Canvas c, double x, double y, double s, List<Color> l, [List<double>? pas]) => c.drawCircle(
    Offset(x, y), s, Paint()..shader = ui.Gradient.radial(Offset(x - s * .15, y - s * .2), s * 1.2, l, pas ?? [for (var i = 0; i < l.length; i++) i / (l.length - 1)], TileMode.clamp, null, Offset(x - s * .35, y - s * .45), 0));

Future<_Decor> _fabrique(String cle, Temps temps, bool jour, int saison, double haut, double z) async {
  final pal = (jour ? _jour : _nuit)[temps]!, d = _Decor(cle, pal), g = math.Random(5);
  double r(double a, double b) => a + g.nextDouble() * (b - a);
  const w = 390.0;
  final neige = temps == Temps.neige, lampes = !jour || temps == Temps.orage || temps == Temps.pluie || neige || temps == Temps.brouillard;
  final k0 = _c(pal.colline[0]), k1 = _c(pal.colline[1]), sol = _c(pal.sol), a = _c(pal.mur[0]), o = _c(pal.mur[1]), t = _c(pal.mur[2]);
  final dy = haut - 780; // dessin calé sur le bas de l'écran

  d.fond = await _image(w, haut, z, (c) {
    c.drawRect(Rect.fromLTWH(0, 0, w, haut), Paint()..shader = ui.Gradient.linear(Offset.zero, Offset(0, haut * .86), [for (final v in pal.ciel) _c(v)], [0, .5, 1]));
  });

  void arbre(Canvas c, double x, double y, double s, {bool pale = false}) {
    final l = neige ? [_b, _c(0xDCE6EF), _c(0x93A7B7)] : [for (final v in _arbres[saison == 1 && g.nextBool() ? 2 : saison]) _c(v)];
    c.drawOval(Rect.fromCenter(center: Offset(x + 5, y), width: s * 1.4, height: 8), Paint()..color = const Color(0x2E000000));
    c.drawRect(Rect.fromLTWH(x - 2, y - s * .7, 4, s * .7), Paint()..color = _mix(sol, _c(0x2A1608), .6));
    final ombre = !jour ? .62 : temps == Temps.brouillard ? .6 : temps == Temps.orage ? .35 : temps == Temps.pluie ? .22 : 0.0;
    final f = [for (final v in l) _mix(_mix(v, k1, ombre), _c(pal.ciel[2]), pale ? .28 : 0)];
    for (final (i, j, q) in [(-.35, -.85, .5), (.35, -.9, .5), (0.0, -1.3, .56)]) {
      _boule(c, x + i * s, y + j * s, q * s, f);
    }
  }

  void colline(Canvas c, double y, double amp, Color col, double ph) {
    final p = Path()..moveTo(0, haut);
    for (double x = 0; x <= w + 60; x += 5) {
      p.lineTo(x, y + math.sin(x * .013 + ph) * amp + math.sin(x * .031 + ph) * amp * .3);
    }
    c.drawPath(p..lineTo(w + 60, haut)..close(), Paint()..shader = ui.Gradient.linear(Offset(0, y - 50), Offset(0, y + 110), [_mix(col, _b, .14), _mix(col, _n, .12)]));
  }

  void poly(Canvas c, Paint p, List<Offset> l) => c.drawPath(Path()..addPolygon(l, true), p);
  void fenetre(Canvas c, Rect f) {
    if (lampes) c.drawRect(f.inflate(3), Paint()..color = const Color(0x88FFB84D)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
    c.drawRect(f, Paint()..color = lampes ? const Color(0xFFFFDD8C) : const Color(0xFF4E6E88));
    c.drawRect(f, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.3..color = _mix(a, _b, .45));
  }

  void maison(Canvas c, double x, double y, double l, double h, double p) {
    final e = h * .5;
    c.drawOval(Rect.fromCenter(center: Offset(x + (l + p) / 2 + 6, y + 1), width: (l + p) * 1.24, height: 14), Paint()..color = const Color(0x33000000));
    poly(c, Paint()..shader = ui.Gradient.linear(Offset(x, 0), Offset(x + l, 0), [_mix(a, _b, .12), a]), [Offset(x, y), Offset(x, y - h), Offset(x + l / 2, y - h - e), Offset(x + l, y - h), Offset(x + l, y)]);
    poly(c, Paint()..color = o, [Offset(x + l, y), Offset(x + l, y - h), Offset(x + l + p, y - h - 5), Offset(x + l + p, y - 5)]);
    poly(c, Paint()..shader = ui.Gradient.linear(Offset(0, y - h - e - 5), Offset(0, y - h), [_mix(t, _b, .16), _mix(t, _n, neige ? .07 : .14)]),
        [Offset(x + l / 2, y - h - e - 2), Offset(x + l / 2 + p, y - h - e - 7), Offset(x + l + p + 4, y - h - 3), Offset(x + l + 4, y - h + 3)]);
    c.drawPath(Path()..moveTo(x - 4, y - h + 4)..lineTo(x + l / 2, y - h - e - 2)..lineTo(x + l + 4, y - h + 4), Paint()..style = PaintingStyle.stroke..strokeWidth = 4..strokeJoin = StrokeJoin.round..color = _mix(t, _n, neige ? 0 : .1));
    fenetre(c, Rect.fromLTWH(x + l * .18, y - h * .8, l * .2, h * .3));
    fenetre(c, Rect.fromLTWH(x + l * .62, y - h * .8, l * .2, h * .3));
    if (p > 24) fenetre(c, Rect.fromLTWH(x + l + p * .35, y - h * .78, p * .24, h * .28));
    c.drawRect(Rect.fromLTWH(x + l * .4, y - h * .36, l * .22, h * .36), Paint()..color = _mix(neige ? _c(0x6B4A3A) : t, _n, .3));
  }

  d.loin = await _image(w + 60, haut, z, (c) {
    colline(c, 548 + dy, 28, _mix(k0, _c(pal.ciel[2]), .45), 1);
    colline(c, 585 + dy, 20, k0, 3.4);
    for (var i = 0; i < 17; i++) {
      arbre(c, i * 27 + r(0, 14), 596 + dy + math.sin(i * 27 * .013 + 3.4) * 20, r(9, 15), pale: true);
    }
  });
  d.pres = await _image(w + 60, haut, z, (c) {
    colline(c, 632 + dy, 10, k1, .4);
    c.save();
    c.translate(0, dy);
    maison(c, 20, 650, 44, 36, 30);
    maison(c, 98, 646, 38, 33, 24);
    maison(c, 318, 648, 40, 36, 34);
    maison(c, 396, 652, 38, 32, 26);
    maison(c, 196, 656, 42, 54, 58); // la nef de l'église
    const x = 168.0, y = 658.0;
    c.drawRect(const Rect.fromLTWH(x, y - 122, 24, 122), Paint()..color = a);
    poly(c, Paint()..color = o, const [Offset(x + 24, y), Offset(x + 24, y - 122), Offset(x + 37, y - 126), Offset(x + 37, y - 5)]);
    final te = neige ? _c(jour ? 0x8D99AD : 0x4A5674) : t;
    poly(c, Paint()..color = _mix(te, _b, .18), const [Offset(x - 3, y - 120), Offset(x + 19, y - 196), Offset(x + 25, y - 119)]);
    poly(c, Paint()..color = _mix(te, _n, .22), const [Offset(x + 25, y - 119), Offset(x + 19, y - 196), Offset(x + 40, y - 125)]);
    if (neige) c.drawPath(Path()..moveTo(x + 4, y - 145)..lineTo(x + 19, y - 196)..lineTo(x + 33, y - 148)..quadraticBezierTo(x + 19, y - 155, x + 4, y - 145), Paint()..color = t);
    final croix = Paint()..strokeWidth = 2..color = _mix(te, _n, .3);
    c.drawLine(const Offset(x + 19, y - 195), const Offset(x + 19, y - 211), croix);
    c.drawLine(const Offset(x + 14, y - 206), const Offset(x + 24, y - 206), croix);
    c.drawCircle(const Offset(x + 12, y - 100), 7, Paint()..color = const Color(0xFFF7EFD9));
    final aig = Paint()..strokeWidth = 1.3..color = const Color(0xFF333333);
    c.drawLine(const Offset(x + 12, y - 105), const Offset(x + 12, y - 100), aig);
    c.drawLine(const Offset(x + 12, y - 100), const Offset(x + 16, y - 98), aig);
    fenetre(c, const Rect.fromLTWH(x + 8, y - 80, 8, 20));
    for (final (i, j, s) in [(84.0, 660.0, 19.0), (296.0, 660.0, 22.0), (372.0, 664.0, 17.0), (8.0, 664.0, 20.0), (156.0, 666.0, 13.0), (440.0, 660.0, 20.0)]) {
      arbre(c, i, j, s);
    }
    c.drawPath(Path()..moveTo(0, 668)..cubicTo(120, 654, 260, 676, 450, 662)..lineTo(450, 790)..lineTo(0, 790)..close(),
        Paint()..shader = ui.Gradient.linear(const Offset(0, 655), const Offset(0, 780), [sol, _mix(sol, _n, neige ? .1 : .22)]));
    c.restore();
  });

  final n0 = _c(pal.nuage[0]), n1 = _c(pal.nuage[1]), n2 = _c(pal.nuage[2]);
  for (var i = 0; i < 4; i++) {
    d.nuages.add(await _image(300, 150, 2, (c) {
      for (var j = 0; j < 46; j++) {
        final u = g.nextDouble(), x = 45 + u * 210, ht = math.sin(u * math.pi), s = r(16, 26) + ht * 18, y = 112 - g.nextDouble() * ht * 58 - s * .2;
        final p = ((y - 40) / 75).clamp(0.0, 1.0);
        c.drawCircle(Offset(x, y), s, Paint()..shader = ui.Gradient.radial(Offset(x, y), s, [_mix(n0, n1, p * .8).withValues(alpha: .88), _mix(n0, n2, .25 + p * .6).withValues(alpha: .6), n2.withValues(alpha: 0)], [0, .55, 1], TileMode.clamp, null, Offset(x - s * .28, y - s * .45), 0));
      }
    }));
  }

  if (temps == Temps.pluie || temps == Temps.orage) {
    // une goutte est une petite lentille : le décor s'y voit à l'envers
    Color scene(double u, double v) {
      if (v < .7) return _mix(_c(pal.ciel[0]), _c(pal.ciel[2]), v / .7);
      return v < .86 ? _mix(k0, a, (math.sin(u * 19) * .5 + .5) * .7) : _mix(sol, _n, .15);
    }

    const nn = 72;
    for (var v = 0; v < 5; v++) {
      final px = Uint8List(nn * nn * 4), ph = r(0, 6.28), larme = v == 4;
      for (var j = 0; j < nn; j++) {
        for (var i = 0; i < nn; i++) {
          var x = (i / nn - .5) * 2.3, y = (j / nn - .5) * 2.3;
          if (larme) {
            x *= 1.22 * (1 + math.max(0, -y) * .5);
            y = y * .98 - .04;
          }
          final an = math.atan2(y, x), q = math.sqrt(x * x + y * y) / (1 + (larme ? 0 : .07 * math.sin(2 * an + ph) + .045 * math.sin(3 * an + ph * 2)));
          if (q >= 1) continue;
          final nz = math.sqrt(1 - q * q), col = scene((.5 - x * .42).clamp(0.0, 1.0), (.5 - y * .46).clamp(0.0, 1.0));
          final bord = .55 + .45 * math.min(1, (1 - q) * 3.6);
          final eclat = math.pow(math.max(0, x * -.45 + y * -.58 + nz * .68), 46) * 300 + math.pow(math.max(0, x * .4 + y * .7 + nz * .5), 7) * 72;
          final al = math.min(1.0, (1 - q) * 12) * (jour ? .8 : .94), m = (j * nn + i) * 4;
          // transparence déjà appliquée aux couleurs, comme l'attend le format
          px[m] = ((col.r * 255 * 1.1 * bord + eclat).clamp(0, 255) * al).round();
          px[m + 1] = ((col.g * 255 * 1.1 * bord + eclat).clamp(0, 255) * al).round();
          px[m + 2] = ((col.b * 255 * 1.1 * bord + eclat).clamp(0, 255) * al).round();
          px[m + 3] = (255 * al).round();
        }
      }
      final f = Completer<ui.Image>();
      ui.decodeImageFromPixels(px, nn, nn, ui.PixelFormat.rgba8888, f.complete);
      d.gouttes.add(await f.future);
    }
  }
  if (neige) {
    for (var v = 0; v < 3; v++) {
      d.flocons.add(await _image(64, 64, 1.5, (c) {
        c.translate(32, 32);
        final p = Path();
        for (final (q, b) in [(0.0, 0.0), (10.0, 6.0 + v), (17.0, 8.0 - v)]) {
          if (q == 0) {
            p..moveTo(0, 0)..lineTo(0, -26);
          } else {
            p..moveTo(-b, -q - b)..lineTo(0, -q)..lineTo(b, -q - b);
          }
        }
        for (final (col, la) in [(const Color(0x66486890), 4.6), (_b, 2.4)]) {
          for (var i = 0; i < 6; i++) {
            c.rotate(math.pi / 3);
            c.drawPath(p, Paint()..style = PaintingStyle.stroke..strokeCap = StrokeCap.round..strokeWidth = la..color = col);
          }
        }
      }));
    }
  }
  return d;
}

// ---------------------------------------------------------------- Ce qui bouge

class _P {
  _P(this.x, this.y, {this.z = 1, this.s = 1, this.a = 0, this.b = 0, this.v = 0, this.u = 0, this.i = 0});
  double x, y, z, s, a, b, v, u;
  int i;
  final trace = <(double, double)>[];
}

class _Monde {
  final g = math.Random();
  double r(double a, double b) => a + g.nextDouble() * (b - a);
  Temps temps = Temps.nuages;
  bool jour = true;
  int saison = 0;
  double haut = 844, t = 0, tas = 0, attente = 1, flash = 0;
  final pluie = <_P>[], perles = <_P>[], coulees = <_P>[], eclats = <_P>[], flocons = <_P>[], feuilles = <_P>[], nuages = <_P>[], etoiles = <_P>[];
  List<Offset> eclair = const [];
  double eclairA = 0;
  _P? filante;
  List<Rect> cartes = const [];

  bool get eau => temps == Temps.pluie || temps == Temps.orage;
  bool get orage => temps == Temps.orage;
  List<_P> _l(int n, _P Function(int) f) => List.generate(n, f);
  _P perle() => _P(r(4, 386), r(4, haut - 70), s: math.pow(g.nextDouble(), 2.4).toDouble() * 6 + 2, i: g.nextInt(4));
  _P coulee(bool d) => _P(r(14, 376), d ? r(0, haut - 140) : -14, s: r(7, 11), a: r(0, 2));

  void init(Temps te, bool j, int sa, double h) {
    temps = te;
    jour = j;
    saison = sa;
    haut = h;
    for (final l in [pluie, perles, coulees, eclats, flocons, feuilles, nuages, etoiles]) {
      l.clear();
    }
    if (eau) {
      pluie.addAll(_l(orage ? 150 : 90, (_) => _P(r(-40, 470), r(-h, h), z: r(.35, 1))));
      perles.addAll(_l(orage ? 34 : 26, (_) => perle()));
      coulees.addAll(_l(orage ? 6 : 4, (_) => coulee(true)));
    }
    if (te == Temps.neige) flocons.addAll(_l(120, (_) => _P(r(0, 390), r(-20, h), z: math.pow(g.nextDouble(), 1.8).toDouble(), a: r(0, 6.3), b: r(0, 6.3), i: g.nextInt(3))));
    if (te == Temps.vent) feuilles.addAll(_l(saison == 0 ? 16 : 26, (_) => _P(r(-390, 390), r(0, h), z: r(.4, 1), a: r(0, 6.3), b: r(0, 6.3), u: r(0, 6.3), i: g.nextInt(4))));
    final nb = const {Temps.nuages: 7, Temps.soleil: 1, Temps.eclaircies: 4, Temps.vent: 4, Temps.pluie: 6, Temps.orage: 7, Temps.neige: 4}[te] ?? 0;
    final basN = te == Temps.nuages || te == Temps.eclaircies ? h * .4 : te == Temps.soleil ? h * .34 : h * .09;
    nuages.addAll(_l(nb, (i) => _P(-200 + 560 * (i + r(0, 1)) / nb, r(te == Temps.soleil ? 170 : -60, basN), z: r(.75, 1.5), v: r(4, 11), i: i % 4)));
    if (!j && (te == Temps.soleil || te == Temps.eclaircies)) etoiles.addAll(_l(te == Temps.soleil ? 120 : 60, (_) => _P(r(0, 390), math.pow(g.nextDouble(), 1.3).toDouble() * h * .66, s: math.pow(g.nextDouble(), 3).toDouble() * 1.9 + .5, a: r(0, 6.3))));
    tas = 0;
    attente = 1.5;
    eclairA = flash = 0;
    filante = null;
  }

  void avance(double dt) {
    t += dt;
    final vent = temps == Temps.vent;
    for (final n in nuages) {
      n.x += n.v * n.z * dt * (vent ? 8 : 1);
      if (n.x > 430) n.x = -310 * n.z;
    }
    if (eau) _pluie(dt);
    if (temps == Temps.neige) {
      tas = math.min(1, tas + dt / 40);
      for (final n in flocons) {
        n.y += (16 + n.z * 80) * dt;
        n.x += math.sin(t * .8 + n.b) * (6 + n.z * 22) * dt;
        n.a += dt * (.4 + n.z);
        if (n.y > haut) {
          n.y = -20;
          n.x = r(0, 390);
        }
      }
    }
    for (final e in feuilles) {
      final leger = saison == 1 ? .55 : saison == 2 && e.i.isEven ? .42 : 1.0; // pétales et graines flottent
      e.x += (110 + e.z * 200) * leger * dt;
      e.y += (math.sin(t * 2 + e.u) * 60 * leger + 14) * dt;
      e.a += dt * 2.4 * leger;
      e.b += dt * 4 * leger;
      if (e.x > 420) {
        e.x = -30;
        e.y = r(0, haut - 90);
      }
    }
    if (orage) {
      attente -= dt;
      if (attente < 0) {
        attente = r(4, 9);
        var x = r(70, 320), y = 40.0;
        final l = [Offset(x, y)];
        while (y < haut - 210) {
          y += r(14, 38);
          x += r(-27, 27);
          l.add(Offset(x, y));
        }
        eclair = l;
        eclairA = 1;
      }
      eclairA = math.max(0, eclairA - dt * 1.7);
      // un seul éclat doux par éclair : pas de clignotement
      flash = eclairA * .22;
    }
    if (etoiles.isNotEmpty) {
      if (filante == null && g.nextDouble() < dt * .12) filante = _P(r(140, 360), r(20, 160));
      final f = filante;
      if (f != null && (f.a += dt * 1.2) > 1) filante = null;
    }
  }

  void _pluie(double dt) {
    final v = orage ? 1250.0 : 900.0, inc = orage ? .24 : .08;
    for (final p in pluie) {
      p.y += v * p.z * dt;
      p.x -= v * p.z * inc * dt;
      if (p.y > haut) {
        p.y = r(-180, -10);
        p.x = r(0, 560);
      }
    }
    // la pluie rebondit sur le bord des cartes
    for (var i = 0; i < (orage ? 4 : 2) && cartes.isNotEmpty; i++) {
      if (g.nextDouble() > dt * 34) continue;
      final c = cartes[g.nextInt(cartes.length)], x = r(c.left + 14, math.max(c.left + 15, c.right - 14));
      for (var j = 0; j < 4; j++) {
        eclats.add(_P(x, c.top, a: 1, u: r(-42, 42), v: r(-120, -50), s: r(.8, 2)));
      }
    }
    eclats.removeWhere((e) {
      e.v += 390 * dt;
      e.x += e.u * dt;
      e.y += e.v * dt;
      return (e.a -= dt * 2.3) <= 0;
    });
    for (var i = 0; i < coulees.length; i++) {
      final c = coulees[i];
      c.a -= dt;
      if (c.a < 0) {
        c.v += (r(80, 340) - c.v) * math.min(1, dt * 3);
        if (g.nextDouble() < dt * .8) {
          c.a = r(.25, 1.2);
          c.v = 0;
        }
        c.y += c.v * dt;
        c.x += math.sin(c.y * .04 + i * 2) * c.v * dt * .08;
        perles.removeWhere((p) {
          if ((p.x - c.x).abs() > c.s + p.s || (p.y - c.y).abs() > c.s + p.s) return false;
          c.s = math.min(13, c.s + p.s * .13);
          return true;
        });
        if (c.trace.isEmpty || c.y - c.trace.last.$2 > 6) c.trace.add((c.x, c.y));
        if (c.trace.length > 26) c.trace.removeAt(0);
      } else if (c.trace.length > 2 && g.nextDouble() < dt * 9) {
        c.trace.removeAt(0);
      }
      if (c.y > haut + 20) coulees[i] = coulee(false);
    }
    if (perles.length < (orage ? 34 : 26) && g.nextDouble() < dt * 6) perles.add(perle());
  }

  void dessine(Canvas c, _Decor d, double alpha) {
    final plein = Rect.fromLTWH(0, 0, 390, haut);
    _pose(c, d.fond, plein, alpha);
    final soleil = jour && (temps == Temps.soleil || temps == Temps.eclaircies), sx = 262.0, sy = 92.0;
    for (final e in etoiles) {
      c.drawCircle(Offset(e.x, e.y), e.s, Paint()..color = _b.withValues(alpha: .3 + .7 * math.sin(t * .7 + e.a).abs()));
    }
    if (!jour && (temps == Temps.soleil || temps == Temps.eclaircies)) {
      c.drawCircle(Offset(sx, sy), 150, Paint()..shader = ui.Gradient.radial(Offset(sx, sy), 150, [const Color(0x80CDDAFF), const Color(0x00CDDAFF)]));
      _boule(c, sx, sy, 32, [_c(0xFFFDF0), _c(0xE9E5D2), _c(0x9FA3B4)]);
      for (final (x, y, s) in [(-8.0, -9.0, 6.0), (9.0, 10.0, 8.0), (6.0, -15.0, 3.5), (-11.0, 10.0, 3.5)]) {
        c.drawCircle(Offset(sx + x, sy + y), s, Paint()..color = const Color(0x4D84889A));
      }
      final f = filante;
      if (f != null) {
        final a = Offset(f.x - f.a * 200, f.y + f.a * 90), b = a + const Offset(90, -40);
        c.drawLine(a, b, Paint()..strokeWidth = 2.4..strokeCap = StrokeCap.round..shader = ui.Gradient.linear(a, b, [_b.withValues(alpha: (1 - f.a).clamp(0.0, 1.0)), _b.withValues(alpha: 0)]));
      }
    }
    if (soleil) {
      c.drawRect(plein, Paint()..shader = ui.Gradient.radial(Offset(sx, sy), 360, [const Color(0xE6FFF4C4), const Color(0x80FFDC78), const Color(0x24FFCD6E), const Color(0x00FFCD6E)], [0, .18, .5, 1]));
      c.save();
      c.translate(sx, sy);
      c.rotate(t * .035);
      for (var i = 0; i < 16; i++) {
        c.rotate(math.pi / 8);
        final l = 330 + 110 * math.sin(t * .6 + i * 2.1);
        c.drawPath(Path()..addPolygon([const Offset(-5, 0), const Offset(5, 0), Offset(27, l), Offset(-27, l)], true), Paint()..shader = ui.Gradient.linear(Offset.zero, Offset(0, l), [const Color(0x42FFF0B4), const Color(0x00FFF0B4)]));
      }
      c.restore();
      _boule(c, sx, sy, 38 + 1.4 * math.sin(t * 1.5), [_b, _c(0xFFF6C9), _c(0xFFD95A)]);
    }
    for (final n in nuages) {
      _pose(c, d.nuages[n.i], Rect.fromLTWH(n.x, n.y, 300 * n.z, 150 * n.z), .94);
    }
    if (orage && eclairA > 0) {
      final p = Path()..addPolygon(eclair, false);
      Paint tr(double l, Color col, [double flou = 0]) => Paint()..style = PaintingStyle.stroke..strokeJoin = StrokeJoin.round..strokeWidth = l..color = col..maskFilter = flou > 0 ? MaskFilter.blur(BlurStyle.normal, flou) : null;
      c.drawPath(p, tr(12, const Color(0xFF9DB6FF).withValues(alpha: eclairA * .7), 9));
      c.drawPath(p, tr(3.2, _b.withValues(alpha: eclairA)));
      if (eclair.length > 7) {
        final q = eclair[6];
        c.drawPath(Path()..addPolygon([q, q + const Offset(24, 34), q + const Offset(20, 66), q + const Offset(52, 112)], false), tr(1.8, _b.withValues(alpha: eclairA)));
      }
    }
    if (eau) _gouttesLoin(c, 0, .6);
    final sway = math.sin(t * .25) * 7, decal = Rect.fromLTWH(-30, 0, 450, haut);
    _pose(c, d.loin, decal.shift(Offset(sway * .5, 0)), alpha);
    if (temps == Temps.brouillard) _brume(c, 4, .5);
    _pose(c, d.pres, decal.shift(Offset(sway * 1.3, 0)), alpha);
    if (eau) _gouttesLoin(c, .6, 2);
    if (temps == Temps.brouillard) _brume(c, 7, .4);
    if (eau) _vitre(c, d);
    if (temps == Temps.neige) _neige(c, d);
    if (temps == Temps.vent) _vent(c);
    if (flash > 0) c.drawRect(plein, Paint()..color = const Color(0xFFDCE7FF).withValues(alpha: flash));
  }

  void _gouttesLoin(Canvas c, double a, double b) {
    final inc = orage ? .24 : .08, col = jour ? _c(0x4F6A7E) : _c(0xDEF0FA);
    for (final p in pluie) {
      if (p.z < a || p.z >= b) continue;
      final l = 46 * p.z * p.z + 8, q = Offset(p.x + l * inc, p.y - l);
      c.drawLine(Offset(p.x, p.y), q, Paint()..strokeCap = StrokeCap.round..strokeWidth = 2 * p.z * p.z + .4..shader = ui.Gradient.linear(Offset(p.x, p.y), q, [col.withValues(alpha: .12 + .46 * p.z * p.z), col.withValues(alpha: 0)]));
    }
  }

  void _vitre(Canvas c, _Decor d) {
    void goutte(_P p, int i) {
      c.drawOval(Rect.fromCenter(center: Offset(p.x + p.s * .14, p.y + p.s * .3), width: p.s * 1.84, height: p.s * 1.96), Paint()..color = Color.fromRGBO(0, 0, 0, jour ? .15 : .26));
      _pose(c, d.gouttes[i], Rect.fromCenter(center: Offset(p.x, p.y), width: p.s * 2.3, height: p.s * 2.3));
    }

    for (final k in coulees) {
      final n = k.trace.length;
      if (n > 2) {
        final p = Path()..moveTo(k.trace.first.$1, k.trace.first.$2);
        for (var j = 1; j < n; j++) {
          p.lineTo(k.trace[j].$1 - k.s * .5 * j / n, k.trace[j].$2);
        }
        for (var j = n - 1; j > 0; j--) {
          p.lineTo(k.trace[j].$1 + k.s * .5 * j / n, k.trace[j].$2);
        }
        final col = jour ? _b : _c(0xE2F4FE);
        c.drawPath(p..close(), Paint()..shader = ui.Gradient.linear(Offset(0, k.trace.first.$2), Offset(0, k.y + 1), [col.withValues(alpha: 0), col.withValues(alpha: jour ? .5 : .28)]));
      }
      goutte(k, 4);
    }
    for (final p in perles) {
      goutte(p, p.i);
    }
    final col = jour ? _c(0x5C7A92) : _c(0xE8F6FF);
    for (final e in eclats) {
      c.drawCircle(Offset(e.x, e.y), e.s, Paint()..color = col.withValues(alpha: e.a));
    }
  }

  void _neige(Canvas c, _Decor d) {
    for (final n in flocons) {
      final s = 1.2 + n.z * n.z * 13;
      if (s < 4) {
        if (jour) c.drawCircle(Offset(n.x, n.y + .6), s * .85, Paint()..color = const Color(0x40486890));
        c.drawCircle(Offset(n.x, n.y), s * .75, Paint()..color = _b.withValues(alpha: .6 + n.z * .4));
      } else if (n.z > .94) {
        c.drawCircle(Offset(n.x, n.y), s, Paint()..shader = ui.Gradient.radial(Offset(n.x, n.y), s, [_b.withValues(alpha: .8), _b.withValues(alpha: 0)]));
      } else {
        c.save();
        c.translate(n.x, n.y);
        c.rotate(n.a * .6);
        c.scale(1, .3 + .7 * math.cos(n.a).abs());
        _pose(c, d.flocons[n.i], Rect.fromCircle(center: Offset.zero, radius: s), .6 + n.z * .4);
        c.restore();
      }
    }
    // la neige se pose sur les cartes ; le bas du manteau passe derrière la carte
    final e = 2 + 9 * tas;
    for (final k in cartes) {
      final a = k.left + 12, b = k.right - 12;
      final p = Path()..moveTo(a - 5, k.top + 4);
      for (double x = a; x <= b; x += 5) {
        final u = (x - a) / (b - a), q = math.sqrt(math.min(1, math.min(u, 1 - u) * 6));
        p.lineTo(x, k.top + 1 - e * q * (.76 + .24 * math.sin(x * .06 + k.width)));
      }
      p..lineTo(b + 5, k.top + 4)..close();
      c.drawPath(p.shift(const Offset(0, -1)), Paint()..color = Color.fromRGBO(40, 60, 95, jour ? .28 : .4)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5));
      c.drawPath(p, Paint()..shader = ui.Gradient.linear(Offset(0, k.top - e), Offset(0, k.top + 4), [_b, _c(0xDDE7F1)]));
    }
  }

  void _brume(Canvas c, int n, double o) {
    final col = jour ? _c(0xF0F4F5) : _c(0x9AA8AF);
    for (var i = 0; i < n; i++) {
      c.save();
      c.translate(195 + math.sin(t * .16 * (1 + i * .13) + i * 2) * 240, haut - 450 + i * 58);
      c.scale(1.35, .36);
      c.drawCircle(Offset.zero, 240, Paint()..shader = ui.Gradient.radial(Offset.zero, 240, [col.withValues(alpha: o * (jour ? 1 : .6)), col.withValues(alpha: 0)]));
      c.restore();
    }
  }

  void _vent(Canvas c) {
    for (var i = 0; i < 6; i++) {
      final x = (t * (220 + i * 36) + i * 170) % 750 - 180, y = 80 + i * (haut - 250) / 6 + math.sin(t + i) * 12;
      c.drawPath(Path()..moveTo(x - 120, y)..cubicTo(x - 40, y - 20, x + 10, y + 18, x + 80, y - 5), Paint()..style = PaintingStyle.stroke..strokeWidth = 2..strokeCap = StrokeCap.round..color = _b.withValues(alpha: jour ? .55 : .16));
    }
    for (final e in feuilles) {
      final s = (4 + e.z * 11) * (saison == 1 ? .7 : 1), w = math.cos(e.b);
      c.save();
      c.translate(e.x, e.y);
      if (saison == 2 && e.i.isEven) {
        // été : graine de pissenlit
        final p = Paint()..strokeWidth = 1..strokeCap = StrokeCap.round..color = jour ? const Color(0xFFFFFFFF) : const Color(0xCCDDE4F0);
        c.rotate(.5 + math.sin(t + e.u) * .3);
        c.drawLine(Offset.zero, Offset(0, s * 1.5), p);
        for (var i = -4; i <= 4; i++) {
          final a = i * .33;
          c.drawLine(Offset.zero, Offset(math.sin(a) * s, -math.cos(a) * s), p);
          c.drawCircle(Offset(math.sin(a) * s, -math.cos(a) * s), 1.1, p);
        }
        c.drawOval(Rect.fromCenter(center: Offset(0, s * 1.6), width: 2.6, height: 5), Paint()..color = const Color(0xFF7B5B36));
      } else {
        final base = _mix(_c(_feuilles[saison][e.i]), _n, jour ? 0 : .35);
        c.rotate(e.a);
        c.scale(1, .2 + .8 * w.abs());
        final f = Paint()..shader = ui.Gradient.linear(Offset(0, -s), Offset(0, s), [_mix(base, _b, w > 0 ? .35 : .05), _mix(base, _n, w > 0 ? .1 : .3)]);
        if (saison == 1) {
          c.drawPath(Path()..moveTo(-s, 0)..cubicTo(-s * .6, -s, s * .8, -s * .9, s * .8, -s * .15)..lineTo(s * .55, 0)..lineTo(s * .8, s * .15)..cubicTo(s * .8, s * .9, -s * .6, s, -s, 0), f);
        } else {
          c.drawPath(Path()..moveTo(-s, 0)..cubicTo(-s * .4, -s * .95, s * .5, -s * .7, s, 0)..cubicTo(s * .5, s * .7, -s * .4, s * .95, -s, 0), f);
          c.drawLine(Offset(-s * 1.35, 0), Offset(s * .8, 0), Paint()..strokeWidth = 1..color = const Color(0x80461908));
        }
      }
      c.restore();
    }
  }
}

// ---------------------------------------------------------------- Le fond de l'appli

class CielFond extends StatefulWidget {
  const CielFond({super.key});
  @override
  State<CielFond> createState() => _CielFondState();
}

class _CielFondState extends State<CielFond> with WidgetsBindingObserver {
  final monde = _Monde(), image = ValueNotifier<int>(0), horloge = Stopwatch()..start();
  _Decor? decor;
  String voulu = '';
  bool fige = false;
  Timer? bat, minute;
  static DateTime? releve;
  Size taille = Size.zero;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // ~30 images par seconde suffisent ; rien pendant une course ni appli fermée
    bat = Timer.periodic(const Duration(milliseconds: 33), (_) => tic());
    minute = Timer.periodic(const Duration(minutes: 1), (_) {
      majCiel();
      meteo();
    });
    meteo();
  }

  @override
  void dispose() {
    bat?.cancel();
    minute?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    decor?.dispose();
    image.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s != AppLifecycleState.resumed) return;
    majCiel();
    meteo();
  }

  void meteo() {
    if (cielPause > 0 || (releve != null && DateTime.now().difference(releve!).inMinutes < 15)) return;
    final e = WidgetsBinding.instance.lifecycleState;
    if (e != null && e != AppLifecycleState.resumed) return;
    releve = DateTime.now();
    fetchWeather().then((w) {
      if (w == null) releve = DateTime.now().subtract(const Duration(minutes: 13)); // pas de réseau : nouvel essai dans 2 minutes
    }).catchError((_) {});
  }

  void tic() {
    final dt = horloge.elapsedMicroseconds / 1e6;
    horloge.reset();
    if (decor == null || fige || cielPause > 0) return;
    final e = WidgetsBinding.instance.lifecycleState;
    if (e != null && e != AppLifecycleState.resumed) return;
    final k = taille.width / 390;
    if (monde.eau || monde.temps == Temps.neige) {
      monde.cartes = [
        for (final b in _bords)
          if (b.bord(taille.height) case final r?) Rect.fromLTRB(r.left / k, r.top / k, r.right / k, r.bottom / k)
      ];
    }
    monde.avance(math.min(dt, .06));
    image.value++;
  }

  Future<void> prepare(Size s, double z) async {
    final (te, j) = ciel.value;
    final sa = saisonDe(DateTime.now()), haut = s.height / s.width * 390;
    final cle = '$te $j $sa ${s.width} ${s.height}';
    if (cle == voulu || s.isEmpty) return;
    voulu = cle;
    _Decor d;
    try {
      d = await _fabrique(cle, te, j, sa, haut, z);
    } catch (_) {
      return;
    }
    if (!mounted || voulu != cle) return d.dispose();
    final vieux = decor;
    monde.init(te, j, sa, haut);
    if (fige) {
      monde.tas = .7;
      monde.avance(.03);
    }
    setState(() => decor = d);
    image.value++;
    WidgetsBinding.instance.addPostFrameCallback((_) => vieux?.dispose());
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
        valueListenable: Prefs.batterySaver,
        builder: (context, eco, _) => ValueListenableBuilder<(Temps, bool)>(
          valueListenable: ciel,
          builder: (context, etat, _) => LayoutBuilder(builder: (context, b) {
            fige = eco || MediaQuery.disableAnimationsOf(context);
            taille = b.biggest;
            final z = taille.width / 390 * MediaQuery.devicePixelRatioOf(context).clamp(1.0, 2.5);
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) prepare(taille, z);
            });
            final d = decor;
            final pal = (etat.$2 ? _jour : _nuit)[etat.$1]!;
            return ColoredBox(
              color: _c(pal.ciel[1]),
              child: Stack(fit: StackFit.expand, children: [
                if (d != null) RepaintBoundary(child: CustomPaint(size: Size.infinite, painter: _CielPeintre(monde, d, image))),
                ValueListenableBuilder<bool>(
                  valueListenable: cielVoile,
                  builder: (_, v, __) => AnimatedOpacity(
                    opacity: v ? 1 : 0,
                    duration: const Duration(milliseconds: 250),
                    child: ColoredBox(color: etat.$2 ? const Color(0x80F4F7F9) : const Color(0x6B0C131D)),
                  ),
                ),
              ]),
            );
          }),
        ),
      );
}

class _CielPeintre extends CustomPainter {
  _CielPeintre(this.monde, this.decor, Listenable image) : super(repaint: image);
  final _Monde monde;
  final _Decor decor;
  @override
  void paint(Canvas canvas, Size s) {
    canvas.clipRect(Offset.zero & s);
    canvas.scale(s.width / 390);
    monde.dessine(canvas, decor, 1);
  }

  @override
  bool shouldRepaint(_CielPeintre o) => o.decor != decor;
}

// ---------------------------------------------------------------- « Que préfères-tu ? »

/// Une fois après la mise à jour : chacun essaie et choisit
Future<void> choixThemeOnce(BuildContext context) async {
  if (kBuild == 0) return;
  try {
    final p = await SharedPreferences.getInstance();
    if (p.getBool('choixTheme1') == true || !context.mounted) return;
    await p.setBool('choixTheme1', true);
    if (context.mounted) await ouvreChoixTheme(context, propose: true);
  } catch (_) {}
}

Future<void> ouvreChoixTheme(BuildContext context, {bool propose = false}) async {
  final avant = themeIdx.value;
  if (propose) await setTheme(1);
  if (!context.mounted) return;
  final garde = await Navigator.of(context, rootNavigator: true).push<bool>(MaterialPageRoute(settings: const RouteSettings(name: 'essaiMeteo'), builder: (_) => const ChoixThemePage()));
  cielEssai = null;
  majCiel();
  if (garde != true && themeIdx.value != avant) await setTheme(avant); // fermé sans choisir : rien ne change
}

class ChoixThemePage extends StatefulWidget {
  const ChoixThemePage({super.key});
  @override
  State<ChoixThemePage> createState() => _ChoixThemePageState();
}

class _ChoixThemePageState extends State<ChoixThemePage> {
  static const noms = [(Temps.pluie, 'Pluie'), (Temps.orage, 'Orage'), (Temps.neige, 'Neige'), (Temps.soleil, 'Soleil'), (Temps.nuages, 'Nuages'), (Temps.vent, 'Vent'), (Temps.brouillard, 'Brouillard')];

  void essaie(Temps t, bool j) {
    cielEssai = (t, j);
    majCiel();
    setState(() {});
  }

  Widget option(int i, IconData ic, String nom, String detail) {
    final on = themeIdx.value == i;
    return Expanded(
      child: Semantics(
        button: true,
        selected: on,
        child: Bounce(
          onTap: () async {
            await setTheme(i);
            if (mounted) setState(() {});
          },
          child: Container(
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), border: Border.all(color: on ? kYellow : Colors.transparent, width: 2.5)),
            child: Glass(
              padding: const EdgeInsets.fromLTRB(10, 14, 10, 12),
              child: Column(children: [
                Icon(on ? Icons.check_circle : ic, color: kYellow, size: 32),
                const SizedBox(height: 8),
                Text(nom, textAlign: TextAlign.center, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                const SizedBox(height: 2),
                Text(detail, textAlign: TextAlign.center, style: const TextStyle(fontSize: 14, height: 1.25)),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final live = themeIdx.value == 1;
    final (te, j) = ciel.value;
    return Scaffold(
      appBar: AppBar(title: const Text('Que préfères-tu ?', style: TextStyle(fontWeight: FontWeight.w800))),
      body: SafeArea(
        child: Column(children: [
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 16), children: [
              IntrinsicHeight(
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  option(1, Icons.water_drop, 'Météo en live', 'Le fond suit le temps qu\u2019il fait'),
                  const SizedBox(width: 12),
                  option(0, Icons.landscape, 'Standard', 'Le fond d\u2019aujourd\u2019hui'),
                ]),
              ),
              const SizedBox(height: 14),
              if (live)
                Glass(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('Fais le test', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 2),
                    const Text('Touche une météo pour voir le fond changer.', style: TextStyle(fontSize: 15)),
                    const SizedBox(height: 10),
                    Wrap(spacing: 8, runSpacing: 4, children: [
                      for (final (t, n) in noms) ChoiceChip(label: Text(n), selected: te == t, onSelected: (_) => essaie(t, j)),
                    ]),
                    const Divider(height: 22),
                    Wrap(spacing: 8, children: [
                      ChoiceChip(label: const Text('Jour'), selected: j, onSelected: (_) => essaie(te, true)),
                      ChoiceChip(label: const Text('Nuit'), selected: !j, onSelected: (_) => essaie(te, false)),
                    ]),
                  ]),
                ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Glass(
              padding: const EdgeInsets.all(12),
              child: Column(children: [
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: kYellow, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 15)),
                    onPressed: () => Navigator.pop(context, true),
                    child: Text(live ? 'Garder Météo en live' : 'Garder le standard', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                  ),
                ),
                const SizedBox(height: 6),
                const Text('Tu peux changer quand tu veux dans Préférences.', textAlign: TextAlign.center, style: TextStyle(fontSize: 14)),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}
