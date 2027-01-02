import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'cockpit.dart';
import 'data.dart';
import 'fete.dart';
import 'gpx.dart';
import 'look.dart';
import 'main.dart';
import 'map.dart';
import 'social.dart';

/// Une ville du voyage ; [km] : distance depuis Porcelette en suivant les étapes (environ)
typedef Etape = (String nom, double km, Pt lieu);

const _depart = Pt(49.157, 6.657);

/// Un voyage par mois : l'avant-dernière ville est l'objectif, la dernière le bonus si on y arrive avant la fin du mois
const _voyages = <List<Etape>>[
  [('Metz', 42, Pt(49.119, 6.176)), ('Verdun', 108, Pt(49.160, 5.384)), ('Reims', 225, Pt(49.258, 4.032)), ('Paris', 370, Pt(48.857, 2.352)), ('la mer à Deauville', 570, Pt(49.360, 0.075))],
  [('Sarreguemines', 35, Pt(49.110, 7.069)), ('Strasbourg', 130, Pt(48.573, 7.752)), ('Colmar', 205, Pt(48.079, 7.358)), ('Bâle', 270, Pt(47.559, 7.588)), ('Milan', 610, Pt(45.464, 9.190))],
  [('Luxembourg', 72, Pt(49.611, 6.130)), ('Bastogne', 142, Pt(50.000, 5.715)), ('Namur', 235, Pt(50.467, 4.867)), ('Bruxelles', 300, Pt(50.850, 4.352)), ('Amsterdam', 510, Pt(52.370, 4.900))],
  [('Sarrebruck', 32, Pt(49.240, 6.997)), ('Kaiserslautern', 100, Pt(49.444, 7.769)), ('Heidelberg', 185, Pt(49.399, 8.672)), ('Francfort', 275, Pt(50.110, 8.682)), ('Berlin', 820, Pt(52.520, 13.405))],
];

/// Où en est le village ce mois-ci
class Defi {
  Defi(this.total, [DateTime? quand]) : etapes = _voyages[((quand ?? DateTime.now()).month - 1) % _voyages.length];
  final double total;
  final List<Etape> etapes;

  Etape get objectif => etapes[etapes.length - 2];
  bool get atteint => total >= objectif.$2;
  Etape get but => atteint ? etapes.last : objectif;
  double get part => (total / but.$2).clamp(0.0, 1.0).toDouble();

  /// Villes déjà passées, et la prochaine (null : tout est fait)
  int get passees => etapes.where((e) => total >= e.$2).length;
  Etape? get prochaine => passees < etapes.length ? etapes[passees] : null;

  List<Pt> get route => [_depart, for (final e in etapes) if (e.$2 <= but.$2) e.$3];

  /// Avancée sur le dessin de la route (0 à 1) : les km d'une étape ne sont pas à l'échelle de la ligne droite
  double get avancee {
    final r = route;
    var fait = 0.0, tout = 0.0, avant = 0.0;
    for (var i = 1; i < r.length; i++) {
      final l = metersBetween(r[i - 1], r[i]), fin = etapes[i - 1].$2;
      fait += l * ((total - avant) / (fin - avant)).clamp(0.0, 1.0);
      tout += l;
      avant = fin;
    }
    return tout <= 0 ? 0 : fait / tout;
  }
}

String _km(double v) => v < 100 ? km1(v) : '${v.round()}';

/// Carte de l'accueil
class DefiCarte extends StatelessWidget {
  const DefiCarte(this.mois, {super.key});
  final List<(Profile, double)> mois;

  @override
  Widget build(BuildContext context) {
    final d = Defi(mois.fold(0.0, (t, x) => t + x.$2)), p = d.prochaine;
    return Bounce(
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => DefiPage(mois))),
      child: Glass(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.flag_circle, color: kYellow, size: 30),
            const SizedBox(width: 10),
            Expanded(child: Text('Ensemble jusqu\u2019à ${d.but.$1}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, height: 1.15))),
            Icon(Icons.chevron_right, color: doux(context)),
          ]),
          const SizedBox(height: 12),
          _Barre(d.part),
          const SizedBox(height: 10),
          Text('${_km(d.total)} km courus à plusieurs, sur ${d.but.$2.round()}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          if (p != null) Text('Encore ${_km(p.$2 - d.total)} km jusqu\u2019à ${p.$1}. Même 3 km comptent !', style: TextStyle(fontSize: 15, color: doux(context))),
        ]),
      ),
    );
  }
}

