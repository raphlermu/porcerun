import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'cockpit.dart';
import 'data.dart';
import 'gpx.dart';
import 'look.dart';
import 'main.dart';
import 'privacy.dart';
import 'social.dart';

/// Mes courses d'un mois
class Bilan {
  const Bilan(this.sorties, this.km, this.secondes, this.deniv, this.longue, this.trace);
  final int sorties, secondes, deniv;
  final double km, longue;

  /// Tracé de la plus longue sortie, sans le départ ni l'arrivée
  final List<Pt> trace;

  /// [rows] : lignes de la table activities, doublons compris
  static Bilan de(List rows) {
    final l = [for (final r in dedupeActs(rows)) if (r['sport'] != 'marche') r];
    double d(Object? v) => (v as num?)?.toDouble() ?? 0;
    l.sort((a, b) => d(b['km']).compareTo(d(a['km'])));
    var t = <Pt>[];
    for (final r in l) {
      final b = r['trace'];
      if (b is! List || b.length < 10) continue;
      t = hideEnds([for (final q in b) Pt(d((q as List)[0]), d(q[1]))]);
      break;
    }
    return Bilan(l.length, l.fold(0.0, (s, r) => s + d(r['km'])), l.fold(0, (s, r) => s + d(r['seconds']).round()), l.fold(0, (s, r) => s + d(r['elev']).round()), l.isEmpty ? 0 : d(l.first['km']), t);
  }
}

Future<Bilan> chargeBilan(DateTime mois) async {
  final a = DateTime(mois.year, mois.month), z = DateTime(mois.year, mois.month + 1);
  final rows = await sb.from('activities').select().eq('user_id', sb.auth.currentUser!.id).gte('created_at', a.toUtc().toIso8601String()).lt('created_at', z.toUtc().toIso8601String());
  return Bilan.de(rows);
}

String nomMois(DateTime m) => '${kMonthsLong[m.month - 1][0].toUpperCase()}${kMonthsLong[m.month - 1].substring(1)} ${m.year}';

class BilanPage extends StatefulWidget {
  const BilanPage({super.key, this.mois, this.charge});
  final DateTime? mois;
  final Future<Bilan> Function(DateTime)? charge;
  @override
  State<BilanPage> createState() => _BilanPageState();
}

class _BilanPageState extends State<BilanPage> {
  late DateTime mois = widget.mois ?? DateTime(DateTime.now().year, DateTime.now().month);
  final cle = GlobalKey(), bouton = GlobalKey();
  Bilan? b;
  bool erreur = false, avecTrace = true, envoi = false;
  int demande = 0;

  @override
  void initState() {
    super.initState();
    charge();
  }

  Future<void> charge() async {
    final n = ++demande;
    setState(() {
      b = null;
      erreur = false;
    });
    try {
      final v = await (widget.charge ?? chargeBilan)(mois);
      if (mounted && n == demande) setState(() => b = v);
    } catch (_) {
      if (mounted && n == demande) setState(() => erreur = true);
    }
  }

  void bouge(int k) {
    mois = DateTime(mois.year, mois.month + k);
    charge();
  }

