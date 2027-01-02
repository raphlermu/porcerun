import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/material.dart';
import 'data.dart';
import 'defi.dart';
import 'look.dart';
import 'main.dart';
import 'prefs.dart';
import 'rues.dart';
import 'village.dart' as humor show humorBadges;

/// Tous les badges (emoji, libellé, débloqué ?) calculés à partir de mes sorties
List<(String, String, bool)> computeBadges(List r) {
  final km = r.fold<double>(0, (a, x) => a + ((x['km'] as num?)?.toDouble() ?? 0));
  final best = r.fold<double>(0, (a, x) => ((x['km'] as num?)?.toDouble() ?? 0) > a ? (x['km'] as num).toDouble() : a);
  final early = r.any((x) {
    final end = DateTime.tryParse('${x['created_at']}')?.toLocal();
    if (end == null) return false;
    return end.subtract(Duration(seconds: (x['seconds'] as num?)?.toInt() ?? 0)).hour < 7;
  });
  (String, String, bool) p(String e, String l, num v, num goal, [String unit = '']) => (e, v >= goal ? l : '$l\n${v.floor()}/${goal.toInt()}$unit', v >= goal);
  return [
    ('👟', '1re sortie', r.isNotEmpty),
    p('🔟', '10 sorties', r.length, 10),
    p('🎯', '1er 10 km', best, 10, ' km'),
    p('🏅', 'Semi', best, 21, ' km'),
    p('💯', '100 km', km, 100, ' km'),
    p('🚀', '500 km', km, 500, ' km'),
    ('🌅', 'Lève-tôt', early),
    p('🔥', '50 sorties', r.length, 50),
    if (Prefs.humorBadges.value) ...humor.humorBadges(r, km),
    ...packBadges(r),
    ...moreBadges(r, km, best),
    ...ruesBadges(),
  ];
}

/// Badges des packs « Météo », « Village », « Endurance » et « Social » (calculés sur mes sorties)
List<(String, String, bool)> packBadges(List r) {
  DateTime end(x) => DateTime.parse('${x['created_at']}').toLocal();
  int sec(x) => (x['seconds'] as num?)?.toInt() ?? 0;
  double k(x) => (x['km'] as num?)?.toDouble() ?? 0;
  DateTime start(x) => end(x).subtract(Duration(seconds: sec(x)));
  (String, String, bool) cnt(String e, String l, int n, int goal) => (e, n >= goal ? l : '$l\n${math.min(n, goal)}/$goal', n >= goal);
  final perWeek = <int, int>{};
  for (final x in r) {
    final w = end(x).difference(DateTime(2024, 1, 1)).inDays ~/ 7;
    perWeek[w] = (perWeek[w] ?? 0) + 1;
  }
  final bestWeek = perWeek.values.fold<int>(0, math.max);
  return [
    cnt('☀️', 'Soleil d\u2019été', r.where((x) => [6, 7, 8].contains(end(x).month)).length, 5),
    cnt('🍂', 'Feuilles mortes', r.where((x) => [9, 10, 11].contains(end(x).month)).length, 5),
    cnt('🧊', 'Gel du matin', r.where((x) => [12, 1, 2].contains(end(x).month) && start(x).hour < 8).length, 1),
    cnt('⏱', 'Une heure d\u2019affilée', r.where((x) => sec(x) >= 3600).length, 1),
    cnt('🧱', 'Série de 3', bestWeek, 3),
    cnt('⚡', '10 km en moins d\u20191 h', r.where((x) => k(x) >= 10 && sec(x) <= 3600).length, 1),
    cnt('🤝', 'Première sortie en groupe', mesSortiesVillage(r).length, 1),
    cnt('🏘', 'Habitué du village', mesSortiesVillage(r).length, 10),
  ];
}

