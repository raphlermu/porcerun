import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'data.dart';
import 'look.dart';
import 'main.dart';
import 'prefs.dart';
import 'village.dart' show humorBadges;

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
    ...humorBadges(r, km),
  ];
}

Future<List<(String, String, bool)>> myBadges() async {
  final uid = sb.auth.currentUser?.id;
  if (uid == null) return [];
  final rows = await sb.from('activities').select('user_id,km,seconds,created_at,sport,run_id,source').eq('user_id', uid).order('created_at');
  final r = dedupeActs([for (final x in rows) if (x['sport'] != 'marche') x]).reversed.toList();
  return computeBadges(r);
}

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
};

void showBadgeInfo(BuildContext context, (String, String, bool) x) {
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
        Text(badgeInfo[name] ?? '', textAlign: TextAlign.center),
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
  for (var i = 0; i < fresh.length; i++) {
    if (!context.mounted) return;
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Fermer',
      barrierColor: const Color(0xB3000000),
      transitionDuration: const Duration(milliseconds: 250),
      pageBuilder: (c, a1, a2) => BadgePop(emoji: fresh[i].$1, label: badgeName(fresh[i].$2), index: i + 1, total: fresh.length),
    );
  }
}

class BadgePop extends StatefulWidget {
  const BadgePop({super.key, required this.emoji, required this.label, required this.index, required this.total});
  final String emoji, label;
  final int index, total;
  @override
  State<BadgePop> createState() => _BadgePopState();
}

class _BadgePopState extends State<BadgePop> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2000))..forward();

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Material(
        type: MaterialType.transparency,
        child: AnimatedBuilder(
          animation: c,
          builder: (_, __) {
            final t = c.value;
            final pop = Curves.elasticOut.transform((t / 0.55).clamp(0.0, 1.0));
            final wobble = math.sin(t * math.pi * 5) * 0.18 * (1 - t);
            final fade = Curves.easeOut.transform((t / 0.25).clamp(0.0, 1.0));
            return SizedBox(
              width: 320,
              height: 420,
              child: Stack(alignment: Alignment.center, children: [
                CustomPaint(size: const Size(320, 420), painter: _SparkPainter(t, kYellow)),
                Opacity(
                  opacity: fade,
                  child: Container(
                    width: 280,
                    padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
                    decoration: BoxDecoration(color: kAsphalt, borderRadius: BorderRadius.circular(28), boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 30, offset: Offset(0, 12))]),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text(widget.total > 1 ? 'NOUVEAU BADGE ${widget.index}/${widget.total}' : 'NOUVEAU BADGE', style: TextStyle(color: kYellow, fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 1.3)),
                      const SizedBox(height: 14),
                      Transform.rotate(angle: wobble, child: Transform.scale(scale: pop, child: Text(widget.emoji, style: const TextStyle(fontSize: 96, height: 1.1)))),
                      const SizedBox(height: 10),
                      Text(widget.label, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 4),
                      const Text('Bien joué, continue comme ça !', textAlign: TextAlign.center, style: TextStyle(color: Colors.white70)),
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          style: FilledButton.styleFrom(backgroundColor: kYellow, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 13)),
                          onPressed: () => Navigator.pop(context),
                          child: Text(widget.index < widget.total ? 'Suivant' : 'Super !', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                        ),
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