  Future<void> partage() async {
    setState(() => envoi = true);
    try {
      final r = cle.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final i = await r.toImage(pixelRatio: 3); // 1080 x 1350, le format des publications
      final o = await i.toByteData(format: ui.ImageByteFormat.png);
      i.dispose();
      final f = File('${Directory.systemTemp.path}/porcerun-${mois.year}-${mois.month.toString().padLeft(2, '0')}.png');
      await f.writeAsBytes(o!.buffer.asUint8List());
      final x = bouton.currentContext?.findRenderObject() as RenderBox?;
      await Share.shareXFiles([XFile(f.path, mimeType: 'image/png')], sharePositionOrigin: x == null ? null : x.localToGlobal(Offset.zero) & x.size);
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('L\u2019image n\u2019a pas pu être créée, réessaie.')));
    }
    if (mounted) setState(() => envoi = false);
  }

  @override
  Widget build(BuildContext context) {
    final v = b, n = DateTime.now(), dernier = mois.year == n.year && mois.month == n.month, trace = (v?.trace.length ?? 0) > 1;
    return Scaffold(
      appBar: AppBar(title: const Text('Mon bilan du mois', style: TextStyle(fontWeight: FontWeight.w800))),
      body: ListView(padding: EdgeInsets.fromLTRB(16, 8, 16, 24 + MediaQuery.paddingOf(context).bottom), children: [
        Glass(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: Row(children: [
            IconButton(tooltip: 'Mois précédent', onPressed: () => bouge(-1), icon: Icon(Icons.chevron_left, size: 32, color: kYellow)),
            Expanded(child: Text(nomMois(mois), textAlign: TextAlign.center, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800))),
            IconButton(tooltip: 'Mois suivant', onPressed: dernier ? null : () => bouge(1), icon: Icon(Icons.chevron_right, size: 32, color: dernier ? kMuted : kYellow)),
          ]),
        ),
        const SizedBox(height: 12),
        if (erreur)
          Glass(child: Column(children: [const Text('Impossible de charger tes courses.', style: TextStyle(fontSize: 16)), TextButton(onPressed: charge, child: const Text('Réessayer'))]))
        else if (v == null)
          const Padding(padding: EdgeInsets.all(60), child: Center(child: CircularProgressIndicator()))
        else if (v.sorties == 0)
          const Glass(child: Text('Pas de course enregistrée ce mois-là.', textAlign: TextAlign.center, style: TextStyle(fontSize: 17)))
        else ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: FittedBox(child: RepaintBoundary(key: cle, child: BilanImage(v, mois, prenom: me?.prenom ?? '', trace: avecTrace))),
          ),
          const SizedBox(height: 12),
          if (trace)
            Glass(
              padding: EdgeInsets.zero,
              child: SwitchListTile(
                tileColor: Colors.transparent,
                activeTrackColor: kYellow,
                value: avecTrace,
                onChanged: (x) => setState(() => avecTrace = x),
                title: const Text('Montrer mon tracé', style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: const Text('Ta plus longue course, sans le départ, l\u2019arrivée ni la carte'),
              ),
            ),
          const SizedBox(height: 12),
          FilledButton.icon(
            key: bouton,
            style: FilledButton.styleFrom(backgroundColor: kYellow, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 16)),
            onPressed: envoi ? null : partage,
            icon: const Icon(Icons.ios_share),
            label: Text(envoi ? 'Un instant…' : 'Partager l\u2019image', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          ),
        ],
      ]),
    );
  }
}

/// L'image à partager : toujours la même taille et les mêmes couleurs, quels que soient le téléphone et le thème
class BilanImage extends StatelessWidget {
  const BilanImage(this.b, this.mois, {super.key, required this.prenom, this.trace = true});
  final Bilan b;
  final DateTime mois;
  final String prenom;
  final bool trace;

  Widget chiffre(String v, String l) => Expanded(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          FittedBox(fit: BoxFit.scaleDown, child: Text(v, maxLines: 1, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: Colors.white))),
          Text(l, maxLines: 1, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Colors.white)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final dessin = trace && b.trace.length > 1, h = b.secondes ~/ 3600, m = b.secondes ~/ 60 % 60;
    return MediaQuery.withNoTextScaling(
      child: DefaultTextStyle.merge(
        style: const TextStyle(color: Colors.white, height: 1.1, letterSpacing: 0),
        child: SizedBox(
          width: 360,
          height: 450,
          child: CustomPaint(
            painter: const _FondBilan(),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 22, 24, 20),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  const Expanded(child: Text('Porce\u2019run', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900))),
                  Text(nomMois(mois), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                ]),
                Expanded(
                  child: dessin
                      ? Padding(padding: const EdgeInsets.fromLTRB(10, 16, 10, 8), child: CustomPaint(size: Size.infinite, painter: _TraceBilan(b.trace)))
                      : const Center(child: Icon(Icons.directions_run, size: 130, color: Color(0x59FFFFFF))),
                ),
                Text('${prenom.isEmpty ? 'J\u2019ai' : '$prenom a'} couru', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text('${km1(b.km)} km', maxLines: 1, style: const TextStyle(fontSize: 74, fontWeight: FontWeight.w900, height: 1.05, letterSpacing: -2))),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
                  decoration: BoxDecoration(color: const Color(0x52000000), borderRadius: BorderRadius.circular(16)),
                  child: Row(children: [
                    chiffre('${b.sorties}', b.sorties > 1 ? 'courses' : 'course'),
                    chiffre(h > 0 ? '$h h ${m.toString().padLeft(2, '0')}' : '$m min', 'de course'),
                    b.deniv > 0 ? chiffre('${b.deniv} m', 'de montée') : chiffre('${km1(b.longue)} km', 'la plus longue'),
                  ]),
                ),
                const SizedBox(height: 12),
                const Center(child: Text('Les coureurs de Porcelette et alentours', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700))),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _FondBilan extends CustomPainter {
  const _FondBilan();
  @override
  void paint(Canvas c, Size s) {
    final r = Offset.zero & s;
    c.save();
    c.clipRect(r);
    c.drawRect(r, Paint()..shader = ui.Gradient.linear(Offset.zero, Offset(s.width * .4, s.height), const [Color(0xFFE8480F), Color(0xFF8F2405)]));
    // lignes de niveau, comme dans l'appli
    final p = Paint()..style = PaintingStyle.stroke..strokeWidth = 1.2..color = const Color(0x24FFFFFF);
    for (final (x, y, n) in [(300.0, 120.0, 11), (30.0, 400.0, 7)]) {
      for (var i = 1; i <= n; i++) {
        final q = Path();
        for (var k = 0; k <= 80; k++) {
          final a = k / 80 * 2 * math.pi, w = i * 24 * (1 + .14 * math.sin(a * 3 + i * .6) + .07 * math.cos(a * 5 - i * .4));
          final o = Offset(x + math.cos(a) * w * 1.15, y + math.sin(a) * w * .9);
          k == 0 ? q.moveTo(o.dx, o.dy) : q.lineTo(o.dx, o.dy);
        }
        c.drawPath(q, p);
      }
    }
    c.restore();
  }

  @override
  bool shouldRepaint(_FondBilan o) => false;
}

