import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'data.dart';
import 'look.dart';
import 'main.dart';
import 'social.dart';
import 'gpx.dart';

/// Fil du village : qui court maintenant, classement du mois, dernières sorties avec « Bravo »
class FeedPage extends StatefulWidget {
  const FeedPage({super.key});
  @override
  State<FeedPage> createState() => _FeedPageState();
}

class _FeedPageState extends State<FeedPage> {
  List<Map<String, dynamic>> acts = [], month = [], live = [];
  List<String> news = [];
  Map<String, Set<String>> kudos = {};
  bool loading = true;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final now = DateTime.now();
      final since = now.subtract(const Duration(days: 14)).toUtc().toIso8601String();
      final m0 = DateTime(now.year, now.month).toUtc().toIso8601String();
      final a0 = await sb.from('activities').select('id,user_id,km,seconds,created_at,sport,source,trace').gte('created_at', since).order('created_at', ascending: false).limit(120);
      final a = dedupeActs(a0).take(40).toList();
      final b = dedupeActs(await sb.from('activities').select('user_id,km,created_at,sport,source').gte('created_at', m0));
      final l = await sb.from('live_positions').select('user_id,updated_at');
      Map<String, Set<String>> k = {};
      try {
        final ks = await sb.from('kudos').select('activity_id,user_id');
        for (final r in ks) {
          k.putIfAbsent('${r['activity_id']}', () => {}).add('${r['user_id']}');
        }
      } catch (_) {}
      final tot = <String, double>{};
      for (final r in b) {
        if (r['sport'] == 'marche') continue;
        tot['${r['user_id']}'] = (tot['${r['user_id']}'] ?? 0) + ((r['km'] as num?)?.toDouble() ?? 0);
      }
      // Résumé : exploits des 7 derniers jours
      final hist = dedupeActs(await sb.from('activities').select('user_id,km,created_at,sport,source').limit(3000)).reversed.toList();
      final recent = now.subtract(const Duration(days: 7));
      final cnt = <String, int>{}, sum = <String, double>{}, best = <String, double>{};
      final nw = <String>[];
      for (final r in hist) {
        if (r['sport'] == 'marche') continue;
        final u = '${r['user_id']}', k = (r['km'] as num?)?.toDouble() ?? 0;
        final d = DateTime.tryParse('${r['created_at']}')?.toLocal();
        final name = people[u]?.prenom;
        final fresh = d != null && d.isAfter(recent) && name != null;
        final c = (cnt[u] ?? 0) + 1, t0 = sum[u] ?? 0, t = t0 + k, b0 = best[u] ?? 0;
        if (fresh) {
          if (c == 1) nw.add('🎉 Bienvenue à $name pour sa première sortie (${km1(k)} km) !');
          if (k >= 10 && b0 < 10) nw.add('👏 Bravo $name, ses 10 premiers kilomètres !');
          if (k >= 21 && b0 < 21) nw.add('🏅 $name a couru son premier semi (${km1(k)} km) !');
          for (final m in [50, 100, 250, 500, 1000]) {
            if (t0 < m && t >= m) nw.add('💯 $name vient de passer les $m km au total !');
          }
          if (c == 10 || c == 50 || c == 100) nw.add('🔥 $name en est à $c sorties !');
          if (c > 3 && k > b0 && k >= 5 && !(k >= 10 && b0 < 10)) nw.add('🚀 Record perso pour $name : ${km1(k)} km !');
        }
        cnt[u] = c;
        sum[u] = t;
        if (k > b0) best[u] = k;
      }
      final lim = now.subtract(const Duration(minutes: 3));
      if (!mounted) return;
      setState(() {
        acts = [for (final r in a) if (r['sport'] != 'marche' && ((r['km'] as num?) ?? 0) >= 1) Map<String, dynamic>.from(r)];
        month = [for (final e in tot.entries) {'id': e.key, 'km': e.value}]..sort((x, y) => (y['km'] as double).compareTo(x['km'] as double));
        live = [for (final r in l) if (r['user_id'] != me?.id && (DateTime.tryParse('${r['updated_at']}')?.toLocal().isAfter(lim) ?? false)) Map<String, dynamic>.from(r)];
        kudos = k;
        news = nw.reversed.take(8).toList();
        if (month.isNotEmpty && people[month.first['id']] != null) {
          news.insert(0, '🥇 ${people[month.first['id']]!.prenom} est en tête ce mois-ci avec ${km1(month.first['km'] as double)} km');
        }
        loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> bravo(String id) async {
    final mine = kudos[id]?.contains(me?.id) ?? false;
    setState(() => mine ? kudos[id]?.remove(me?.id) : kudos.putIfAbsent(id, () => {}).add(me!.id));
    try {
      if (mine) {
        await sb.from('kudos').delete().eq('activity_id', id).eq('user_id', me!.id);
      } else {
        await sb.from('kudos').insert({'activity_id': id});
      }
    } catch (_) {}
  }

  Widget title(IconData i, String t) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 8),
        child: Row(children: [Icon(i, color: kYellow), const SizedBox(width: 8), Text(t, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800))]),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Fil du village', style: TextStyle(fontWeight: FontWeight.w700))),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: load,
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 30), children: [
                if (news.isNotEmpty) ...[
                  title(Icons.campaign, 'Les nouvelles du village'),
                  Glass(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      for (final n in news) Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: Text(n, style: const TextStyle(fontSize: 15, height: 1.3))),
                    ]),
                  ),
                ],
                if (live.isNotEmpty) ...[
                  title(Icons.directions_run, 'En course maintenant'),
                  for (final r in live)
                    if (people['${r['user_id']}'] != null)
                      Glass(
                        child: Row(children: [
                          Avatar(people['${r['user_id']}']!, size: 40),
                          const SizedBox(width: 10),
                          Expanded(child: Text('${people['${r['user_id']}']!.prenom} court en ce moment 🔴', style: const TextStyle(fontWeight: FontWeight.w700))),
                          FilledButton(style: FilledButton.styleFrom(backgroundColor: kYellow), onPressed: () => encourage(context, people['${r['user_id']}']!), child: const Text('Encourager')),
                        ]),
                      ),
                ],
                title(Icons.emoji_events, 'Classement du mois'),
                if (month.isEmpty) const Text('Pas encore de km ce mois-ci.', style: TextStyle(color: kMuted)),
                for (var i = 0; i < month.length && i < 10; i++)
                  if (people[month[i]['id']] != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(children: [
                        SizedBox(width: 34, child: Text(i < 3 ? ['🥇', '🥈', '🥉'][i] : '${i + 1}.', style: const TextStyle(fontSize: 20))),
                        Avatar(people[month[i]['id']]!, size: 32),
                        const SizedBox(width: 10),
                        Expanded(child: GestureDetector(onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => MemberPage(p: people[month[i]['id']]!))), child: Text(people[month[i]['id']]!.full, style: TextStyle(fontWeight: month[i]['id'] == me?.id ? FontWeight.w800 : FontWeight.w500)))),
                        Text('${km1(month[i]['km'] as double)} km', style: const TextStyle(fontWeight: FontWeight.w800)),
                      ]),
                    ),
                title(Icons.dynamic_feed, 'Dernières sorties'),
                if (acts.isEmpty) const Text('Aucune sortie ces 14 derniers jours.', style: TextStyle(color: kMuted)),
                for (final a in acts)
                  if (people['${a['user_id']}'] != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: ActivityCard(a: a, kudos: kudos['${a['id']}']?.length ?? 0, liked: kudos['${a['id']}']?.contains(me?.id) ?? false, onBravo: () => bravo('${a['id']}')),
                    ),
              ]),
            ),
    );
  }
}

