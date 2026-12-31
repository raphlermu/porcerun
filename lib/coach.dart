import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/cupertino.dart' show CupertinoTimerPicker, CupertinoTimerPickerMode;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'boucles.dart';
import 'coach_plan.dart';
import 'data.dart';
import 'look.dart';
import 'main.dart';
import 'nav.dart';

// ---------------------------------------------------------------------------
// Coach gratuit : programme calculé sur le téléphone à partir des vraies sorties
// ---------------------------------------------------------------------------

class CoachStore {
  static final plan = ValueNotifier<Plan?>(null);
  static List<Fait> faits = [];
  static Niveau niveau = const Niveau(0, 0);
  static double allure = 0; // allure moyenne des 5 dernières sorties (s/km)
  static List<(double, double)> chronos = []; // (km, s) des sorties d'au moins 3 km, 8 dernières semaines

  /// Temps probable aujourd'hui sur [km] (0 : inconnu)
  static double actuel(double km) => chronos.isEmpty ? 0 : chronos.map((c) => predire(c.$1, c.$2, km)).reduce(math.min);
  static double meilleure = 0; // meilleure allure sur au moins 3 km, 8 dernières semaines (s/km)
  /// Sorties avec le cœur mesuré, de la plus ancienne à la plus récente : (bpm, battements par km)
  static List<(int, double)> coeur = [];
  static int bpmFacile = 0; // 80 % du cœur le plus haut vu pendant tes sorties
  static List<String> messages = [];

  static String get _cle => 'coach_${sb.auth.currentUser?.id}';

  static Future<void> charger() async {
    final uid = sb.auth.currentUser?.id;
    if (uid == null) return;
    final p = await SharedPreferences.getInstance();
    Plan? pl;
    try {
      final s = p.getString(_cle);
      if (s != null) pl = Plan.fromJson(jsonDecode(s) as Map);
    } catch (_) {}
    try {
      final rows = await sb.from('activities').select('id,user_id,km,seconds,created_at,sport,run_id,source,bpm,bpm_max').eq('user_id', uid).order('created_at', ascending: false).timeout(const Duration(seconds: 12));
      final r = dedupeActs([for (final x in rows) if (x['sport'] != 'marche') x]);
      faits = [for (final x in r) Fait('${x['id']}', DateTime.parse('${x['created_at']}').toLocal(), (x['km'] as num?)?.toDouble() ?? 0)];
      niveau = Niveau.de(faits, DateTime.now());
      final al = [for (final x in r) if (((x['km'] as num?) ?? 0) >= 1 && ((x['seconds'] as num?) ?? 0) > 0) (x['seconds'] as num) / (x['km'] as num)].take(5).toList();
      allure = al.isEmpty ? 0 : al.reduce((a, b) => a + b) / al.length;
      final lim = DateTime.now().subtract(const Duration(days: 56));
      final rap = [
        for (final x in r)
          if (((x['km'] as num?) ?? 0) >= 3 && ((x['seconds'] as num?) ?? 0) > 0 && DateTime.parse('${x['created_at']}').isAfter(lim))
            (x['seconds'] as num) / (x['km'] as num),
      ].where((a) => a >= 165).toList(); // plus vite que 2'45 : c'était du vélo ou une erreur GPS
      chronos = [
        for (final x in r)
          if (((x['km'] as num?) ?? 0) >= 3 && ((x['seconds'] as num?) ?? 0) / (x['km'] as num) >= 165 && DateTime.parse('${x['created_at']}').isAfter(lim)) ((x['km'] as num).toDouble(), (x['seconds'] as num).toDouble()),
      ];
      meilleure = rap.isEmpty ? 0 : rap.reduce(math.min).toDouble();
      final cu = [for (final x in r) if (x['bpm'] is num && ((x['km'] as num?) ?? 0) >= 2 && ((x['seconds'] as num?) ?? 0) > 0 && DateTime.parse('${x['created_at']}').isAfter(lim)) x];
      coeur = [for (final x in cu.reversed) ((x['bpm'] as num).round(), (x['bpm'] as num) * (x['seconds'] as num) / 60 / (x['km'] as num))];
      // il faut quelques sorties pour que le maximum observé veuille dire quelque chose
      final mx = [for (final x in cu) if (x['bpm_max'] is num) (x['bpm_max'] as num).round()].where((v) => v >= 140 && v <= 215).toList();
      bpmFacile = mx.length < 3 ? 0 : (mx.reduce(math.max) * .8).round();
      if (pl != null) {
        messages = ajuster(pl, faits, DateTime.now());
        if (pl.version < 2 && !jour(DateTime.now()).isAfter(pl.fin)) {
          // programme créé avec l'ancien calcul : on refait la suite, sans toucher à la séance du jour
          construire(pl, niveau, plusJours(jour(DateTime.now()), 1));
          if (pl.course) messages = ['J\u2019ai revu ton programme : regarde tes étapes.'];
        }
        await p.setString(_cle, jsonEncode(pl.toJson()));
      }
    } catch (_) {
      // pas de réseau : on montre le plan tel quel, sans rien déclarer loupé
    }
    plan.value = null;
    plan.value = pl;
  }

  static Future<void> garder(Plan? pl) async {
    final p = await SharedPreferences.getInstance();
    if (pl == null) {
      await p.remove(_cle);
    } else {
      await p.setString(_cle, jsonEncode(pl.toJson()));
    }
    plan.value = null; // force l'affichage
    plan.value = pl;
  }

  static Seance? prochaine(Plan p) {
    final auj = jour(DateTime.now());
    return p.seances.where((s) => s.etat == 'prevue' && !s.date.isBefore(auj)).firstOrNull;
  }
}

/// Le robot coach : il respire, cligne des yeux, salue et bouge la bouche quand il parle
class RobotCoach extends StatefulWidget {
  const RobotCoach({super.key, this.hauteur = 190, this.parle = false, this.content = false});
  final double hauteur;
  final bool parle, content;
  @override
  State<RobotCoach> createState() => _RobotCoachState();
}

class _RobotCoachState extends State<RobotCoach> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(seconds: 6))..repeat();

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final h = widget.hauteur, l = h * .8;
    final calme = MediaQuery.of(context).disableAnimations;
    Widget img(String n) => Image.asset('assets/coach/$n.png', width: l, height: h, gaplessPlayback: true);
    final corps = img('corps'), bras = img('bras');
    final v = {for (final n in ['f_calme', 'f_content', 'f_parle1', 'f_parle2', 'f_cligne']) n: img(n)};
    return Semantics(
      label: 'Ton coach',
      child: SizedBox(
        width: l,
        height: h,
        child: AnimatedBuilder(
          animation: c,
          builder: (_, __) {
            final t = calme ? 0.0 : c.value;
            final souffle = math.sin(t * 2 * math.pi * 2);
            final salut = t < .3 || widget.parle ? math.sin(t * 2 * math.pi * 6) * .13 : 0.0;
            final visage = widget.parle
                ? ((t * 40).floor().isEven ? 'f_parle1' : 'f_parle2')
                : (t % .5) > .47
                    ? 'f_cligne'
                    : widget.content
                        ? 'f_content'
                        : 'f_calme';
            return Stack(children: [
              Transform.rotate(angle: salut, alignment: const Alignment(.34, .1), child: bras),
              corps,
              Transform.translate(offset: Offset(0, souffle * h * .006), child: Transform.rotate(angle: calme ? 0 : math.sin(t * 2 * math.pi) * .03, alignment: const Alignment(0, -.07), child: v[visage])),
            ]);
          },
        ),
      ),
    );
  }
}

/// Le robot et sa bulle ; touche-le pour l'entendre
class CoachParle extends StatefulWidget {
  const CoachParle(this.texte, {super.key, this.content = false});
  final String texte;
  final bool content;
  @override
  State<CoachParle> createState() => _CoachParleState();
}