/// Badges supplémentaires (distances, durées, vitesses, horaires, calendrier) pour arriver à ~50
List<(String, String, bool)> moreBadges(List r, double km, double best) {
  DateTime end(x) => DateTime.parse('${x['created_at']}').toLocal();
  int sec(x) => (x['seconds'] as num?)?.toInt() ?? 0;
  double k(x) => (x['km'] as num?)?.toDouble() ?? 0;
  DateTime start(x) => end(x).subtract(Duration(seconds: sec(x)));
  (String, String, bool) cnt(String e, String l, int n, int goal) => (e, n >= goal ? l : '$l\n${math.min(n, goal)}/$goal', n >= goal);
  final weeks = <int>{};
  final perDay = <String, int>{};
  final days = <int, Set<int>>{};
  for (final x in r) {
    final d = end(x);
    final w = d.difference(DateTime(2024, 1, 1)).inDays ~/ 7;
    weeks.add(w);
    perDay['${d.year}-${d.month}-${d.day}'] = (perDay['${d.year}-${d.month}-${d.day}'] ?? 0) + 1;
    (days[w] ??= {}).add(d.weekday);
  }
  final ws = weeks.toList()..sort();
  var streak = 0, bestStreak = 0;
  for (var i = 0; i < ws.length; i++) {
    streak = i > 0 && ws[i] == ws[i - 1] + 1 ? streak + 1 : 1;
    bestStreak = math.max(bestStreak, streak);
  }
  final fullWeekend = days.values.any((d) => d.contains(6) && d.contains(7));
  final twice = perDay.values.any((n) => n >= 2);
  return [
    cnt('🥉', '25 km', km.floor(), 25),
    cnt('🥈', '50 km', km.floor(), 50),
    cnt('🛣', '750 km', km.floor(), 750),
    cnt('🏆', '1 000 km', km.floor(), 1000),
    cnt('5️⃣', '5 sorties', r.length, 5),
    cnt('🎉', '25 sorties', r.length, 25),
    cnt('💎', '100 sorties', r.length, 100),
    cnt('🖐', '1er 5 km', best.floor(), 5),
    cnt('🏃', '15 km d\u2019un coup', best.floor(), 15),
    cnt('🏁', 'Marathon', best.floor(), 42),
    cnt('🕰', '30 minutes', r.where((x) => sec(x) >= 1800).length, 1),
    cnt('⌛', 'Deux heures', r.where((x) => sec(x) >= 7200).length, 1),
    cnt('🐇', '5 km en moins de 30 min', r.where((x) => k(x) >= 5 && sec(x) <= 1800).length, 1),
    cnt('🦅', '10 km en moins de 50 min', r.where((x) => k(x) >= 10 && sec(x) <= 3000).length, 1),
    cnt('🌙', 'Nuit blanche', r.where((x) => start(x).hour < 5).length, 1),
    cnt('🍽', 'Pause de midi', r.where((x) => [12, 13].contains(start(x).hour)).length, 3),
    cnt('🌆', 'Après le boulot', r.where((x) => [17, 18, 19].contains(start(x).hour)).length, 5),
    cnt('🎄', 'Run de Noël', r.where((x) => end(x).month == 12 && [24, 25].contains(end(x).day)).length, 1),
    cnt('🎆', 'Bonne année', r.where((x) => (end(x).month == 1 && end(x).day == 1) || (end(x).month == 12 && end(x).day == 31)).length, 1),
    cnt('🌸', 'Air du printemps', r.where((x) => [3, 4, 5].contains(end(x).month)).length, 5),
    ('🍻', 'Week-end complet', fullWeekend),
    ('🔁', 'Double ration', twice),
    cnt('🦾', 'Régularité d\u2019acier', bestStreak, 8),
  ];
}