class _TraceBilan extends CustomPainter {
  const _TraceBilan(this.pts);
  final List<Pt> pts;
  @override
  void paint(Canvas c, Size s) {
    final k = math.cos(pts.first.lat * math.pi / 180);
    final l = [for (final p in pts) Offset(p.lon * k, -p.lat)];
    var r = Rect.fromPoints(l.first, l.first);
    for (final o in l) {
      r = r.expandToInclude(Rect.fromPoints(o, o));
    }
    final z = math.min(s.width / math.max(r.width, 1e-9), s.height / math.max(r.height, 1e-9));
    final d = Offset((s.width - r.width * z) / 2, (s.height - r.height * z) / 2);
    final q = Path()..addPolygon([for (final o in l) (o - r.topLeft) * z + d], false);
    for (final (w, col) in [(10.0, const Color(0x40000000)), (5.5, Colors.white)]) {
      c.drawPath(q, Paint()..style = PaintingStyle.stroke..strokeWidth = w..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round..color = col);
    }
  }

  @override
  bool shouldRepaint(_TraceBilan o) => o.pts != pts;
}

/// Au début du mois, l'accueil propose le bilan du mois d'avant, jusqu'à ce qu'on l'ouvre
class BilanAccueil extends StatefulWidget {
  const BilanAccueil({super.key});
  @override
  State<BilanAccueil> createState() => _BilanAccueilState();
}

class _BilanAccueilState extends State<BilanAccueil> {
  static DateTime? pret;
  final avant = DateTime(DateTime.now().year, DateTime.now().month - 1);
  String get cle => 'bilan_${avant.year}_${avant.month}';

  @override
  void initState() {
    super.initState();
    if (DateTime.now().day <= 7 && pret == null) regarde().catchError((_) {});
  }

  Future<void> regarde() async {
    if ((await SharedPreferences.getInstance()).getBool(cle) == true) return;
    final s = await myStats(since: avant, until: DateTime(avant.year, avant.month + 1));
    if (mounted && (s?.count ?? 0) > 0) setState(() => pret = avant);
  }

  @override
  Widget build(BuildContext context) {
    final m = pret;
    if (m == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Bounce(
        onTap: () {
          SharedPreferences.getInstance().then((p) => p.setBool(cle, true)).ignore();
          Navigator.push(context, MaterialPageRoute(builder: (_) => BilanPage(mois: m))).then((_) {
            if (mounted) setState(() => pret = null);
          });
        },
        child: Glass(
          child: Row(children: [
            Icon(Icons.auto_awesome, color: kYellow, size: 30),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Ton bilan de ${kMonthsLong[m.month - 1]} est prêt', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                Text('Une belle image à partager', style: TextStyle(fontSize: 15, color: doux(context))),
              ]),
            ),
            Icon(Icons.chevron_right, color: doux(context)),
          ]),
        ),
      ),
    );
  }
}