class _CoachParleState extends State<CoachParle> {
  final voix = Voice();
  bool parle = false;
  Timer? fin;

  Future<void> ecouter() async {
    if (parle) {
      voix.stop();
      fin?.cancel();
      setState(() => parle = false);
      return;
    }
    setState(() => parle = true);
    voix.say(widget.texte);
    // environ 13 lettres par seconde
    fin = Timer(Duration(milliseconds: 900 + widget.texte.length * 75), () {
      if (mounted) setState(() => parle = false);
    });
  }

  @override
  void didUpdateWidget(CoachParle old) {
    super.didUpdateWidget(old);
    if (old.texte != widget.texte && parle) {
      voix.stop();
      fin?.cancel();
      parle = false;
    }
  }

  @override
  void dispose() {
    fin?.cancel();
    voix.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: ecouter,
        child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          RobotCoach(hauteur: 176, parle: parle, content: widget.content),
          const SizedBox(width: 4),
          Expanded(
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
              decoration: BoxDecoration(color: cardColor(context), borderRadius: const BorderRadius.only(topLeft: Radius.circular(20), topRight: Radius.circular(20), bottomRight: Radius.circular(20), bottomLeft: Radius.circular(4)), border: Border.all(color: kYellow, width: 1.5)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(widget.texte, style: const TextStyle(fontSize: 15.5, height: 1.35, fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                Row(mainAxisSize: MainAxisSize.min, children: [Icon(parle ? Icons.stop : Icons.volume_up, size: 17, color: kMuted), const SizedBox(width: 5), Text(parle ? 'Arrêter' : 'Écouter', style: const TextStyle(color: kMuted, fontSize: 13, fontWeight: FontWeight.w700))]),
              ]),
            ),
          ),
        ]),
      );
}

(IconData, Color) styleSeance(String t) => switch (t) {
      'longue' => (Icons.route, const Color(0xFF2F7DE1)),
      'fractionne' => (Icons.bolt, const Color(0xFFD13B2E)),
      'cotes' => (Icons.landscape, const Color(0xFF9B51E0)),
      'allure' => (Icons.speed, const Color(0xFFE08A00)),
      'recup' => (Icons.spa, const Color(0xFF1E9E9A)),
      'course' => (Icons.emoji_events, const Color(0xFFC79200)),
      _ => (Icons.directions_run, const Color(0xFF2E9E4F)),
    };

String titreSeance(String t) => switch (t) { 'longue' => 'Sortie longue', 'fractionne' => 'Fractionné', 'cotes' => 'Côtes', 'allure' => 'Allure soutenue', 'recup' => 'Récupération', 'course' => 'Jour de course', _ => 'Footing' };

String quand(DateTime d) {
  final n = joursEntre(DateTime.now(), d);
  return n == 0 ? 'aujourd\u2019hui' : n == 1 ? 'demain' : '${nomJour(d)} ${d.day} ${kMonthsLong[d.month - 1]}';
}

String _km(double k) => k == k.roundToDouble() ? '${k.round()}' : k.toStringAsFixed(1).replaceAll('.', ',');

void lancerSeance(BuildContext context, Seance s) => Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => LiveScreen(
          run: Run(id: '', organizer: '', date: DateTime.now(), slot: '', km: 0, level: '', ids: <String>{}, joined: true),
          startAt: DateTime.now().add(const Duration(seconds: 5)),
          title: titreSeance(s.type),
          seance: s,
        ),
      ),
    ).then((_) => CoachStore.charger());

/// Le coach demande où courir, puis crée une boucle à la bonne distance
Future<void> choisirChemin(BuildContext context, Seance s) async {
  final conseil = switch (s.type) {
    'fractionne' || 'allure' => 'Pour cette séance, du plat et du goudron, c\u2019est l\u2019idéal.',
    'cotes' => 'Il te faut une montée : pense à une côte que tu connais, ou pars en forêt.',
    'longue' => 'Les chemins sont plus doux pour tes jambes sur une sortie longue.',
    _ => 'Choisis ce qui te fait envie.',
  };
  final c = await showModalBottomSheet<int>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (c) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          CoachParle('Aujourd\u2019hui : ${titreSeance(s.type).toLowerCase()}, ${_km(s.km)} km. Où veux-tu courir ? $conseil'),
          const SizedBox(height: 8),
          for (final (v, i, t, d) in const [
            (2, Icons.forest, 'En forêt', 'Chemins, forêt et champs'),
            (3, Icons.holiday_village, 'Dans le village', 'Je reste dans les rues'),
            (1, Icons.add_road, 'Sur le goudron', 'Rues et pistes cyclables, villages voisins'),
            (4, Icons.explore, 'Mes rues manquantes', 'Des rues que tu n\u2019as pas encore courues'),
            (0, Icons.shuffle, 'Surprends-moi', 'Rues et chemins mélangés'),
            (9, Icons.directions_run, 'Je connais mon chemin', 'Je pars sans boucle, le coach m\u2019accompagne'),
          ])
            ListTile(leading: Icon(i, color: kYellow, size: 28), title: Text(t, style: const TextStyle(fontWeight: FontWeight.w800)), subtitle: Text(d), onTap: () => Navigator.pop(c, v)),
        ]),
      ),
    ),
  );
  if (c == null || !context.mounted) return;
  if (c == 9) {
    lancerSeance(context, s);
    return;
  }
  await Navigator.push(context, MaterialPageRoute(builder: (_) => BouclesPage(terrain: c, seance: s)));
  CoachStore.charger().catchError((_) {});
}

/// Rappel de la prochaine séance sur l'accueil (rien si aucun programme)
class CoachTile extends StatefulWidget {
  const CoachTile({super.key});
  @override
  State<CoachTile> createState() => _CoachTileState();
}

class _CoachTileState extends State<CoachTile> {
  @override
  void initState() {
    super.initState();
    CoachStore.charger().catchError((_) {});
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Plan?>(
        valueListenable: CoachStore.plan,
        builder: (_, p, __) {
          final s = p == null ? null : CoachStore.prochaine(p);
          if (s == null) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Glass(
              padding: EdgeInsets.zero,
              child: ListTile(
                leading: const RobotCoach(hauteur: 54),
                title: const Text('Mon programme', style: TextStyle(fontWeight: FontWeight.w800)),
                subtitle: Text('${quand(s.date)[0].toUpperCase()}${quand(s.date).substring(1)} : ${titreSeance(s.type).toLowerCase()}, ${_km(s.km)} km'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CoachPage())),
              ),
            ),
          );
        },
      );
}

class CoachPage extends StatefulWidget {
  const CoachPage({super.key});
  @override
  State<CoachPage> createState() => _CoachPageState();
}

class _CoachPageState extends State<CoachPage> {
  bool pret = false;
  late DateTime mois = DateTime(DateTime.now().year, DateTime.now().month);
  DateTime choisi = jour(DateTime.now());

  @override
  void initState() {
    super.initState();
    CoachStore.charger().catchError((_) {}).whenComplete(() {
      if (mounted) setState(() => pret = true);
    });
  }