/// Badges « Rues de Porcelette » : nombre de rues différentes parcourues.
/// Les paliers s'arrêtent au nombre réel de rues du village (aucun badge impossible).
List<(String, String, bool)> ruesBadges() {
  final n = Rues.done, t = Rues.total;
  if (t == 0) return const []; // rues pas encore chargées : on n'affiche pas un faux 0
  (String, String, bool) c(String e, String l, int goal) => (e, n >= goal ? l : '$l\n${math.min(n, goal)}/$goal rues', n >= goal);
  return [
    for (final (e, goal) in const [('🏠', 5), ('🏡', 10), ('🧭', 25), ('🗺', 50)])
      if (goal < t) c(e, '$goal rues', goal),
    c('🌟', 'La moitié des rues', (t / 2).ceil()),
    c('👑', 'Toutes les rues', t),
  ];
}

/// Pack d'un badge (pour les ranger dans la liste complète)
const badgePacks = <String, List<String>>{
  'Météo de Porcelette': ['Édition d\u2019hiver', 'Soleil d\u2019été', 'Feuilles mortes', 'Gel du matin', 'Boulangerie ouverte'],
  'Esprit village': ['Messe du dimanche', 'Fidèle au poste', 'Fusée de Porcelette', 'Régularité suisse', 'Oiseau de nuit'],
  'Reprise & endurance': ['Reprise assumée', 'Mode avion mental', 'Une heure d\u2019affilée', 'Série de 3', '10 km en moins d\u20191 h', 'Pas pressé, mais là', 'Cap des 250 km', 'Mois de folie'],
  'Distances & sorties': ['25 km', '50 km', '750 km', '1 000 km', '5 sorties', '25 sorties', '100 sorties', '1er 5 km', '15 km d\u2019un coup', 'Marathon'],
  'Chrono & horaires': ['30 minutes', 'Deux heures', '5 km en moins de 30 min', '10 km en moins de 50 min', 'Nuit blanche', 'Pause de midi', 'Après le boulot'],
  'Calendrier': ['Run de Noël', 'Bonne année', 'Air du printemps', 'Week-end complet', 'Double ration', 'Régularité d\u2019acier'],
  'Rues de Porcelette': ['5 rues', '10 rues', '25 rues', '50 rues', 'La moitié des rues', 'Toutes les rues'],
  'Social & club': ['Première sortie en groupe', 'Habitué du village'],
};

String packOf(String label) {
  final n = label.split('\n').first;
  if (infoBadgeDefi(n) != null) return 'Tour de France du village';
  for (final e in badgePacks.entries) {
    if (e.value.contains(n)) return e.key;
  }
  return 'Les essentiels';
}

Future<List<(String, String, bool)>> myBadges() async {
  final uid = sb.auth.currentUser?.id;
  if (uid == null) return [];
  final rows = await sb.from('activities').select('user_id,km,seconds,created_at,sport,run_id,source').eq('user_id', uid).order('created_at');
  final r = dedupeActs([for (final x in rows) if (x['sport'] != 'marche') x]).reversed.toList();
  try {
    // jamais bloquant : la fin d'une course ne doit pas attendre le serveur de cartes
    await Rues.refresh().timeout(const Duration(seconds: 6));
  } catch (_) {}
  return [...computeBadges(r), ...await mesBadgesDefi(r)];
}

/// Badges du Tour de France du village (vide si le serveur ne répond pas)
Future<List<(String, String, bool)>> mesBadgesDefi(List r) async {
  final uid = sb.auth.currentUser?.id;
  if (uid == null) return const [];
  try {
    return defiBadges(await chargeDefi().timeout(const Duration(seconds: 8)), uid, r);
  } catch (_) {
    return const [];
  }
}

/// Explication d'un badge, ceux du défi compris
String infoBadge(String nom) => badgeInfo[nom] ?? infoBadgeDefi(nom) ?? '';