String ago(DateTime d) {
  final m = DateTime.now().difference(d).inMinutes;
  if (m < 60) return 'il y a $m min';
  if (m < 1440) return 'il y a ${m ~/ 60} h';
  return 'il y a ${m ~/ 1440} j';
}

/// Encourager un coureur en pleine course : il l'entend dans ses écouteurs
Future<void> encourage(BuildContext context, Profile p) async {
  final ctrl = TextEditingController();
  final t = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (c) => Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(c).viewInsets.bottom + 16),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Encourager ${p.prenom}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        const Text('Il l’entendra en courant 🎧', style: TextStyle(color: kMuted)),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final s in ['Allez ${p.prenom} ! 💪', 'Lâche rien !', 'Tu gères 🔥', 'Plus que quelques km !'])
            ActionChip(label: Text(s), onPressed: () => Navigator.pop(c, s)),
        ]),
        const SizedBox(height: 10),
        TextField(controller: ctrl, decoration: const InputDecoration(hintText: 'Ou écris ton message…'), onSubmitted: (v) => Navigator.pop(c, v)),
        const SizedBox(height: 10),
        SizedBox(width: double.infinity, child: FilledButton(onPressed: () => Navigator.pop(c, ctrl.text), child: const Text('Envoyer'))),
      ]),
    ),
  );
  if (t == null || t.trim().isEmpty) return;
  try {
    await sb.from('messages').insert({'from_id': me!.id, 'to_id': p.id, 'body': '📣 ${t.trim()}'});
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Encouragement envoyé à ${p.prenom} 🎉')));
  } catch (_) {}
}