  void snack(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  /// Cette semaine : séances, km courus depuis lundi, km encore prévus
  (List<Seance>, double, double) semaine(Plan p) {
    final lu = lundi(DateTime.now()), fin = plusJours(lu, 7);
    final l = [for (final s in p.seances) if (!s.date.isBefore(lu) && s.date.isBefore(fin)) s];
    return (
      l,
      CoachStore.faits.where((f) => !jour(f.date).isBefore(lu)).fold<double>(0, (a, f) => a + f.km),
      l.where((s) => s.etat == 'prevue').fold<double>(0, (a, s) => a + s.km),
    );
  }

  /// Objectif de vitesse : départ, maintenant, arrivée
  Widget carteVitesse(Plan p) {
    if (p.gain <= 0) {
      return Glass(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Combien veux-tu gagner en vitesse ?', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
          const SizedBox(height: 4),
          Text(CoachStore.meilleure > 0 ? 'Je calcule un gain réaliste d\u2019après tes sorties et le temps qu\u2019il reste.' : 'Il me faut d\u2019abord une sortie d\u2019au moins 3 km pour l\u2019estimer.', style: const TextStyle(color: kMuted)),
          if (CoachStore.meilleure > 0) ...[const SizedBox(height: 10), FilledButton.icon(onPressed: () => fixerVitesse(p), icon: const Icon(Icons.speed), label: const Text('Estimer mon gain'))],
        ]),
      );
    }
    Widget v(String t, double a, {bool fort = false}) => Expanded(
          child: Column(children: [Text(a > 0 ? '${fmtPace(a)} /km' : '—', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18, color: fort ? kYellow : null)), Text(t, textAlign: TextAlign.center, style: const TextStyle(color: kMuted, fontSize: 12.5))]),
        );
    final atteint = CoachStore.meilleure > 0 && CoachStore.meilleure <= p.allureFinale;
    return Glass(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Expanded(child: Text('Mon objectif de vitesse', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18))),
          TextButton(onPressed: () => fixerVitesse(p), child: const Text('Modifier')),
        ]),
        Row(children: [v('au départ', p.depart), v('ma meilleure\nrécente', CoachStore.meilleure), v('à la fin', p.allureFinale, fort: true)]),
        const SizedBox(height: 8),
        Text(atteint ? 'Objectif déjà atteint, bravo ! Tu peux en fixer un nouveau.' : 'Soit ${(p.depart - p.allureFinale).round()} s de moins par km. Allure soutenue visée en ce moment : ${fmtPace(p.allureVisee(DateTime.now()))} /km.', style: const TextStyle(color: kMuted, height: 1.35)),
      ]),
    );
  }

  Future<void> fixerVitesse(Plan p) async {
    final sem = math.max(0, joursEntre(DateTime.now(), p.fin)) / 7;
    final ref = CoachStore.meilleure;
    if (ref <= 0) return snack('Il me faut une sortie d\u2019au moins 3 km.');
    if (sem < 2) return snack('Il reste moins de deux semaines : trop court pour viser un gain.');
    final g = await showModalBottomSheet<double>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            CoachParle('Ta meilleure allure récente est de ${ditAllure(ref)}. Voici ce que tu peux viser en ${sem.round()} semaines.'),
            const SizedBox(height: 10),
            for (final n in niveauxGain) ChoixGain(n, ref, sem, false, () => Navigator.pop(c, n.$2 * gainRealiste(sem))),
            const Text('C\u2019est une estimation, pas une promesse : elle dépend de ta régularité, du sommeil et du terrain.', style: TextStyle(color: kMuted, fontSize: 12.5)),
          ]),
        ),
      ),
    );
    if (g == null) return;
    p
      ..gain = g
      ..depart = ref
      ..gainDepuis = jour(DateTime.now());
    await CoachStore.garder(p);
    if (mounted) setState(() {});
  }

  /// Objectif cardio : le cœur travaille-t-il moins pour la même distance ?
  Widget carteCoeur() {
    final c = CoachStore.coeur;
    double moy(Iterable<double> l) => l.reduce((a, b) => a + b) / l.length;
    Widget corps;
    if (c.length < 6) {
      corps = Text('Il me faut 6 sorties avec le cœur mesuré par ta montre pour comparer (${c.length} pour l\u2019instant).', style: const TextStyle(color: kMuted, height: 1.35));
    } else {
      final avant = moy(c.take(3).map((x) => x.$2)), apres = moy(c.skip(c.length - 3).map((x) => x.$2));
      final d = ((apres - avant) / avant * 100).round();
      corps = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(d <= -2 ? '↘ ${-d} % de battements en moins par km : ton cardio progresse !' : d >= 2 ? '↗ $d % de battements en plus par km. Fatigue, chaleur ou parcours plus dur : on y va doucement.' : '→ Stable pour l\u2019instant.', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        const SizedBox(height: 6),
        Text('${avant.round()} battements par km sur tes 3 premières sorties des 8 dernières semaines, ${apres.round()} sur les 3 dernières.', style: const TextStyle(color: kMuted, height: 1.35)),
      ]);
    }
    return Glass(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Mon cardio', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
        const SizedBox(height: 6),
        corps,
        if (CoachStore.bpmFacile > 0) Padding(padding: const EdgeInsets.only(top: 8), child: Text('En footing, reste sous ${CoachStore.bpmFacile} bpm environ. Le plus sûr : pouvoir parler sans t\u2019essouffler.', style: const TextStyle(height: 1.35))),
      ]),
    );
  }

  Future<void> fixerTemps(Plan p) async {
    final t = await demanderTemps(context, p.kmCourse, p.titre, p.fin);
    if (t == null) return;
    p.viser(t, CoachStore.actuel(p.kmCourse), jour(DateTime.now()));
    // la méthode change : on refait la suite, sans toucher à la séance du jour
    construire(p, CoachStore.niveau, plusJours(jour(DateTime.now()), 1));
    p.conseil = t == 0 ? 'Objectif : finir avec le sourire. Surtout de l\u2019endurance, peu de vitesse.' : 'Objectif ${ditTemps(t)} : j\u2019ajoute des blocs à l\u2019allure de ta course.';
    CoachStore.messages = [];
    await CoachStore.garder(p);
    if (mounted) setState(() {});
  }

  /// Temps visé à la course, comparé à ce que tu vaux aujourd'hui
  Widget carteTemps(Plan p) {
    if (p.temps < 0) {
      return Glass(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('En combien de temps veux-tu la faire ?', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
          const SizedBox(height: 4),
          const Text('Juste finir ou viser un chrono : les séances ne sont pas les mêmes.', style: TextStyle(color: kMuted)),
          const SizedBox(height: 10),
          FilledButton.icon(onPressed: () => fixerTemps(p), icon: const Icon(Icons.timer), label: const Text('Choisir mon objectif')),
        ]),
      );
    }
    final a = CoachStore.actuel(p.kmCourse), sem = math.max(0, joursEntre(DateTime.now(), p.fin)) / 7;
    Widget v(String t, String x, {bool fort = false}) => Expanded(child: Column(children: [Text(x, style: TextStyle(fontWeight: FontWeight.w900, fontSize: 19, color: fort ? kYellow : null)), Text(t, textAlign: TextAlign.center, style: const TextStyle(color: kMuted, fontSize: 12.5))]));
    return Glass(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Expanded(child: Text('Mon chrono', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18))),
          TextButton(onPressed: () => fixerTemps(p), child: const Text('Modifier')),
        ]),
        Row(children: [
          v('estimé aujourd\u2019hui', a > 0 ? ditTemps(a.round()) : '—'),
          v('objectif', p.temps == 0 ? 'Finir' : ditTemps(p.temps), fort: true),
          if (p.temps > 0) v('allure de course', '${fmtPace(p.temps / p.kmCourse)} /km'),
        ]),
        const SizedBox(height: 8),
        Text(p.temps == 0 ? 'On travaille surtout l\u2019endurance, sans pression du chrono.' : avisTemps(p.temps, a, sem).$2, style: const TextStyle(color: kMuted, height: 1.35)),
      ]),
    );
  }

  /// Étapes vers la course : on voit quand la distance est courue pour la première fois
  Widget carteEtapes(Plan p) {
    final l = etapesCles(p), auj = jour(DateTime.now());
    final pret = pretLe(p);
    Widget ligne(IconData i, Color c, String t, String d, {bool fort = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(children: [
            Icon(i, color: c, size: 24),
            const SizedBox(width: 10),
            Expanded(child: Text(t, style: TextStyle(fontWeight: fort ? FontWeight.w900 : FontWeight.w700, fontSize: fort ? 16.5 : 15))),
            Text(d, style: TextStyle(color: fort ? null : kMuted, fontWeight: FontWeight.w700)),
          ]),
        );
    String j(DateTime d) => '${d.day} ${kMonthsLong[d.month - 1]}${d.year != auj.year ? ' ${d.year}' : ''}';
    return Glass(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Mes étapes', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
        const SizedBox(height: 4),
        Text(pret != null && joursEntre(pret, p.fin) > 13 ? 'Tu cours la distance complète ${(joursEntre(pret, p.fin) / 7).round()} semaines avant le jour J.' : 'Le délai ne permet pas de courir toute la distance avant : c\u2019est normal, la fraîcheur du jour J fait le reste.', style: const TextStyle(color: kMuted, height: 1.35)),
        const SizedBox(height: 6),
        for (final (k, d) in l)
          k == p.kmCourse
              ? ligne(CoachStore.faits.any((f) => f.km >= k * .94) ? Icons.check_circle : Icons.star, kYellow, '${_km(k)} km : toute la distance !', j(d), fort: true)
              : ligne(CoachStore.faits.any((f) => f.km >= k) ? Icons.check_circle : Icons.radio_button_unchecked, const Color(0xFF2F7DE1), 'Sortie de ${_km(k)} km', CoachStore.faits.any((f) => f.km >= k) ? 'déjà fait' : j(d)),
        ligne(Icons.emoji_events, const Color(0xFFC79200), 'Jour de course', j(p.fin), fort: true),
      ]),
    );
  }

  Widget carteSemaine(Plan p) {
    final (l, couru, reste) = semaine(p);
    Widget chiffre(String v, String t) => Expanded(
          child: Column(children: [Text(v, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 22)), Text(t, textAlign: TextAlign.center, style: const TextStyle(color: kMuted, fontSize: 12.5))]),
        );
    return Glass(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Cette semaine', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
        const SizedBox(height: 10),
        Row(children: [chiffre('${km1(couru)} km', 'déjà courus'), chiffre('${_km(reste)} km', 'encore prévus'), chiffre('${km1(couru + reste)} km', 'au total')]),
        const SizedBox(height: 8),
        if (l.isEmpty) const Text('Aucune séance prévue d\u2019ici dimanche.', style: TextStyle(color: kMuted)),
        for (final s in l) LigneSeance(s, onDeplacer: () => deplacer(p, s)),
        const SizedBox(height: 8),
        SizedBox(width: double.infinity, child: OutlinedButton.icon(onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ProgrammePage(p))), icon: const Icon(Icons.list_alt), label: const Text('Voir tout mon programme'))),
      ]),
    );
  }

  String discours(Plan p) {
    final s = CoachStore.prochaine(p);
    final b = <String>[];
    if (jour(DateTime.now()).isAfter(p.fin)) return 'Programme terminé, bravo ! On se fixe un nouvel objectif ?';
    if (CoachStore.messages.isNotEmpty) {
      b.addAll(CoachStore.messages.take(2));
    } else if (p.conseil.isNotEmpty) {
      b.add(p.conseil);
    }
    final auj = jour(DateTime.now());
    final faite = p.seances.where((x) => x.date == auj && x.etat == 'faite').firstOrNull;
    if (faite != null) {
      b.add('Séance du jour faite, bravo !');
    } else if (s == null || s.date != auj) {
      b.add('Aujourd\u2019hui, c\u2019est repos.');
    }
    if (s != null) b.add('${s.date == auj ? 'Aujourd\u2019hui' : 'Prochaine séance ${quand(s.date)}'} : ${titreSeance(s.type).toLowerCase()}, ${_km(s.km)} km.');
    final (_, _, reste) = semaine(p);
    if (reste > 0) b.add('Encore ${_km(reste)} km à courir cette semaine.');
    return b.isEmpty ? 'Tout est à jour. Repose-toi bien !' : b.join(' ');
  }

  Future<void> menu(Plan p) async {
    final c = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (p.course) ListTile(leading: Icon(Icons.event, color: kYellow), title: const Text('Changer la date de la course', style: TextStyle(fontWeight: FontWeight.w700)), subtitle: const Text('Reportée ou avancée : je refais la suite du programme'), onTap: () => Navigator.pop(c, 97)),
          for (final (v, i, t, d) in const [
            (3, Icons.bedtime, 'Pause de 3 jours', 'Fatigué, occupé'),
            (7, Icons.beach_access, 'Pause d\u2019une semaine', 'Vacances, malade : on reprendra plus doucement'),
            (14, Icons.healing, 'Pause de deux semaines', 'Blessure : reprends seulement quand la douleur est partie'),
            (99, Icons.flag, 'Changer d\u2019objectif', 'On repart des premières questions'),
            (98, Icons.stop_circle_outlined, 'Arrêter l\u2019objectif', 'Course annulée, plus envie, autre projet : aucun souci'),
          ])
            ListTile(leading: Icon(i, color: kYellow), title: Text(t, style: const TextStyle(fontWeight: FontWeight.w700)), subtitle: Text(d), onTap: () => Navigator.pop(c, v)),
        ])),
      ),
    );
    if (c == null || !mounted) return;
    if (c == 97) {
      final d = await pickDate(context, p.fin.isBefore(jour(DateTime.now())) ? jour(DateTime.now()) : p.fin);
      if (d == null || !mounted) return;
      final n = Plan(objectif: p.objectif, fin: jour(d), jours: p.jours, debut: p.debut)
        ..bilan = p.bilan
        ..temps = p.temps
        ..gain = p.gain
        ..depart = p.depart
        ..gainDepuis = p.gainDepuis
        ..pause = p.pause
        ..rythme = p.rythme
        ..seances = [for (final s in p.seances) if (s.type != 'course') s];
      final pic = construire(n, CoachStore.niveau, jour(DateTime.now()));
      n.conseil = 'C\u2019est noté : course le ${d.day} ${kMonthsLong[d.month - 1]}. J\u2019ai refait la suite.${delaiSerre(n, pic) ? ' Le délai est court, vise surtout de finir.' : ''}';
      CoachStore.messages = [];
      await CoachStore.garder(n);
      if (mounted) setState(() {});
      return;
    }
    if (c == 99 || c == 98) {
      final c0 = c;
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(title: Text(c0 == 98 ? 'Arrêter l\u2019objectif ?' : 'Changer d\u2019objectif ?'), content: const Text('Ton programme sera effacé. Tes sorties, elles, restent enregistrées.'), actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Continuer'))]),
      );
      if (ok == true) {
        await CoachStore.garder(null);
        CoachStore.messages = [];
        if (!mounted) return;
        if (c0 == 98) {
          Navigator.pop(context);
        } else {
          setState(() {});
        }
      }
      return;
    }
    final auj = jour(DateTime.now());
    p
      ..pause = plusJours(auj, c)
      ..rythme = c >= 7 ? 'baisse' : 'garde'
      ..conseil = 'Pause jusqu\u2019au ${plusJours(auj, c).day} ${kMonthsLong[plusJours(auj, c).month - 1]}. J\u2019ai refait ton calendrier.';
    construire(p, CoachStore.niveau, auj);
    CoachStore.messages = [];
    await CoachStore.garder(p);
    if (mounted) setState(() {});
  }

  Future<void> deplacer(Plan p, Seance s) async {
    final d = await deplacerSeance(context, p, s);
    if (d != null && mounted) setState(() => choisi = d);
  }

  Widget calendrier(Plan p) {
    final premier = DateTime(mois.year, mois.month), nb = DateTime(mois.year, mois.month + 1, 0).day, vide = premier.weekday - 1;
    final auj = jour(DateTime.now());
    final par = {for (final s in p.seances) s.date: s};
    final courus = {for (final f in CoachStore.faits) jour(f.date)};
    return Glass(
      child: Column(children: [
        Row(children: [
          IconButton(tooltip: 'Mois précédent', onPressed: () => setState(() => mois = DateTime(mois.year, mois.month - 1)), icon: const Icon(Icons.chevron_left)),
          Expanded(child: Text('${kMonthsLong[mois.month - 1]} ${mois.year}', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17))),
          IconButton(tooltip: 'Mois suivant', onPressed: () => setState(() => mois = DateTime(mois.year, mois.month + 1)), icon: const Icon(Icons.chevron_right)),
        ]),
        Row(children: [for (final j in const ['L', 'M', 'M', 'J', 'V', 'S', 'D']) Expanded(child: Center(child: Text(j, style: const TextStyle(color: kMuted, fontWeight: FontWeight.w700))))]),
        const SizedBox(height: 4),
        for (var l = 0; l * 7 < vide + nb; l++)
          Row(children: [
            for (var k = 0; k < 7; k++)
              Expanded(
                child: Builder(builder: (_) {
                  final n = l * 7 + k - vide + 1;
                  if (n < 1 || n > nb) return const SizedBox(height: 50);
                  final d = DateTime(mois.year, mois.month, n), s = par[d];
                  final st = s == null ? null : styleSeance(s.type);
                  final loupee = s?.etat == 'manquee';
                  return InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => setState(() => choisi = d),
                    child: Container(
                      height: 50,
                      margin: const EdgeInsets.all(1.5),
                      decoration: BoxDecoration(
                        color: st == null || loupee ? null : st.$2.withValues(alpha: s!.etat == 'faite' ? .32 : .13),
                        borderRadius: BorderRadius.circular(12),
                        border: d == choisi ? Border.all(color: kYellow, width: 2) : null,
                      ),
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Text('$n', style: TextStyle(fontSize: 13, fontWeight: d == auj ? FontWeight.w900 : FontWeight.w600, color: d == auj ? kYellow : null)),
                        if (st != null) Icon(s!.etat == 'faite' ? Icons.check_circle : loupee ? Icons.remove : st.$1, size: 19, color: loupee ? kMuted : st.$2) else if (courus.contains(d)) const Icon(Icons.circle, size: 7, color: kMuted) else const SizedBox(height: 7),
                      ]),
                    ),
                  );
                }),
              ),
          ]),
      ]),
    );
  }

  Widget carte(Plan p, Seance s) {
    final (ic, col) = styleSeance(s.type);
    final auj = jour(DateTime.now());
    return Glass(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          CircleAvatar(backgroundColor: col, child: Icon(ic, color: Colors.white)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(titreSeance(s.type), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
              Text('${_km(s.km)} km · ${quand(s.date)}${s.deplacee ? ' · déplacée' : ''}', style: const TextStyle(color: kMuted)),
            ]),
          ),
        ]),
        const SizedBox(height: 10),
        Text(s.detail, style: const TextStyle(height: 1.35)),
        if (p.allureVisee(s.date) > 0 && s.type == 'allure') Text('Allure visée : environ ${fmtPace(p.allureVisee(s.date))} /km pendant les blocs.', style: const TextStyle(fontWeight: FontWeight.w700, height: 1.5)),
        if (p.allureVisee(s.date) > 0 && s.type == 'fractionne') Text('Pendant les minutes vite : plus vite que ${fmtPace(p.allureVite(s.date))} /km.', style: const TextStyle(fontWeight: FontWeight.w700, height: 1.5)),
        const SizedBox(height: 10),
        if (s.etat == 'faite') ...[
          const Text('✅ Faite ! Comment c\u2019était ?', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Wrap(spacing: 8, children: [
            for (final (v, t) in const [(1, '😀 Facile'), (2, '🙂 Bien'), (3, '😮‍💨 Dur')])
              ChoiceChip(
                label: Text(t),
                selected: s.ressenti == v,
                onSelected: (_) async {
                  s.ressenti = v;
                  await CoachStore.garder(p);
                  if (mounted) setState(() {});
                },
              ),
          ]),
        ] else if (s.etat == 'manquee')
          const Text('Séance non faite. Pas besoin de la rattraper, le programme s\u2019adapte.', style: TextStyle(color: kMuted))
        else
          Wrap(spacing: 8, runSpacing: 8, children: [
            if (s.date == auj) FilledButton.icon(onPressed: () => s.type == 'course' ? lancerSeance(context, s) : choisirChemin(context, s), icon: const Icon(Icons.play_arrow), label: const Text('Lancer avec le coach')),
            if (s.type != 'course') OutlinedButton.icon(onPressed: () => deplacer(p, s), icon: const Icon(Icons.event_repeat), label: const Text('Déplacer')),
          ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Plan?>(
        valueListenable: CoachStore.plan,
        builder: (_, p, __) {
          if (!pret) return Scaffold(appBar: AppBar(title: const Text('Mon coach')), body: const Center(child: CircularProgressIndicator()));
          if (p == null) return CoachQuestions(onFini: () => setState(() => choisi = jour(DateTime.now())));
          final auj = jour(DateTime.now());
          final duJour = [for (final s in p.seances) if (s.date == choisi) s];
          final seancesAuj = [for (final s in p.seances) if (s.date == auj) s];
          final reste = joursEntre(auj, p.fin);
          return Scaffold(
            appBar: AppBar(title: const Text('Mon coach', style: TextStyle(fontWeight: FontWeight.w700)), actions: [IconButton(tooltip: 'Pause ou nouvel objectif', icon: const Icon(Icons.tune), onPressed: () => menu(p))]),
            body: ListView(padding: const EdgeInsets.all(16), children: [
              CoachParle(discours(p), content: p.rythme == 'monte'),
              const SizedBox(height: 12),
              const Padding(padding: EdgeInsets.only(left: 4, bottom: 6), child: Text('Aujourd\u2019hui', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18))),
              if (seancesAuj.isEmpty) const Glass(child: Text('Repos : 0 km. C\u2019est là que tes jambes progressent.', style: TextStyle(fontWeight: FontWeight.w600))),
              for (final s in seancesAuj) carte(p, s),
              const SizedBox(height: 12),
              carteSemaine(p),
              const SizedBox(height: 12),
              calendrier(p),
              const SizedBox(height: 12),
              if (choisi != auj && duJour.isEmpty) Glass(child: Text('Repos ${quand(choisi)}. C\u2019est là que tes jambes progressent.', style: const TextStyle(fontWeight: FontWeight.w600))),
              if (choisi != auj) for (final s in duJour) carte(p, s),
              if (p.course && !auj.isAfter(p.fin)) ...[const SizedBox(height: 12), carteTemps(p), const SizedBox(height: 12), carteEtapes(p)],
              if (p.objectif == 'cardio') ...[const SizedBox(height: 12), carteCoeur()],
              if (p.objectif == 'vite' && !auj.isAfter(p.fin)) ...[const SizedBox(height: 12), carteVitesse(p)],
              const SizedBox(height: 12),
              Glass(
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(p.titre, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
                      Text(reste < 0 ? 'Terminé' : p.course ? 'Course dans $reste jour${reste > 1 ? 's' : ''}' : 'Encore ${(reste / 7).ceil()} semaine${reste > 7 ? 's' : ''}', style: const TextStyle(color: kMuted)),
                    ]),
                  ),
                  Text(switch (p.rythme) { 'monte' => '↗ on augmente', 'baisse' => '↘ on allège', _ => '→ on garde le rythme' }, style: const TextStyle(color: kMuted, fontWeight: FontWeight.w700)),
                ]),
              ),
              const SizedBox(height: 12),
              const Text('Le coach se base sur tes sorties et fait le point chaque lundi. Douleur, malaise ou fièvre : arrête-toi. En cas de problème de santé, demande l\u2019avis de ton médecin avant de suivre un programme.', style: TextStyle(color: kMuted, fontSize: 12.5, height: 1.35)),
              const SizedBox(height: 24),
            ]),
          );
        },
      );
}