/// Condition de chaque badge (affichée quand on le touche)
const badgeInfo = <String, String>{
  '1re sortie': 'Tu as enregistré ta première sortie.',
  '10 sorties': 'Tu as enregistré 10 sorties.',
  '1er 10 km': 'Tu as fait une sortie d\u2019au moins 10 km.',
  'Semi': 'Tu as fait une sortie d\u2019au moins 21 km.',
  '100 km': 'Tu as cumulé 100 km au total.',
  '500 km': 'Tu as cumulé 500 km au total.',
  'Lève-tôt': 'Tu as commencé une sortie avant 7 h du matin.',
  '50 sorties': 'Tu as enregistré 50 sorties.',
  'Boulangerie ouverte': 'Tu as terminé une sortie avant 8 h 30, à l\u2019heure où la boulangerie ouvre.',
  'Reprise assumée': 'Tu as repris après une pause d\u2019au moins 14 jours sans courir.',
  'Régularité suisse': 'Tu as couru au moins une fois par semaine pendant 4 semaines de suite.',
  'Cap des 250 km': 'Tu as cumulé 250 km au total.',
  'Mode avion mental': 'Tu as fait une sortie d\u2019au moins 45 minutes.',
  'Pas pressé, mais là': 'Tu as fait 10 sorties à plus de 7\u2019 par km : l\u2019important, c\u2019est d\u2019y aller.',
  'Fidèle au poste': 'Tu as participé à 3 sorties du village.',
  'Édition d\u2019hiver': 'Tu as fait 5 sorties en décembre, janvier ou février.',
  'Oiseau de nuit': 'Tu as commencé une sortie après 21 h.',
  'Messe du dimanche': 'Tu as terminé 5 sorties un dimanche.',
  'Fusée de Porcelette': 'Tu as fait une sortie d\u2019au moins 5 km à moins de 5\u201930 par km.',
  'Mois de folie': 'Tu as cumulé 100 km sur un même mois.',
  'Soleil d\u2019été': 'Tu as fait 5 sorties en juin, juillet ou août.',
  'Feuilles mortes': 'Tu as fait 5 sorties en septembre, octobre ou novembre.',
  'Gel du matin': 'Tu as commencé une sortie avant 8 h en décembre, janvier ou février.',
  'Une heure d\u2019affilée': 'Tu as couru au moins une heure sans t\u2019arrêter.',
  'Série de 3': 'Tu as fait 3 sorties sur une même semaine.',
  '10 km en moins d\u20191 h': 'Tu as couru 10 km ou plus en moins d\u2019une heure.',
  'Première sortie en groupe': 'Tu as participé à une sortie du village avec les autres.',
  'Habitué du village': 'Tu as participé à 10 sorties du village.',
  '5 rues': 'Tu as parcouru au moins 5 rues différentes de Porcelette (au moins 60 % de la rue, d\u2019après le tracé de tes sorties).',
  '10 rues': 'Tu as parcouru au moins 10 rues différentes de Porcelette (au moins 60 % de la rue, d\u2019après le tracé de tes sorties).',
  '25 rues': 'Tu as parcouru au moins 25 rues différentes de Porcelette (au moins 60 % de la rue, d\u2019après le tracé de tes sorties).',
  '50 rues': 'Tu as parcouru au moins 50 rues différentes de Porcelette (au moins 60 % de la rue, d\u2019après le tracé de tes sorties).',
  'La moitié des rues': 'Tu as parcouru la moitié des rues de Porcelette (au moins 60 % de chaque rue).',
  'Toutes les rues': 'Tu as parcouru toutes les rues de Porcelette.',
  '25 km': 'Tu as cumulé 25 km au total.',
  '50 km': 'Tu as cumulé 50 km au total.',
  '750 km': 'Tu as cumulé 750 km au total.',
  '1 000 km': 'Tu as cumulé 1 000 km au total.',
  '5 sorties': 'Tu as enregistré 5 sorties.',
  '25 sorties': 'Tu as enregistré 25 sorties.',
  '100 sorties': 'Tu as enregistré 100 sorties.',
  '1er 5 km': 'Tu as fait une sortie d\u2019au moins 5 km.',
  '15 km d\u2019un coup': 'Tu as fait une sortie d\u2019au moins 15 km.',
  'Marathon': 'Tu as fait une sortie d\u2019au moins 42 km.',
  '30 minutes': 'Tu as fait une sortie d\u2019au moins 30 minutes.',
  'Deux heures': 'Tu as fait une sortie d\u2019au moins 2 heures.',
  '5 km en moins de 30 min': 'Tu as couru 5 km ou plus en moins de 30 minutes.',
  '10 km en moins de 50 min': 'Tu as couru 10 km ou plus en moins de 50 minutes.',
  'Nuit blanche': 'Tu as commencé une sortie entre minuit et 5 h du matin.',
  'Pause de midi': 'Tu as fait 3 sorties commencées entre 12 h et 14 h.',
  'Après le boulot': 'Tu as fait 5 sorties commencées entre 17 h et 20 h.',
  'Run de Noël': 'Tu as couru le 24 ou le 25 décembre.',
  'Bonne année': 'Tu as couru le 31 décembre ou le 1er janvier.',
  'Air du printemps': 'Tu as fait 5 sorties en mars, avril ou mai.',
  'Week-end complet': 'Tu as couru le samedi et le dimanche d\u2019un même week-end.',
  'Double ration': 'Tu as fait 2 sorties le même jour.',
  'Régularité d\u2019acier': 'Tu as couru au moins une fois par semaine pendant 8 semaines de suite.',
};