/// Badges calculés à partir de mes sorties
class BadgesRow extends StatefulWidget {
  const BadgesRow({super.key});
  @override
  State<BadgesRow> createState() => _BadgesRowState();
}

class _BadgesRowState extends State<BadgesRow> {
  List<(String, String, bool)> b = [];

  @override
  void initState() {
    super.initState();
    final uid = sb.auth.currentUser?.id;
    if (uid == null) return;
    sb.from('activities').select('km,seconds,created_at,sport').eq('user_id', uid).then((rows) {
      final r = [for (final x in rows) if (x['sport'] != 'marche') x];
      final km = r.fold<double>(0, (a, x) => a + ((x['km'] as num?)?.toDouble() ?? 0));
      final best = r.fold<double>(0, (a, x) => ((x['km'] as num?)?.toDouble() ?? 0) > a ? (x['km'] as num).toDouble() : a);
      final early = r.any((x) {
        final end = DateTime.tryParse('${x['created_at']}')?.toLocal();
        if (end == null) return false;
        return end.subtract(Duration(seconds: (x['seconds'] as num?)?.toInt() ?? 0)).hour < 7;
      });
      if (!mounted) return;
      setState(() => b = [
            ('👟', '1re sortie', r.isNotEmpty),
            ('🔟', '10 sorties', r.length >= 10),
            ('🎯', '1er 10 km', best >= 10),
            ('🏅', 'Semi', best >= 21),
            ('💯', '100 km', km >= 100),
            ('🚀', '500 km', km >= 500),
            ('🌅', 'Lève-tôt', early),
            ('🔥', '50 sorties', r.length >= 50),
          ]);
    }).catchError((_) {});
  }

  @override
  Widget build(BuildContext context) => b.isEmpty
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Glass(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('🏅 Mes badges', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              const SizedBox(height: 10),
              Wrap(spacing: 10, runSpacing: 10, children: [
                for (final x in b)
                  Opacity(
                    opacity: x.$3 ? 1 : .3,
                    child: SizedBox(width: 70, child: Column(children: [Text(x.$1, style: const TextStyle(fontSize: 30)), Text(x.$2, textAlign: TextAlign.center, style: const TextStyle(fontSize: 11))])),
                  ),
              ]),
            ]),
          ),
        );
}


/// Détail d'une sortie : tracé, allure, km par km, cardio, dénivelé
class ActivityPage extends StatefulWidget {
  const ActivityPage({super.key, required this.id});
  final String id;
  @override
  State<ActivityPage> createState() => _ActivityPageState();
}