/// « 1 h 52 » ou « 48 min »
String ditTemps(int s) {
  final m = (s / 60).round();
  return m >= 60 ? '${m ~/ 60} h ${(m % 60).toString().padLeft(2, '0')}' : '$m min';
}

/// Demande le temps visé : 0 pour « juste finir », null si annulé
Future<int?> demanderTemps(BuildContext context, double km, String nom, DateTime date) {
  final a = CoachStore.actuel(km), sem = math.max(0, joursEntre(DateTime.now(), date)) / 7;
  return showModalBottomSheet<int>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (c) => _FeuilleTemps(km, nom, a, sem),
  );
}

class _FeuilleTemps extends StatefulWidget {
  const _FeuilleTemps(this.km, this.nom, this.actuel, this.sem);
  final double km, actuel, sem;
  final String nom;
  @override
  State<_FeuilleTemps> createState() => _FeuilleTempsState();
}

class _FeuilleTempsState extends State<_FeuilleTemps> {
  bool perso = false;
  late int s = (((widget.actuel > 0 ? widget.actuel * (1 - gainRealiste(widget.sem)) : widget.km * 390) / 60).round() * 60);

  @override
  Widget build(BuildContext context) {
    final a = widget.actuel;
    Widget ligne(String t, String d, VoidCallback f, [IconData? i]) => ListTile(leading: Icon(i ?? Icons.timer, color: kYellow), title: Text(t, style: const TextStyle(fontWeight: FontWeight.w800)), subtitle: Text(d), onTap: f);
    final (code, avis) = avisTemps(s, a, widget.sem);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          CoachParle(perso ? avis : a > 0 ? 'D\u2019après tes sorties, tu vaux environ ${ditTemps(a.round())} sur ${widget.nom.toLowerCase()}. Tu veux viser quoi ?' : 'En combien de temps veux-tu le faire ? Je n\u2019ai pas encore assez de sorties pour estimer ton niveau.'),
          const SizedBox(height: 8),
          if (!perso) ...[
            ligne('Juste finir', 'Endurance avant tout, sans pression du chrono', () => Navigator.pop(context, 0), Icons.sentiment_satisfied_alt),
            if (a > 0)
              for (final n in niveauxGain)
                Builder(builder: (_) {
                  final t = (a * (1 - n.$2 * gainRealiste(widget.sem)) / 60).round() * 60;
                  return ligne('${n.$1} : ${ditTemps(t)}', '${n.$3} · ${fmtPace(t / widget.km)} /km', () => Navigator.pop(context, t));
                }),
            ligne('Choisir mon temps', 'Tu as un chrono précis en tête', () => setState(() => perso = true), Icons.edit),
            const Text('Estimation calculée d\u2019après tes sorties d\u2019entraînement : le jour J, le parcours, la météo et la forme changent tout.', style: TextStyle(color: kMuted, fontSize: 12.5)),
          ] else ...[
            SizedBox(height: 170, child: CupertinoTimerPicker(mode: CupertinoTimerPickerMode.hm, initialTimerDuration: Duration(seconds: s), onTimerDurationChanged: (d) => setState(() => s = d.inSeconds))),
            Text(s > 0 ? 'Soit ${fmtPace(s / widget.km)} /km' : '', style: TextStyle(fontWeight: FontWeight.w800, color: code == 'non' ? kOrange : null)),
            const SizedBox(height: 10),
            Row(children: [
              TextButton(onPressed: () => setState(() => perso = false), child: const Text('Retour')),
              const Spacer(),
              // plus vite que le record du monde : c'est une erreur de saisie
              FilledButton(onPressed: s / widget.km < 150 ? null : () => Navigator.pop(context, s), child: Text(code == 'non' ? 'Viser quand même' : 'Valider')),
            ]),
          ],
        ]),
      ),
    );
  }
}