void showBadgeInfo(BuildContext context, (String, String, bool) x) {
  if (x.$3) {
    _pop(context, x, 1, 1, revoir: true); // déjà gagné : on rejoue son animation
    return;
  }
  final parts = x.$2.split('\n');
  final name = parts.first;
  final progress = parts.length > 1 ? parts[1] : null;
  showDialog(
    context: context,
    builder: (c) => AlertDialog(
      title: Column(children: [
        Opacity(opacity: x.$3 ? 1 : .4, child: Text(x.$1, style: const TextStyle(fontSize: 56))),
        const SizedBox(height: 6),
        Text(name, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800)),
      ]),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(x.$3 ? '✅ Débloqué' : '🔒 Pas encore débloqué', style: TextStyle(fontWeight: FontWeight.w700, color: x.$3 ? kOrange : kMuted)),
        const SizedBox(height: 8),
        Text(infoBadge(name), textAlign: TextAlign.center),
        if (!x.$3 && progress != null) ...[const SizedBox(height: 8), Text('Progression : $progress', style: const TextStyle(color: kMuted))],
      ]),
      actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
    ),
  );
}

/// Libellé sans la progression (« 2/5 ») ajoutée tant que le badge est verrouillé
String badgeName(String label) => label.split('\n').first;

/// Emojis des badges déjà débloqués (à lire avant d'enregistrer une sortie)
Future<Set<String>?> unlockedBefore() async {
  if (!Prefs.badgePopup.value) return null;
  try {
    return {for (final b in await myBadges()) if (b.$3) b.$1};
  } catch (_) {
    return null;
  }
}

/// Après l'enregistrement : montre une pop-up animée pour chaque nouveau badge
Future<void> showNewBadges(BuildContext context, Set<String>? before) async {
  if (before == null) return;
  List<(String, String, bool)> now;
  try {
    now = await myBadges();
  } catch (_) {
    return;
  }
  final fresh = [for (final b in now) if (b.$3 && !before.contains(b.$1)) b];
  await _marquerVus(now);
  for (var i = 0; i < fresh.length; i++) {
    if (!context.mounted) return;
    await _pop(context, fresh[i], i + 1, fresh.length);
  }
}

Future<void> _pop(BuildContext context, (String, String, bool) b, int index, int total, {bool revoir = false}) => showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Fermer',
      barrierColor: const Color(0xB3000000),
      transitionDuration: const Duration(milliseconds: 250),
      pageBuilder: (c, a1, a2) => BadgePop(emoji: b.$1, label: badgeName(b.$2), index: index, total: total, revoir: revoir),
    );