class _ActivityPageState extends State<ActivityPage> {
  Map<String, dynamic>? a;

  @override
  void initState() {
    super.initState();
    sb.from('activities').select().eq('id', widget.id).maybeSingle().then((r) {
      if (mounted) setState(() => a = r == null ? {} : Map<String, dynamic>.from(r));
    }).catchError((_) {
      if (mounted) setState(() => a = {});
    });
  }

  Widget stat(String v, String l) => Expanded(
        child: Column(children: [
          Text(v, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
          Text(l, style: const TextStyle(color: kMuted, fontSize: 12)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final x = a;
    if (x == null) return Scaffold(appBar: AppBar(), body: const Center(child: CircularProgressIndicator()));
    if (x.isEmpty) return Scaffold(appBar: AppBar(), body: const Center(child: Text('Sortie introuvable')));
    final p = people['${x['user_id']}'];
    final km = (x['km'] as num?)?.toDouble() ?? 0, sec = (x['seconds'] as num?)?.toInt() ?? 0;
    final trace = [for (final q in (x['trace'] as List? ?? [])) Pt(((q as List)[0] as num).toDouble(), (q[1] as num).toDouble())];
    final splits = [for (final v in (x['splits'] as List? ?? [])) (v as num).toInt()];
    final d = DateTime.tryParse('${x['created_at']}')?.toLocal();
    final src = x['source'] == null ? 'Porce\u2019run' : (x['source'] == 'sante' ? 'Apple Santé' : 'Health Connect');
    final maxS = splits.isEmpty ? 1 : splits.reduce((a, b) => a > b ? a : b);
    return Scaffold(
      appBar: AppBar(title: Text(p == null ? 'Sortie' : 'Sortie de ${p.prenom}', style: const TextStyle(fontWeight: FontWeight.w700))),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 30), children: [
        Row(children: [
          if (p != null) Avatar(p, size: 44),
          const SizedBox(width: 10),
          Expanded(child: Text('${p?.full ?? ''}\n${d == null ? '' : '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')} à ${d.hour}h${d.minute.toString().padLeft(2, '0')}'} · $src', style: const TextStyle(fontWeight: FontWeight.w600))),
        ]),
        const SizedBox(height: 12),
        if (trace.length > 1) ClipRRect(borderRadius: BorderRadius.circular(18), child: AnimTrace(trace: trace, height: 260)),
        if (trace.length <= 1)
          const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('Pas de tracé GPS pour cette sortie.', style: TextStyle(color: kMuted))),
        const SizedBox(height: 14),
        Glass(
          child: Column(children: [
            Row(children: [stat(km1(km), 'km'), stat(fmtTime(sec), 'temps'), stat(km > 0 ? fmtPace(sec / km) : '—', 'allure /km')]),
            const SizedBox(height: 14),
            Row(children: [
              stat(x['bpm'] == null ? '—' : '${x['bpm']}', 'cardio moy.'),
              stat(x['bpm_max'] == null ? '—' : '${x['bpm_max']}', 'cardio max'),
              stat(x['elev'] == null ? '—' : '${x['elev']} m', 'dénivelé +'),
            ]),
          ]),
        ),
        if (splits.isNotEmpty) ...[
          const SizedBox(height: 16),
          const Text('Kilomètre par kilomètre', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          for (var i = 0; i < splits.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(children: [
                SizedBox(width: 44, child: Text('km ${i + 1}', style: const TextStyle(fontWeight: FontWeight.w600))),
                Expanded(
                  child: LayoutBuilder(builder: (_, c) => Align(
                        alignment: Alignment.centerLeft,
                        child: Container(height: 18, width: c.maxWidth * (splits[i] / maxS).clamp(.15, 1.0), decoration: BoxDecoration(color: kYellow, borderRadius: BorderRadius.circular(6))),
                      )),
                ),
                SizedBox(width: 60, child: Text(fmtPace(splits[i].toDouble()), textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w700))),
              ]),
            ),
        ],
      ]),
    );
  }
}


String runTitle(DateTime start) {
  final h = start.hour;
  if (h < 11) return 'Course à pied le matin';
  if (h < 14) return 'Course à pied le midi';
  if (h < 18) return 'Course à pied dans l\u2019après-midi';
  return 'Course à pied en soirée';
}

/// Carte d'une sortie façon Strava : coureur, titre, carte, distance / allure / temps, bravo
class ActivityCard extends StatelessWidget {
  const ActivityCard({super.key, required this.a, this.kudos = 0, this.liked = false, this.onBravo});
  final Map<String, dynamic> a;
  final int kudos;
  final bool liked;
  final VoidCallback? onBravo;

  Widget stat(String l, String v) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(l, style: const TextStyle(color: kMuted, fontSize: 12)),
          Text(v, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final p = people['${a['user_id']}'];
    final km = (a['km'] as num?)?.toDouble() ?? 0, sec = (a['seconds'] as num?)?.toInt() ?? 0;
    final end = DateTime.parse('${a['created_at']}').toLocal();
    final start = end.subtract(Duration(seconds: sec));
    final trace = [for (final q in (a['trace'] as List? ?? [])) Pt(((q as List)[0] as num).toDouble(), (q[1] as num).toDouble())];
    final src = a['source'] == null ? 'Porce\u2019run' : (a['source'] == 'sante' ? 'Apple Santé' : 'Health Connect');
    return GestureDetector(
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ActivityPage(id: '${a['id']}'))),
      child: Glass(
        padding: EdgeInsets.zero,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
            child: Row(children: [
              if (p != null) Avatar(p, size: 40),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(p?.full ?? '', style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text('${ago(end)} · $src', style: const TextStyle(color: kMuted, fontSize: 12)),
                ]),
              ),
            ]),
          ),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 14), child: Text(runTitle(start), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800))),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(children: [stat('Distance', '${km1(km)} km'), stat('Allure', km > 0 ? '${fmtPace(sec / km)} /km' : '—'), stat('Temps', fmtTime(sec))]),
          ),
          const SizedBox(height: 10),
          if (trace.length > 1) IgnorePointer(child: RouteMap(points: trace, height: 180)),
          Row(children: [
            const SizedBox(width: 6),
            TextButton.icon(
              onPressed: a['user_id'] == me?.id ? null : onBravo,
              icon: Text('👏', style: TextStyle(fontSize: 20, color: liked ? null : Colors.black.withValues(alpha: .35))),
              label: Text(kudos == 0 ? 'Bravo' : '$kudos', style: TextStyle(color: liked ? kYellow : kMuted, fontWeight: FontWeight.w700)),
            ),
            const Spacer(),
            const Padding(padding: EdgeInsets.only(right: 14), child: Icon(Icons.chevron_right, color: kMuted)),
          ]),
        ]),
      ),
    );
  }
}


/// Tracé qui se dessine (touche la carte pour rejouer)
class AnimTrace extends StatefulWidget {
  const AnimTrace({super.key, required this.trace, this.height = 260});
  final List<Pt> trace;
  final double height;
  @override
  State<AnimTrace> createState() => _AnimTraceState();
}

class _AnimTraceState extends State<AnimTrace> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(seconds: 5))..forward();
  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(children: [
        AnimatedBuilder(
          animation: c,
          builder: (_, __) {
            final n = (Curves.easeInOut.transform(c.value) * (widget.trace.length - 1)).round() + 1;
            final t = widget.trace.sublist(0, n.clamp(1, widget.trace.length));
            return RouteMap(points: widget.trace, trail: t, me: c.isAnimating ? t.last : null, height: widget.height);
          },
        ),
        Positioned(
          right: 10,
          bottom: 10,
          child: Material(
            color: Colors.black54,
            shape: const CircleBorder(),
            child: IconButton(icon: const Icon(Icons.replay, color: Colors.white), onPressed: () => c.forward(from: 0)),
          ),
        ),
      ]);
}