/// « 5 minutes 40 au kilomètre », pour la voix
String ditAllure(double a) => '${a.round() ~/ 60} minutes ${(a.round() % 60).toString().padLeft(2, '0')} au kilomètre';

/// Un niveau d'ambition, avec l'allure visée et le temps gagné sur 5 km
class ChoixGain extends StatelessWidget {
  const ChoixGain(this.n, this.reference, this.semaines, this.choisi, this.onTap, {super.key});
  final (String, double, String) n;
  final double reference, semaines;
  final bool choisi;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final g = n.$2 * gainRealiste(semaines), a = reference * (1 - g);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: choisi ? kYellow.withValues(alpha: .12) : cardColor(context),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: choisi ? kYellow : const Color(0x558E9197), width: choisi ? 2 : 1.2)),
        child: ListTile(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: Text('${n.$1} : ${fmtPace(a)} /km', style: const TextStyle(fontWeight: FontWeight.w800)),
          subtitle: Text('${n.$3} · environ ${((reference - a) * 5).round()} s de moins sur 5 km'),
          onTap: onTap,
        ),
      ),
    );
  }
}

/// Ce jour est-il possible pour cette séance ? Null : oui, sinon la raison
String? empeche(Plan p, Seance s, DateTime d) {
  if (p.seances.any((x) => x != s && x.date == d && x.etat != 'manquee')) return 'Il y a déjà une séance ce jour-là.';
  if (d.isAfter(p.fin) || (p.course && joursEntre(d, p.fin) <= 1)) return 'Trop près de la course : garde ce jour pour te reposer.';
  return null;
}