/// Badges gagnés déjà annoncés sur ce téléphone (null : première fois)
Future<Set<String>?> _marquerVus(List<(String, String, bool)> l) async {
  final p = await SharedPreferences.getInstance();
  final cle = 'badges_vus_${sb.auth.currentUser?.id}';
  final avant = p.getStringList(cle)?.toSet();
  final gagnes = {for (final b in l) if (b.$3) badgeName(b.$2)};
  await p.setStringList(cle, {...?avant, ...gagnes}.toList());
  return avant;
}

bool _fete = false;

/// Fête les badges gagnés autrement qu'en fin de course dans l'appli (montre, « J'y étais aussi », rues…).
/// La première fois, les anciens badges sont seulement notés.
Future<void> feterBadges(BuildContext context, [List<(String, String, bool)>? liste]) async {
  if (_fete) return;
  _fete = true;
  try {
    final l = liste ?? await myBadges();
    final avant = await _marquerVus(l);
    if (!Prefs.badgePopup.value) return;
    // première fois : seuls les badges de rues sont fêtés, ils n'étaient jamais comptés avant
    final fresh = [
      for (final b in l)
        if (b.$3 && (avant == null ? packOf(b.$2) == 'Rues de Porcelette' : !avant.contains(badgeName(b.$2)))) b
    ];
    for (var i = 0; i < fresh.length; i++) {
      if (!context.mounted) return;
      await _pop(context, fresh[i], i + 1, fresh.length);
    }
  } catch (_) {
  } finally {
    _fete = false;
  }
}

class BadgePop extends StatefulWidget {
  const BadgePop({super.key, required this.emoji, required this.label, required this.index, required this.total, this.revoir = false});
  final bool revoir; // animation rejouée depuis la liste des badges
  final String emoji, label;
  final int index, total;
  @override
  State<BadgePop> createState() => _BadgePopState();
}