class _Barre extends StatelessWidget {
  const _Barre(this.part);
  final double part;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: part),
        duration: const Duration(milliseconds: 1100),
        curve: Curves.easeOutCubic,
        builder: (_, v, __) => ClipRRect(
          borderRadius: BorderRadius.circular(7),
          child: LinearProgressIndicator(value: v, minHeight: 14, color: kYellow, backgroundColor: isDark(context) ? const Color(0xFF2A3140) : const Color(0x1F000000)),
        ),
      );
}

class DefiPage extends StatefulWidget {
  const DefiPage(this.mois, {super.key});
  final List<(Profile, double)> mois;
  @override
  State<DefiPage> createState() => _DefiPageState();
}

class _DefiPageState extends State<DefiPage> {
  late final Defi d = Defi(widget.mois.fold(0.0, (t, x) => t + x.$2));

  @override
  void initState() {
    super.initState();
    _fete().catchError((_) {});
  }

  /// Une nouvelle ville atteinte depuis ma dernière visite : on fête ça
  Future<void> _fete() async {
    final p = await SharedPreferences.getInstance(), n = DateTime.now(), cle = 'defi_${n.year}_${n.month}';
    if (d.passees <= (p.getInt(cle) ?? 0)) return;
    await p.setInt(cle, d.passees);
    await Future.delayed(const Duration(milliseconds: 700));
    if (!mounted) return;
    dernierAppui = Offset.zero;
    explose(context);
  }

  @override
  Widget build(BuildContext context) {
    final n = DateTime.now(), moi = widget.mois.where((x) => x.$1.id == me?.id).firstOrNull?.$2 ?? 0;
    final reste = DateTime(n.year, n.month + 1).difference(DateTime(n.year, n.month, n.day)).inDays, nb = widget.mois.length;
    return Scaffold(
      appBar: AppBar(title: const Text('Défi du village', style: TextStyle(fontWeight: FontWeight.w800))),
      body: ListView(padding: EdgeInsets.fromLTRB(16, 8, 16, 24 + MediaQuery.paddingOf(context).bottom), children: [
        Glass(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(d.atteint ? 'Bravo, ${d.objectif.$1} est atteint ! On continue jusqu\u2019à ${d.but.$1}' : 'En ${kMonthsLong[n.month - 1]}, courons ensemble jusqu\u2019à ${d.but.$1}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, height: 1.2)),
            const SizedBox(height: 6),
            Text('Toutes vos courses du mois s\u2019additionnent, sans rien faire. Lent ou rapide, 3 km ou 20, tout compte.', style: TextStyle(fontSize: 16, height: 1.35, color: doux(context))),
            const SizedBox(height: 14),
            _Barre(d.part),
            const SizedBox(height: 10),
            Text('${_km(d.total)} km sur ${d.but.$2.round()}', style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900)),
            Text('$nb coureur${nb > 1 ? 's' : ''} · ${reste > 1 ? 'encore $reste jours' : 'dernier jour'}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          ]),
        ),
        const SizedBox(height: 12),
        ClipRRect(borderRadius: BorderRadius.circular(22), child: SatMap(points: d.route, height: 300, progress: AlwaysStoppedAnimation(d.avancee))),
        const SizedBox(height: 12),
        Glass(
          child: Column(children: [
            for (final (i, e) in d.etapes.indexed)
              if (e.$2 <= d.but.$2)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  child: Row(children: [
                    Icon(i < d.passees ? Icons.check_circle : i == d.passees ? Icons.directions_run : Icons.radio_button_unchecked, color: i < d.passees ? const Color(0xFF2BC77A) : i == d.passees ? kYellow : doux(context), size: 26),
                    const SizedBox(width: 12),
                    Expanded(child: Text('${e.$1[0].toUpperCase()}${e.$1.substring(1)}', style: TextStyle(fontSize: 17, fontWeight: i == d.passees ? FontWeight.w800 : FontWeight.w600))),
                    Text(i == d.passees ? 'encore ${_km(e.$2 - d.total)} km' : '${e.$2.round()} km', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: i == d.passees ? null : doux(context))),
                  ]),
                ),
          ]),
        ),
        const SizedBox(height: 12),
        Glass(
          child: Row(children: [
            if (me != null) Avatar(me!, size: 46),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                moi > 0 ? 'Grâce à toi, on a avancé de ${km1(moi)} km. Merci !' : 'Ta prochaine course fera avancer tout le village, même 3 km.',
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, height: 1.3),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 10),
        Center(child: surDecorTexte(context, 'Distances approximatives')),
      ]),
    );
  }
}

Widget surDecorTexte(BuildContext c, String t) => Text(t, style: TextStyle(fontSize: 14, color: doux(c)));