/// Deux séances dures d'affilée si on la met ce jour-là
bool colleDure(Plan p, Seance s, DateTime d) => s.dure && p.seances.any((x) => x != s && x.dure && x.etat != 'manquee' && joursEntre(x.date, d).abs() == 1);

/// Choix du nouveau jour en un appui ; renvoie le jour choisi, null si rien n'a changé
Future<DateTime?> deplacerSeance(BuildContext context, Plan p, Seance s) async {
  final auj = jour(DateTime.now()), dimanche = plusJours(lundi(s.date), 6);
  final libres = [
    for (var i = 0; i < 10; i++)
      if (plusJours(auj, i) != s.date && empeche(p, s, plusJours(auj, i)) == null) plusJours(auj, i),
  ].take(6).toList();
  String maj(String t) => '${t[0].toUpperCase()}${t.substring(1)}';
  final messager = ScaffoldMessenger.of(context);
  final r = await showModalBottomSheet<Object>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (c) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Text('${titreSeance(s.type)}, ${_km(s.km)} km', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 21))),
          Padding(padding: const EdgeInsets.fromLTRB(12, 4, 12, 6), child: Text('Prévue ${quand(s.date)}. Quel jour veux-tu la faire ?', style: const TextStyle(fontSize: 16, height: 1.35))),
          for (final d in libres)
            ListTile(
              tileColor: Colors.transparent,
              leading: Icon(Icons.event_available, color: kYellow, size: 27),
              title: Text(maj(quand(d)), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
              subtitle: colleDure(p, s, d) ? const Text('Juste à côté d\u2019une séance dure : vas-y doucement') : d.isAfter(dimanche) ? const Text('La semaine d\u2019après') : null,
              onTap: () => Navigator.pop(c, d),
            ),
          ListTile(tileColor: Colors.transparent, leading: Icon(Icons.calendar_month, color: kYellow, size: 27), title: const Text('Choisir une autre date', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17)), onTap: () => Navigator.pop(c, 'autre')),
        ]),
      ),
    ),
  );
  if (r == null || !context.mounted) return null;
  final d0 = r is DateTime ? r : await pickDate(context, s.date.isBefore(auj) ? auj : s.date);
  if (d0 == null) return null;
  final d = jour(d0);
  if (d == s.date) return null;
  void dit(String t) => messager.showSnackBar(SnackBar(content: Text(t)));
  final non = d.isBefore(auj) ? 'Ce jour est déjà passé.' : empeche(p, s, d);
  if (non != null) {
    dit(non);
    return null;
  }
  final colle = colleDure(p, s, d);
  s
    ..date = d
    ..deplacee = true;
  p.seances.sort((a, b) => a.date.compareTo(b.date));
  CoachStore.messages = [];
  await CoachStore.garder(p);
  dit(colle ? 'Déplacée. Attention : deux séances dures se suivent, vas-y doucement.' : 'C\u2019est noté : ${titreSeance(s.type).toLowerCase()} ${quand(d)}.');
  return d;
}