class _BadgePopState extends State<BadgePop> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2000))..forward();
  Timer? auto;
  bool touched = false;

  @override
  void initState() {
    super.initState();
    if (Prefs.haptics.value) HapticFeedback.mediumImpact();
    if (Prefs.sound.value) SystemSound.play(SystemSoundType.alert);
    // une seule pop-up : elle se ferme seule au bout de ~3 s (les suivantes passent à la file)
    if (widget.total == 1 && !widget.revoir) {
      auto = Timer(const Duration(milliseconds: 3500), () {
        if (mounted && !touched) Navigator.of(context).maybePop();
      });
    }
  }

  @override
  void dispose() {
    auto?.cancel();
    c.dispose();
    super.dispose();
  }

  /// Mini-badges qui s'envolent autour de la carte
  Widget _volant(int i, double t) {
    final d = ((t - 0.1 - i * 0.03) / 0.6).clamp(0.0, 1.0);
    final a = i * 2 * math.pi / 10 - math.pi / 2;
    final r = 60 + 150 * Curves.easeOutCubic.transform(d);
    return Transform.translate(
      offset: Offset(math.cos(a) * r, math.sin(a) * r * 1.15 + 50 * d * d),
      child: Opacity(opacity: d == 0 ? 0 : 1 - d, child: Transform.rotate(angle: d * (i.isEven ? 2 : -2), child: Text(widget.emoji, style: TextStyle(fontSize: 18 + (i % 3) * 6)))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final calm = MediaQuery.of(context).disableAnimations; // « Réduire les animations » du téléphone
    return Center(
      child: Material(
        type: MaterialType.transparency,
        child: AnimatedBuilder(
          animation: c,
          builder: (_, __) {
            final t = calm ? 1.0 : c.value;
            final pop = calm ? 1.0 : Curves.elasticOut.transform((t / 0.55).clamp(0.0, 1.0));
            final wobble = calm ? 0.0 : math.sin(t * math.pi * 5) * 0.18 * (1 - t);
            // chaque pack a son arrivée : le badge tombe, traverse, tourne, monte…
            final reste = calm ? 0.0 : 1 - Curves.easeOutBack.transform((t / 0.5).clamp(0.0, 1.0));
            final duDefi = infoBadgeDefi(widget.label) != null, arrivee = arriveeBadgeDefi(widget.label);
            final (depart, tour) = duDefi ? (arrivee.$1, arrivee.$2) : switch (packOf(widget.label)) {
              'Météo de Porcelette' => (const Offset(0, -230), 0.0),
              'Distances & sorties' => (const Offset(-260, 0), 0.0),
              'Reprise & endurance' => (const Offset(0, 230), 0.0),
              'Chrono & horaires' => (Offset.zero, 2 * math.pi),
              'Calendrier' => (const Offset(160, -160), math.pi),
              'Rues de Porcelette' => (const Offset(260, 0), 0.0),
              'Esprit village' => (Offset.zero, -2 * math.pi),
              'Social & club' => (const Offset(-160, 160), -math.pi),
              _ => (Offset.zero, 0.0),
            };
            final fade = Curves.easeOut.transform((t / 0.25).clamp(0.0, 1.0));
            return SizedBox(
              width: 320,
              height: 420,
              child: Stack(alignment: Alignment.center, children: [
                if (Prefs.confetti.value && !calm) CustomPaint(size: const Size(320, 420), painter: _SparkPainter(t, kYellow)),
                if (Prefs.confetti.value && !calm)
                  for (var i = 0; i < 10; i++) _volant(i, t),
                Opacity(
                  opacity: fade,
                  child: Container(
                    width: 280,
                    padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
                    decoration: BoxDecoration(color: kAsphalt, borderRadius: BorderRadius.circular(28), boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 30, offset: Offset(0, 12))]),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text(widget.revoir ? 'BADGE DÉBLOQUÉ' : widget.total > 1 ? 'NOUVEAU BADGE ${widget.index}/${widget.total}' : 'NOUVEAU BADGE', style: TextStyle(color: kYellow, fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 1.3)),
                      const SizedBox(height: 14),
                      Transform.translate(offset: depart * reste, child: Transform.rotate(angle: wobble + tour * reste, child: Transform.scale(scale: duDefi ? 1 + (arrivee.$3 - 1) * reste : pop, child: Text(widget.emoji, style: const TextStyle(fontSize: 96, height: 1.1))))),
                      const SizedBox(height: 10),
                      Text(widget.label, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 4),
                      Text(widget.revoir ? infoBadge(widget.label) : 'Bien joué, continue comme ça !', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          style: FilledButton.styleFrom(backgroundColor: kYellow, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 13)),
                          onPressed: () => Navigator.pop(context),
                          child: Text(widget.index < widget.total ? 'Suivant' : 'Super !', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                        ),
                      ),
                      TextButton(
                        onPressed: () {
                          touched = true;
                          Share.share('J\u2019ai débloqué le badge « ${widget.label} » ${widget.emoji} sur Porce\u2019run !');
                        },
                        child: const Text('Partager', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w700)),
                      ),
                    ]),
                  ),
                ),
              ]),
            );
          },
        ),
      ),
    );
  }
}

/// Petites étincelles qui jaillissent derrière le badge
class _SparkPainter extends CustomPainter {
  _SparkPainter(this.t, this.accent);
  final double t;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = Offset(size.width / 2, size.height / 2 - 20);
    final cols = [accent, const Color(0xFFFFD34D), const Color(0xFF5AB0FF), const Color(0xFF7BD66B), const Color(0xFFFF8AD0)];
    final k = Curves.easeOutCubic.transform(t.clamp(0.0, 1.0));
    for (var i = 0; i < 28; i++) {
      final a = i * 2 * math.pi / 28 + (i % 3) * 0.2;
      final r = 90 + (i % 4) * 22 + 130 * k;
      final p = centre + Offset(math.cos(a) * r, math.sin(a) * r * 0.9 + 40 * t * t);
      final op = (1 - t).clamp(0.0, 1.0);
      canvas.drawCircle(p, 2 + (i % 3) * 1.6, Paint()..color = cols[i % cols.length].withValues(alpha: op));
    }
  }

  @override
  bool shouldRepaint(covariant _SparkPainter old) => old.t != t;
}