/// Tout le programme, semaine par semaine
class ProgrammePage extends StatefulWidget {
  const ProgrammePage(this.p, {super.key});
  final Plan p;
  @override
  State<ProgrammePage> createState() => _ProgrammePageState();
}

class _ProgrammePageState extends State<ProgrammePage> {
  Plan get p => widget.p;

  @override
  Widget build(BuildContext context) {
    final sem = <DateTime, List<Seance>>{};
    for (final s in p.seances) {
      sem.putIfAbsent(lundi(s.date), () => []).add(s);
    }
    final lu = lundi(DateTime.now());
    final cles = sem.keys.toList()..sort();
    String j(DateTime d) => '${d.day} ${kMonthsLong[d.month - 1]}';
    // la plus grande sortie se voit sans déplier la semaine
    String resumeSemaine(List<Seance> l) {
      if (l.any((s) => s.type == 'course')) return '\n🏁 Jour de course';
      final g = l.where((s) => s.type == 'longue').firstOrNull;
      if (g == null) return '';
      return p.course && g.km >= p.kmCourse * .94 ? '\n⭐ Sortie longue : ${_km(g.km)} km, toute la distance' : '\nSortie longue : ${_km(g.km)} km';
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Mon programme', style: TextStyle(fontWeight: FontWeight.w700))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text('${p.titre} · jusqu\u2019au ${j(p.fin)}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
        const SizedBox(height: 4),
        const Text('Les semaines à venir peuvent bouger : je les ajuste chaque lundi selon ce que tu as couru.\n\nUn empêchement ? Touche une séance pour changer son jour.', style: TextStyle(color: kMuted, height: 1.35)),
        const SizedBox(height: 12),
        for (var i = 0; i < cles.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Glass(
              padding: EdgeInsets.zero,
              child: Theme(
                data: Theme.of(context).copyWith(dividerColor: Colors.transparent, listTileTheme: Theme.of(context).listTileTheme.copyWith(tileColor: Colors.transparent)),
                child: ExpansionTile(
                  initiallyExpanded: cles[i] == lu,
                  title: Text(cles[i] == lu ? 'Cette semaine' : 'Semaine ${i + 1}', style: TextStyle(fontWeight: FontWeight.w800, color: cles[i] == lu ? kYellow : null)),
                  subtitle: Text('Du ${j(cles[i])} au ${j(plusJours(cles[i], 6))}${resumeSemaine(sem[cles[i]]!)}'),
                  trailing: Text('${_km(sem[cles[i]]!.fold<double>(0, (a, s) => a + s.km))} km', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
                  childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                  children: [for (final s in sem[cles[i]]!) LigneSeance(s, onDeplacer: () => deplacerSeance(context, p, s).then((d) => d != null && mounted ? setState(() {}) : null))],
                ),
              ),
            ),
          ),
      ]),
    );
  }
}

/// Une séance sur une ligne : jour, type, km
class LigneSeance extends StatelessWidget {
  const LigneSeance(this.s, {super.key, this.onDeplacer});
  final Seance s;

  /// Une séance encore à faire se déplace d'un appui
  final VoidCallback? onDeplacer;
  @override
  Widget build(BuildContext context) {
    final (ic, col) = styleSeance(s.type);
    final j = quand(s.date);
    final loupee = s.etat == 'manquee', bouge = onDeplacer != null && s.etat == 'prevue' && s.type != 'course';
    return InkWell(
      onTap: bouge ? onDeplacer : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(children: [
          Icon(s.etat == 'faite' ? Icons.check_circle : ic, color: loupee ? kMuted : col, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(titreSeance(s.type), style: TextStyle(fontWeight: FontWeight.w700, color: loupee ? kMuted : null)),
              Text('${j[0].toUpperCase()}${j.substring(1)}${s.etat == 'faite' ? ' · faite' : loupee ? ' · non faite' : ''}', style: const TextStyle(color: kMuted, fontSize: 13)),
            ]),
          ),
          Text('${_km(s.km)} km', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17, color: loupee ? kMuted : null)),
          if (onDeplacer != null) SizedBox(width: 34, child: bouge ? Align(alignment: Alignment.centerRight, child: Icon(Icons.event_repeat, size: 23, color: kYellow, semanticLabel: 'Déplacer')) : null),
        ]),
      ),
    );
  }
}

/// Premières questions du coach
class CoachQuestions extends StatefulWidget {
  const CoachQuestions({super.key, required this.onFini});
  final VoidCallback onFini;
  @override
  State<CoachQuestions> createState() => _CoachQuestionsState();
}

class _CoachQuestionsState extends State<CoachQuestions> {
  int etape = 0;
  bool course = true;
  String? objectif;
  DateTime? date;
  int semaines = 8;
  int gain = 1; // choix dans niveauxGain
  int? temps; // temps visé à la course (0 : juste finir)

  Future<bool> choisirTemps() async {
    final o = objectifsCourse.firstWhere((o) => o.$1 == objectif);
    final t = await demanderTemps(context, o.$2, o.$3, date!);
    if (t == null || !mounted) return false;
    setState(() => temps = t);
    return true;
  }
  int nb = 3;
  List<int> jours = joursConseilles(3);
  bool occupe = false;

  Niveau get niv => CoachStore.niveau;

  Plan _plan() {
    final auj = jour(DateTime.now());
    final p = Plan(objectif: objectif!, fin: course ? jour(date!) : plusJours(lundi(auj), semaines * 7 - 1), jours: [...jours]..sort(), debut: auj)
      ..bilan = lundi(auj)
      ..gain = objectif == 'vite' && CoachStore.meilleure > 0 ? niveauxGain[gain].$2 * gainRealiste(semaines.toDouble()) : 0
      ..depart = CoachStore.meilleure
      ..gainDepuis = auj;
    if (course) p.viser(temps ?? 0, CoachStore.actuel(p.kmCourse), auj);
    return p;
  }

  double _construire(Plan p) {
    final auj = jour(DateTime.now());
    final dejaCouru = CoachStore.faits.any((f) => jour(f.date) == auj);
    return construire(p, niv, dejaCouru ? plusJours(auj, 1) : auj);
  }

  String get question => switch (etape) {
        0 => 'Salut ! Je suis ton coach. On prépare une course, ou tu veux progresser ?',
        1 => course ? 'Super ! Quelle distance, et à quelle date ?' : 'D\u2019accord ! Quel est ton objectif, et sur combien de temps ?',
        2 => niv.kmSemaine < 1 ? 'Combien de séances par semaine ? Pour débuter, 2 ou 3 c\u2019est très bien.' : 'Combien de séances par semaine, et quels jours ? En ce moment tu cours environ ${niv.kmSemaine.round()} km par semaine.',
        _ => resume(),
      };

  String resume() {
    final p = _plan(), pic = _construire(p);
    final base = niv.plusLongue > 0 ? 'Tu cours environ ${niv.kmSemaine.round()} km par semaine, ta plus longue sortie du mois fait ${km1(niv.plusLongue)} km. ' : 'Je n\u2019ai pas encore de sortie ce mois-ci, donc on démarre tout doucement. ';
    if (delaiSerre(p, pic)) return '${base}Je préfère être honnête : le délai est court pour un ${p.titre.toLowerCase()}. Je monte sans te brusquer, jusqu\u2019à ${_km(pic)} km. Vise surtout de finir, ou choisis une date plus loin.';
    final pret = pretLe(p);
    if (pret != null && joursEntre(pret, p.fin) > 21) return '${base}Bonne nouvelle, on a le temps : si tu suis le programme, tu cours déjà ta distance vers le ${pret.day} ${kMonthsLong[pret.month - 1]}. Ensuite je t\u2019entretiens et on travaille la vitesse jusqu\u2019au jour J.';
    return '${base}On ira jusqu\u2019à une sortie longue de ${_km(pic)} km, et je m\u2019adapterai chaque lundi à ce que tu as vraiment couru.';
  }

  /// Les 7 premiers jours, avant de valider
  Widget apercu() {
    final p = _plan();
    _construire(p);
    final fin = plusJours(jour(DateTime.now()), 7);
    final l = [for (final s in p.seances) if (s.date.isBefore(fin)) s];
    return Glass(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Tes 7 premiers jours : ${_km(l.fold<double>(0, (a, s) => a + s.km))} km', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
        const SizedBox(height: 4),
        for (final s in l) LigneSeance(s),
      ]),
    );
  }

  bool get ok => switch (etape) { 1 => objectif != null && (!course || date != null), 2 => jours.length == nb, _ => true };

  Widget choix(bool on, String e, String t, String d, VoidCallback f) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Material(
          color: on ? kYellow.withValues(alpha: .12) : cardColor(context),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: on ? kYellow : const Color(0x558E9197), width: on ? 2 : 1.2)),
          child: ListTile(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)), leading: Text(e, style: const TextStyle(fontSize: 28)), title: Text(t, style: const TextStyle(fontWeight: FontWeight.w800)), subtitle: Text(d), onTap: () => setState(f)),
        ),
      );

  Future<void> valider() async {
    if (occupe) return;
    setState(() => occupe = true);
    final p = _plan();
    _construire(p);
    p.conseil = 'Ton programme est prêt.';
    CoachStore.messages = [];
    await CoachStore.garder(p);
    widget.onFini();
  }

  @override
  Widget build(BuildContext context) {
    const noms = ['Lun', 'Mar', 'Mer', 'Jeu', 'Ven', 'Sam', 'Dim'];
    return PopScope(
      canPop: etape == 0,
      onPopInvokedWithResult: (fait, _) {
        if (!fait) setState(() => etape--);
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Mon coach', style: TextStyle(fontWeight: FontWeight.w700))),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          LinearProgressIndicator(value: (etape + 1) / 4, color: kYellow, backgroundColor: const Color(0x338E9197), borderRadius: BorderRadius.circular(6), minHeight: 6),
          const SizedBox(height: 14),
          CoachParle(question, content: etape == 3),
          const SizedBox(height: 16),
          if (etape == 0) ...[
            choix(false, '🏁', 'Préparer une course', '5 km, 10 km, semi, marathon… à une date précise', () {
              course = true;
              objectif = null;
              etape = 1;
            }),
            choix(false, '📈', 'Progresser', 'Vitesse, endurance ou garder la forme', () {
              course = false;
              objectif = null;
              etape = 1;
            }),
          ],
          if (etape == 1 && course) ...[
            Wrap(spacing: 8, runSpacing: 4, children: [for (final o in objectifsCourse) ChoiceChip(label: Text(o.$3), selected: objectif == o.$1, onSelected: (_) => setState(() {
              objectif = o.$1;
              temps = null;
            }))]),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: () async {
                final d = await pickDate(context, date ?? plusJours(DateTime.now(), 70));
                if (d != null && mounted) {
                  setState(() {
                    date = d;
                    temps = null;
                  });
                }
              },
              icon: const Icon(Icons.event),
              label: Text(date == null ? 'Choisir la date de la course' : 'Course le ${date!.day} ${kMonthsLong[date!.month - 1]} ${date!.year}'),
            ),
            if (objectif != null && date != null) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(onPressed: choisirTemps, icon: const Icon(Icons.timer), label: Text(temps == null ? 'En combien de temps ?' : temps == 0 ? 'Objectif : juste finir' : 'Objectif : ${ditTemps(temps!)}')),
            ],
          ],
          if (etape == 1 && !course) ...[
            for (final o in objectifsProgres) choix(objectif == o.$1, o.$2, o.$3, o.$4, () => objectif = o.$1),
            const Text('Sur combien de temps ?', style: TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            Wrap(spacing: 8, children: [for (final n in const [4, 8, 12, 16]) ChoiceChip(label: Text('$n semaines'), selected: semaines == n, onSelected: (_) => setState(() => semaines = n))]),
            if (objectif == 'vite') ...[
              const SizedBox(height: 14),
              const Text('Combien veux-tu gagner ?', style: TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              if (CoachStore.meilleure > 0) ...[
                Text('Ta meilleure allure récente : ${fmtPace(CoachStore.meilleure)} /km (sorties d\u2019au moins 3 km)', style: const TextStyle(color: kMuted)),
                const SizedBox(height: 8),
                for (var i = 0; i < niveauxGain.length; i++) ChoixGain(niveauxGain[i], CoachStore.meilleure, semaines.toDouble(), gain == i, () => setState(() => gain = i)),
              ] else
                const Text('Dès ta première sortie de 3 km, je pourrai estimer ton gain.', style: TextStyle(color: kMuted)),
            ],
          ],
          if (etape == 2) ...[
            Wrap(spacing: 8, children: [
              for (var n = 2; n <= 5; n++)
                ChoiceChip(
                    label: Text('$n séances'),
                    selected: nb == n,
                    onSelected: (_) => setState(() {
                          nb = n;
                          jours = joursConseilles(n);
                        })),
            ]),
            const SizedBox(height: 14),
            const Text('Tes jours', style: TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 4, children: [
              for (var j = 1; j <= 7; j++)
                FilterChip(label: Text(noms[j - 1]), selected: jours.contains(j), onSelected: (v) => setState(() => jours = v ? [...jours, j] : [for (final x in jours) if (x != j) x])),
            ]),
            const SizedBox(height: 8),
            Text(jours.length == nb ? 'Un jour de repos entre les séances, c\u2019est l\u2019idéal.' : 'Choisis $nb jours (${jours.length} pour l\u2019instant).', style: const TextStyle(color: kMuted)),
            if (nb >= 4 && niv.kmSemaine < 15) const Padding(padding: EdgeInsets.only(top: 8), child: Text('C\u2019est beaucoup par rapport à ce que tu cours en ce moment : 3 séances suffisent pour bien progresser.', style: TextStyle(color: kOrange, fontWeight: FontWeight.w600))),
          ],
          if (etape == 3) ...[
            apercu(),
            const SizedBox(height: 12),
            const Glass(child: Text('Footing, sortie longue, fractionné, côtes, allure soutenue : je varie les séances et je garde des jours de repos.\n\nSéance loupée ? Je la décale si un jour convient, sinon on passe à la suite.\n\nEn cas de problème de santé, de douleur ou de longue pause, demande l\u2019avis de ton médecin avant de commencer.', style: TextStyle(height: 1.4))),
          ],
          const SizedBox(height: 18),
          if (etape > 0)
            Row(children: [
              TextButton(onPressed: () => setState(() => etape--), child: const Text('Retour')),
              const Spacer(),
              FilledButton(onPressed: !ok || occupe
                      ? null
                      : () async {
                          // le coach demande toujours le chrono visé avant de continuer
                          if (etape == 1 && course && temps == null && !await choisirTemps()) return;
                          if (!mounted) return;
                          etape < 3 ? setState(() => etape++) : valider();
                        }, child: Text(etape < 3 ? 'Suivant' : 'C\u2019est parti !')),
            ]),
        ]),
      ),
    );
  }
}
