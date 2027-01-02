import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'data.dart';
import 'look.dart';
import 'posts.dart';
import 'sondages.dart';
import 'vocal.dart';
import 'main.dart';
import 'map.dart';
import 'cockpit.dart';
import 'prefs.dart';
import 'social.dart';
import 'gpx.dart';
import 'badges.dart';
import 'rues.dart';
import 'guard.dart';
import 'privacy.dart';
import 'securite.dart';
import 'relief.dart';
import 'sante.dart' show santeOublier;
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';

/// Fil du village : qui court maintenant, classement du mois, dernières sorties avec « Bravo »
class FeedPage extends StatefulWidget {
  const FeedPage({super.key, this.inTab = false});
  final bool inTab;
  @override
  State<FeedPage> createState() => _FeedPageState();
}

class _FeedPageState extends State<FeedPage> {
  List<Map<String, dynamic>> acts = [], month = [], live = [];
  List<String> news = [];
  Map<String, dynamic>? annonce;
  List<Post> posts = [];
  List<Sondage> sondages = [];
  bool tousPosts = false;
  Map<String, Set<String>> kudos = {};
  Map<String, List<Map<String, dynamic>>> coms = {};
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
      final a0 = await sb.from('activities').select().gte('created_at', since).order('created_at', ascending: false).limit(120);
      final a = dedupeActs(a0).where((r) => (r['private'] != true || r['user_id'] == me?.id) && !bloques.contains('${r['user_id']}')).take(40).toList();
      final b = dedupeActs(await sb.from('activities').select('user_id,km,created_at,sport,source').gte('created_at', m0));
      final l = await loadEnCourse();
      Map<String, Set<String>> k = {};
      try {
        final ks = await sb.from('kudos').select('activity_id,user_id');
        for (final r in ks) {
          k.putIfAbsent('${r['activity_id']}', () => {}).add('${r['user_id']}');
        }
      } catch (_) {}
      final cm = <String, List<Map<String, dynamic>>>{};
      try {
        for (final r in await sb.from('comments').select('activity_id,user_id,body,created_at').order('created_at')) {
          cm.putIfAbsent('${r['activity_id']}', () => []).add(r);
        }
      } catch (_) {}
      coms = cm;
      try {
        final an = await sb.from('announcements').select().gte('created_at', now.subtract(const Duration(hours: 24)).toUtc().toIso8601String()).order('created_at', ascending: false).limit(1);
        // un sondage s'affiche lui-même plus bas : pas deux fois
        annonce = an.isEmpty || '${an.first['title']}'.startsWith('📊') ? null : Map<String, dynamic>.from(an.first);
      } catch (_) {}
      try {
        sondages = await chargeSondages();
      } catch (_) {}
      try {
        posts = await loadPosts();
      } catch (_) {} // pas encore activé sur le serveur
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
      if (!mounted) return;
      setState(() {
        acts = [for (final r in a) if (r['sport'] != 'marche' && ((r['km'] as num?) ?? 0) >= 1) Map<String, dynamic>.from(r)];
        month = [for (final e in tot.entries) {'id': e.key, 'km': e.value}]..sort((x, y) => (y['km'] as double).compareTo(x['km'] as double));
        live = [for (final p in l) {'user_id': p.id}];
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

  /// Admin : retire l'annonce affichée, et les plus anciennes pour qu'elles ne reviennent pas
  Future<void> enleverAnnonce() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Enlever cette annonce ?'),
        content: const Text('Elle disparaît des Actus pour tout le monde.'),
        actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')), FilledButton(style: FilledButton.styleFrom(backgroundColor: kOrange), onPressed: () => Navigator.pop(c, true), child: const Text('Enlever'))],
      ),
    );
    if (ok != true || annonce == null) return;
    try {
      final r = await sb.from('announcements').delete().lte('created_at', '${annonce!['created_at']}').select('created_at');
      if (r.isEmpty) throw Exception();
      if (mounted) setState(() => annonce = null);
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Impossible d\u2019enlever l\u2019annonce pour le moment.')));
    }
  }

  Future<void> publier() async {
    final ok = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => const NewPostPage()));
    if (ok == true) load();
  }

  Widget title(IconData i, String t) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 8),
        child: Row(children: [Icon(i, color: kYellow), const SizedBox(width: 8), Text(t, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800))]),
      );

  String q = '';
  int montrees = 8;

  Future<void> choisirPublication() async {
    final c = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(tileColor: Colors.transparent, leading: Icon(Icons.add_a_photo, color: kYellow, size: 28), title: const Text('Une photo, une vidéo, un mot', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17)), onTap: () => Navigator.pop(c, 0)),
          ListTile(tileColor: Colors.transparent, leading: Icon(Icons.directions_run, color: kYellow, size: 28), title: const Text('Une de mes sorties', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17)), subtitle: const Text('Avec le tracé et le temps'), onTap: () => Navigator.pop(c, 1)),
          const Divider(height: 12),
          ListTile(tileColor: Colors.transparent, leading: Icon(Icons.event_available, color: kYellow, size: 28), title: const Text('Proposer une sortie', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17)), subtitle: const Text('Courir à plusieurs'), onTap: () => Navigator.pop(c, 2)),
          ListTile(tileColor: Colors.transparent, leading: Icon(Icons.celebration, color: kYellow, size: 28), title: const Text('Créer un événement', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17)), subtitle: const Text('Nocturne, sortie à thème…'), onTap: () => Navigator.pop(c, 3)),
          ListTile(tileColor: Colors.transparent, leading: Icon(Icons.how_to_vote, color: kYellow, size: 28), title: const Text('Faire un sondage', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17)), subtitle: const Text('Samedi ou dimanche ? Tout le monde vote'), onTap: () => Navigator.pop(c, 4)),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (!mounted || c == null) return;
    if (c == 0) return publier();
    if (c == 4) {
      if (await creerSondage(context)) load();
      return;
    }
    if (c >= 2) {
      if (await ouvreProposition(context, c == 3) && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(c == 3 ? 'Événement publié ✅ Il est sur l\u2019accueil.' : 'Sortie publiée ✅ Elle est sur l\u2019accueil.')));
      }
      return;
    }
    await sharePost(context);
    load();
  }

  /// Nouvelle présentation : classement en haut, puis sorties et publications mélangées par date
  Widget neuf(BuildContext context) {
    bool ok(String id, String texte) => q.isEmpty || '${people[id]?.full ?? ''} $texte'.toLowerCase().contains(q);
    final fil = <(DateTime, Widget)>[
      for (final x in sondages)
        if ((!x.ouvert || q.isNotEmpty) && ok(x.userId, x.question)) (x.at, SondageCarte(x, key: ValueKey(x.id), onChange: load)),
      for (final p in posts)
        if (ok(p.userId, '${p.titre} ${p.body}')) (p.at, PostCard(key: ValueKey(p.id), p: p, onDeleted: load)),
      for (final a in acts)
        if (people['${a['user_id']}'] != null && ok('${a['user_id']}', '${a['note'] ?? ''}'))
          (
            DateTime.parse('${a['created_at']}').toLocal(),
            ActivityCard(key: ValueKey(a['id']), a: a, comments: coms['${a['id']}'] ?? const [], onBack: load, kudos: kudos['${a['id']}']?.length ?? 0, liked: kudos['${a['id']}']?.contains(me?.id) ?? false, onBravo: () => bravo('${a['id']}')),
          ),
    ]..sort((a, b) => b.$1.compareTo(a.$1));
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
        child: Row(children: [
          const Expanded(child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text('Actus · Porcelette', maxLines: 1, style: TextStyle(fontSize: 27, fontWeight: FontWeight.w800)))),
          if (me?.admin == true) IconButton(tooltip: 'Message à tout le monde', icon: Icon(Icons.campaign_outlined, color: kYellow, size: 28), onPressed: () => broadcast(context).then((_) => load())),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: Row(children: [
          Expanded(
            child: TextField(
              onChanged: (t) => setState(() => q = t.trim().toLowerCase()),
              decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: 'Rechercher', isDense: true, contentPadding: const EdgeInsets.symmetric(vertical: 12), border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none)),
            ),
          ),
          const SizedBox(width: 10),
          FilledButton.icon(style: FilledButton.styleFrom(backgroundColor: kYellow, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13)), onPressed: choisirPublication, icon: const Icon(Icons.add, size: 20), label: const Text('Publier', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15))),
        ]),
      ),
      Expanded(
        child: loading
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: load,
                child: ListView(padding: EdgeInsets.fromLTRB(16, 4, 16, 30 + MediaQuery.paddingOf(context).bottom), children: [
                  if (q.isEmpty) ...[
                if (annonce != null)
                  Container(
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(color: kYellow, borderRadius: BorderRadius.circular(18)),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text('📣', style: TextStyle(fontSize: 26)),
                      const SizedBox(width: 10),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        if ('${annonce!['title'] ?? ''}'.isNotEmpty) Text('${annonce!['title']}', style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800)),
                        Text('${annonce!['body']}', style: const TextStyle(color: Colors.white, fontSize: 15, height: 1.3)),
                      ])),
                      if (me?.admin == true) IconButton(tooltip: 'Enlever l\u2019annonce', onPressed: enleverAnnonce, icon: const Icon(Icons.close, color: Colors.white)),
                    ]),
                  ),
                if (live.isNotEmpty) ...[
                  title(Icons.directions_run, 'En sortie maintenant'),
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
                for (final x in sondages)
                  if (x.ouvert) Padding(padding: const EdgeInsets.only(top: 10), child: SondageCarte(x, key: ValueKey(x.id), onChange: load)),
                const SizedBox(height: 10),
                PodiumCarte([for (final m in month) if (people[m['id']] != null) (people[m['id']]!, m['km'] as double)]),
                  ],
                  const Rubrique('Dernières sorties'),
                  if (fil.isEmpty) Text(q.isEmpty ? 'Aucune sortie ces 14 derniers jours.' : 'Rien trouvé pour « $q ».', style: TextStyle(color: doux(context), fontSize: 15)),
                  for (final x in fil.take(montrees)) Padding(padding: const EdgeInsets.only(bottom: 12), child: x.$2),
                  if (fil.length > montrees) TextButton(onPressed: () => setState(() => montrees += 10), child: const Text('Voir plus', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
                  if (q.isEmpty) ...[
                if (news.isNotEmpty) ...[
                  title(Icons.campaign, 'Les nouvelles du village'),
                  Glass(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      for (final n in news) Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: Text(n, style: const TextStyle(fontSize: 15, height: 1.3))),
                    ]),
                  ),
                ],
                  ],
                ]),
              ),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.inTab && Prefs.nouvelleVue.value) return neuf(context);
    return Scaffold(
      backgroundColor: widget.inTab ? Colors.transparent : null,
      appBar: AppBar(
        backgroundColor: widget.inTab ? Colors.transparent : null,
        title: Text(widget.inTab ? 'Actus' : 'Fil du village', style: const TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          if (me?.admin == true) IconButton(tooltip: 'Message à tout le monde', icon: const Icon(Icons.campaign_outlined), onPressed: () => broadcast(context).then((_) => load())),
          IconButton(tooltip: 'Partager une sortie', icon: const Icon(Icons.add_circle_outline), onPressed: () => sharePost(context).then((_) => load()))],
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: load,
              child: ListView(padding: EdgeInsets.fromLTRB(16, 0, 16, 30 + MediaQuery.paddingOf(context).bottom), children: [
                if (annonce != null)
                  Container(
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(color: kYellow, borderRadius: BorderRadius.circular(18)),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text('📣', style: TextStyle(fontSize: 26)),
                      const SizedBox(width: 10),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        if ('${annonce!['title'] ?? ''}'.isNotEmpty) Text('${annonce!['title']}', style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800)),
                        Text('${annonce!['body']}', style: const TextStyle(color: Colors.white, fontSize: 15, height: 1.3)),
                      ])),
                      if (me?.admin == true) IconButton(tooltip: 'Enlever l\u2019annonce', onPressed: enleverAnnonce, icon: const Icon(Icons.close, color: Colors.white)),
                    ]),
                  ),
                for (final x in sondages)
                  if (x.ouvert) Padding(padding: const EdgeInsets.only(top: 12), child: SondageCarte(x, key: ValueKey(x.id), onChange: load)),
                const SizedBox(height: 12),
                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: kYellow, foregroundColor: Colors.white, minimumSize: const Size(0, 54), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                  onPressed: publier,
                  icon: const Icon(Icons.add_a_photo),
                  label: const Text('Publier une photo, une vidéo, un mot', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                ),
                for (final p in posts.take(tousPosts ? posts.length : 4))
                  Padding(padding: const EdgeInsets.only(top: 12), child: PostCard(key: ValueKey(p.id), p: p, onDeleted: load)),
                if (!tousPosts && posts.length > 4) TextButton(onPressed: () => setState(() => tousPosts = true), child: Text('Voir les ${posts.length - 4} autres publications', style: const TextStyle(fontWeight: FontWeight.w800))),
                if (news.isNotEmpty) ...[
                  title(Icons.campaign, 'Les nouvelles du village'),
                  Glass(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      for (final n in news) Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: Text(n, style: const TextStyle(fontSize: 15, height: 1.3))),
                    ]),
                  ),
                ],
                if (live.isNotEmpty) ...[
                  title(Icons.directions_run, 'En sortie maintenant'),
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
                      child: ActivityCard(a: a, comments: coms['${a['id']}'] ?? const [], onBack: load, kudos: kudos['${a['id']}']?.length ?? 0, liked: kudos['${a['id']}']?.contains(me?.id) ?? false, onBravo: () => bravo('${a['id']}')),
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
Future<void> encourage(BuildContext context, Profile p) => encouragerTous(context, [p]);

/// Badges calculés à partir de mes sorties
class BadgesRow extends StatefulWidget {
  const BadgesRow({super.key});
  @override
  State<BadgesRow> createState() => _BadgesRowState();
}

class _BadgesRowState extends State<BadgesRow> {
  final badges = ValueNotifier<List<(String, String, bool)>>(const []);
  List<(String, String, bool)> get b => badges.value;

  @override
  void dispose() {
    badges.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    final uid = sb.auth.currentUser?.id;
    if (uid == null) return;
    sb.from('activities').select('user_id,km,seconds,created_at,sport,run_id,source').eq('user_id', uid).order('created_at').then((rows) async {
      final r = dedupeActs([for (final x in rows) if (x['sport'] != 'marche') x]).reversed.toList();
      if (!mounted) return;
      setState(() => badges.value = computeBadges(r));
      // les rues demandent un calcul plus long : elles s'ajoutent ensuite
      try {
        await Rues.refresh();
      } catch (_) {}
      final tour = await mesBadgesDefi(r);
      if (!mounted) return;
      setState(() => badges.value = [...computeBadges(r), ...tour]);
      await feterBadges(context, b);
    }).catchError((_) {});
  }

  Widget grid(List<(String, String, bool)> l) => Wrap(spacing: 10, runSpacing: 10, children: [
        for (final x in l)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => showBadgeInfo(context, x),
            child: Opacity(
              opacity: x.$3 ? 1 : .3,
              child: SizedBox(width: 70, child: Column(children: [Text(x.$1, style: const TextStyle(fontSize: 30)), Text(x.$2, textAlign: TextAlign.center, style: const TextStyle(fontSize: 11))])),
            ),
          ),
      ]);

  void openAll() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: .75,
        maxChildSize: .95,
        builder: (_, sc) => ValueListenableBuilder(valueListenable: badges, builder: (_, b, __) => ListView(controller: sc, padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
          Text('🏅 Tous les badges · ${b.where((x) => x.$3).length}/${b.length}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
          for (final pack in ['Tour de France du village', 'Les essentiels', ...badgePacks.keys]) ...[
            if (b.any((x) => packOf(x.$2) == pack)) ...[
              const SizedBox(height: 14),
              Text(pack, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: kMuted)),
              const SizedBox(height: 8),
              grid([for (final x in b) if (packOf(x.$2) == pack) x]),
            ],
          ],
        ])),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (b.isEmpty) return const SizedBox.shrink();
    final won = [for (final x in b) if (x.$3) x];
    final shown = won.take(5).toList();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Glass(
        child: InkWell(
          onTap: openAll,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text('🏅 Mes badges · ${won.length}/${b.length}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
              const Text('Tout voir', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: kOrange)),
              const Icon(Icons.chevron_right, color: kOrange),
            ]),
            const SizedBox(height: 8),
            if (shown.isEmpty) const Text('Aucun badge pour l\'instant — touche pour voir lesquels débloquer.', style: TextStyle(fontSize: 13, color: kMuted)) else Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [for (final x in shown) GestureDetector(onTap: () => showBadgeInfo(context, x), child: Text(x.$1, style: const TextStyle(fontSize: 32)))]),
          ]),
        ),
      ),
    );
  }
}


/// Détail d'une sortie : tracé, allure, km par km, cardio, dénivelé
class ActivityPage extends StatefulWidget {
  const ActivityPage({super.key, required this.id, this.focusComment = false});
  final String id;
  final bool focusComment;
  @override
  State<ActivityPage> createState() => _ActivityPageState();
}

class _ActivityPageState extends State<ActivityPage> {
  Map<String, dynamic>? a;
  List<Map<String, dynamic>> coms = [];
  final ctl = TextEditingController();

  Future<void> loadComs() async {
    try {
      final r = await sb.from('comments').select().eq('activity_id', widget.id).order('created_at');
      if (mounted) setState(() => coms = [for (final x in r) if (!bloques.contains('${x['user_id']}')) Map<String, dynamic>.from(x)]);
    } catch (_) {}
  }

  Future<void> send() async {
    final t = ctl.text.trim();
    if (t.isEmpty) return;
    ctl.clear();
    FocusScope.of(context).unfocus();
    try {
      await sb.from('comments').insert({'activity_id': widget.id, 'body': t});
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Commentaire non envoyé.')));
    }
    loadComs();
  }

  @override
  void initState() {
    super.initState();
    loadComs();
    sb.from('activities').select().eq('id', widget.id).maybeSingle().then((r) async {
      // ma sortie : le tracé complet, que les autres ne reçoivent pas
      final moi = r != null && r['user_id'] == me?.id && r['trace_coupee'] == true ? (await mesTraces(widget.id))[widget.id] : null;
      if (mounted) setState(() => a = r == null ? {} : {...r, if (moi != null) 'trace': moi});
      prepareRelief();
    }).catchError((_) {
      if (mounted) setState(() => a = {});
    });
  }

  Relief? relief;
  final curseur = ValueNotifier<double?>(null);

  @override
  void dispose() {
    ctl.dispose();
    curseur.dispose();
    super.dispose();
  }

  /// Courbe d'altitude de ce qui est montré sur la carte (départ et arrivée cachés compris)
  Future<void> prepareRelief() async {
    final x = a;
    if (x == null || x['trace'] is! List) return;
    final raw = [for (final q in x['trace'] as List) [for (final v in q as List) (v as num).toDouble()]];
    final vus = shownTrace([for (final q in raw) Pt(q[0], q[1])], '${x['user_id']}', showEnds: x['show_ends'] == true || x['trace_coupee'] == true);
    if (vus.length < 4) return;
    final i = vus.length == raw.length ? 0 : raw.indexWhere((q) => q[0] == vus.first.lat && q[1] == vus.first.lon);
    final r = (i < 0 ? null : reliefEnregistre(raw.sublist(i, math.min(raw.length, i + vus.length)))) ?? await reliefReseau(vus);
    if (mounted && r != null) setState(() => relief = r);
  }

  Future<void> deleteMine() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Supprimer cette sortie ?'),
        content: const Text('Elle disparaît de ton historique, du fil et de tes statistiques. Cette action est définitive.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')),
          FilledButton(style: FilledButton.styleFrom(backgroundColor: Colors.red), onPressed: () => Navigator.pop(c, true), child: const Text('Supprimer')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final extId = a?['ext_id'];
      final r = await sb.from('activities').delete().eq('id', widget.id).select('id');
      if (r.isEmpty) throw 'refusé';
      if (extId != null) await santeOublier('$extId');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Sortie supprimée')));
        Navigator.pop(context);
      }
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Suppression impossible pour le moment. Réessaie plus tard.')));
    }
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
    final raw = [for (final q in (x['trace'] as List? ?? [])) [for (final v in q as List) (v as num).toDouble()]];
    final trace = shownTrace([for (final q in raw) Pt(q[0], q[1])], '${x['user_id']}', showEnds: x['show_ends'] == true || x['trace_coupee'] == true);
    final splits = [for (final v in (x['splits'] as List? ?? [])) (v as num).toInt()];
    final d = DateTime.tryParse('${x['created_at']}')?.toLocal();
    final start = (d ?? DateTime.now()).subtract(Duration(seconds: sec));
    final src = x['source'] == null ? 'Porce\u2019run' : (x['source'] == 'sante' ? 'Apple Santé' : x['source'] == 'fichier' ? 'Fichier de montre' : 'Health Connect');
    final maxS = splits.isEmpty ? 1 : splits.reduce((a, b) => a > b ? a : b);
    // séries le long du parcours
    final dist = <double>[0];
    for (var i = 1; i < raw.length; i++) {
      dist.add(dist.last + hav(raw[i - 1][0], raw[i - 1][1], raw[i][0], raw[i][1]));
    }
    final alt = <double>[], altX = <double>[], spd = <double>[], spdX = <double>[];
    for (var i = 0; i < raw.length; i++) {
      if (raw[i].length >= 3 && raw[i][2] != 0) {
        alt.add(raw[i][2]);
        altX.add(dist[i]);
      }
      if (raw[i].length >= 4 && i >= 3) {
        final dt = raw[i][3] - raw[i - 3][3];
        if (dt > 0) {
          spd.add(((dist[i] - dist[i - 3]) / dt * 3.6).clamp(0, 40).toDouble());
          spdX.add(dist[i]);
        }
      }
    }
    // plus grande montée continue : écart entre le point bas et le point haut, sans cumuler le bruit du GPS
    double climb = 0;
    if (alt.isNotEmpty) {
      var low = alt.first, high = alt.first;
      for (final a in alt) {
        if (a > high) {
          high = a;
          if (high - low > climb) climb = high - low;
        } else if (high - a > 3) {
          low = a;
          high = a;
        }
      }
    }
    // nombre de montées / descentes (variation continue d'au moins 10 m)
    var ups = 0, downs = 0;
    if (alt.length > 3) {
      var lo = alt.first, hi = alt.first, ext = alt.first, dir = 0;
      for (final a in alt) {
        if (dir == 0) {
          if (a < lo) lo = a;
          if (a > hi) hi = a;
          if (a - lo >= 10) {
            dir = 1;
            ext = a;
          } else if (hi - a >= 10) {
            dir = -1;
            ext = a;
          }
        } else if (dir == 1) {
          if (a > ext) {
            ext = a;
          } else if (ext - a >= 10) {
            ups++;
            dir = -1;
            ext = a;
          }
        } else {
          if (a < ext) {
            ext = a;
          } else if (a - ext >= 10) {
            downs++;
            dir = 1;
            ext = a;
          }
        }
      }
      if (dir == 1) ups++;
      if (dir == -1) downs++;
    }
    // calories et foulées : valeur mesurée par la montre si on l'a, sinon estimation (≈)
    final marche = x['sport'] == 'marche';
    final kcalMes = (x['kcal'] as num?)?.round();
    final stepsMes = (x['steps'] as num?)?.round();
    final kcalTxt = kcalMes != null ? '$kcalMes kcal' : (km > 0 ? '≈ ${(km * (marche ? 50 : 70)).round()} kcal' : null);
    final stepsTxt = stepsMes != null ? '$stepsMes' : (sec > 0 ? '≈ ${(sec / 60 * (marche ? 110 : 165)).round()}' : null);
    final altMax = alt.isEmpty ? null : alt.reduce((a, b) => a > b ? a : b);
    final vMax = spd.isEmpty ? null : spd.reduce((a, b) => a > b ? a : b);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fg = dark ? Colors.white : const Color(0xFF1B1B1B), mu = kMuted, bg = dark ? const Color(0xFF141414) : const Color(0xFFF6F4F1);
    Widget cell(IconData ic, String l, String v) => Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(ic, size: 20, color: kOrange),
          const SizedBox(height: 4),
          Text(l, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: mu, fontSize: 12)),
          const SizedBox(height: 2),
          FittedBox(fit: BoxFit.scaleDown, child: Text(v, style: TextStyle(color: fg, fontSize: 19, fontWeight: FontWeight.w800))),
        ]);
    Widget line(String l, String v) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Row(children: [Expanded(child: Text(l, style: TextStyle(color: fg, fontSize: 16))), Text(v, style: TextStyle(color: fg, fontSize: 17, fontWeight: FontWeight.w800))]),
        );
    Widget section(String t) => Padding(padding: const EdgeInsets.only(top: 26, bottom: 10), child: Text(t, style: TextStyle(color: fg, fontSize: 24, fontWeight: FontWeight.w800)));
    final h = MediaQuery.of(context).size.height;
    return Scaffold(
      backgroundColor: bg,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        leading: Padding(padding: const EdgeInsets.all(6), child: CircleAvatar(backgroundColor: Colors.black54, child: IconButton(icon: const Icon(Icons.arrow_back, color: Colors.white), onPressed: () => Navigator.pop(context)))),
        actions: [
          if (x['user_id'] != me?.id)
            Padding(
              padding: const EdgeInsets.all(6),
              child: CircleAvatar(backgroundColor: Colors.black54, child: MenuMembre(userId: '${x['user_id']}', genre: 'sortie', cible: widget.id, extrait: '${x['note'] ?? ''}', couleur: Colors.white)),
            ),
          if (x['user_id'] == me?.id)
            Padding(
              padding: const EdgeInsets.all(6),
              child: CircleAvatar(
                backgroundColor: Colors.black54,
                child: IconButton(
                  tooltip: 'Supprimer la sortie',
                  icon: const Icon(Icons.delete_outline, color: Colors.white),
                  onPressed: deleteMine,
                ),
              ),
            ),
          if (x['user_id'] == me?.id)
            Padding(
              padding: const EdgeInsets.all(6),
              child: CircleAvatar(
                backgroundColor: Colors.black54,
                child: IconButton(
                  tooltip: 'Modifier la publication',
                  icon: const Icon(Icons.edit_outlined, color: Colors.white),
                  onPressed: () async {
                    await Navigator.push(context, MaterialPageRoute(builder: (_) => PostEditor(a: x)));
                    final r = await sb.from('activities').select().eq('id', widget.id).maybeSingle();
                    if (mounted && r != null) setState(() => a = {...r, if (r['trace_coupee'] == true && x['trace'] != null) 'trace': x['trace']});
                  },
                ),
              ),
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(12, 6, 6, 6 + MediaQuery.of(context).viewInsets.bottom),
          child: Row(children: [
            Expanded(child: TextField(controller: ctl, autofocus: widget.focusComment, style: TextStyle(color: fg), textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(hintText: 'Écris un commentaire', hintStyle: TextStyle(color: kMuted), isDense: true, border: OutlineInputBorder()), onSubmitted: (_) => send())),
            IconButton(icon: Icon(Icons.send, color: kYellow), onPressed: send),
          ]),
        ),
      ),
      body: ListView(padding: EdgeInsets.zero, children: [
        if (trace.length > 1) AnimTrace(trace: trace, height: h * .48, relief: relief, curseur: curseur, haut: MediaQuery.of(context).padding.top + kToolbarHeight) else SizedBox(height: MediaQuery.of(context).padding.top + 60),
        Transform.translate(
          offset: const Offset(0, -18),
          child: Container(
            decoration: BoxDecoration(color: bg, borderRadius: const BorderRadius.vertical(top: Radius.circular(22))),
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 30),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Center(child: Container(width: 40, height: 5, decoration: BoxDecoration(color: Colors.grey.withValues(alpha: .4), borderRadius: BorderRadius.circular(3)))),
              const SizedBox(height: 12),
              // juste sous la carte : on voit les deux en même temps
              if (relief != null) ...[
                ReliefCarte(relief: relief!, curseur: curseur, dplus: (x['elev'] as num?)?.round()),
                const SizedBox(height: 14),
              ],
              Row(children: [
                if (p != null) Avatar(p, size: 48),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(p?.full ?? '', style: TextStyle(color: fg, fontSize: 17, fontWeight: FontWeight.w800)),
                    Text('🏃 ${d == null ? '' : '${d.day} ${kMonthsLong[d.month - 1]} ${d.year} à ${start.hour}:${start.minute.toString().padLeft(2, '0')}'} · $src', style: TextStyle(color: mu, fontSize: 13)),
                  ]),
                ),
              ]),
              if (trace.length > 1 && '${x['user_id']}' == me?.id && x['show_ends'] != true)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Row(children: [
                    Icon(Icons.lock_outline, size: 16, color: mu),
                    const SizedBox(width: 6),
                    Expanded(child: Text('Toi seul vois le départ et l\u2019arrivée : ils sont cachés aux autres.', style: TextStyle(color: mu, fontSize: 13))),
                  ]),
                ),
              const SizedBox(height: 18),
              Text(runTitle(start), style: TextStyle(color: fg, fontSize: 28, fontWeight: FontWeight.w800)),
              if (noteSansAvec(x['note']).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(noteSansAvec(x['note']), style: TextStyle(color: fg, fontSize: 16, height: 1.35))),
              const SizedBox(height: 4),
              LigneAvec(
                x['note'],
                onModifier: x['user_id'] != me?.id
                    ? null
                    : () async {
                        if (await choisirAvec(context, x) && mounted) setState(() {});
                      },
              ),
              if (x['photo'] != null) Padding(padding: const EdgeInsets.only(top: 12), child: ClipRRect(borderRadius: BorderRadius.circular(16), child: estLienVideo('${x['photo']}') ? SizedBox(height: 380, width: double.infinity, child: PostVideo(url: '${x['photo']}')) : Image.network('${x['photo']}', fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox()))),
              const SizedBox(height: 14),
              GridView.count(
                crossAxisCount: 3,
                padding: EdgeInsets.zero,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                childAspectRatio: 1.6,
                children: [
                  cell(Icons.straighten, 'Distance', '${km2(km)} km'),
                  if (x['elev'] != null) cell(Icons.trending_up, 'Dénivelé +', '${x['elev']} m'),
                  cell(Icons.timer_outlined, 'Durée', fmtTime(sec)),
                  cell(Icons.speed, 'Allure moy.', km > 0 ? '${fmtPace(sec / km)} /km' : '—'),
                  if (altMax != null) cell(Icons.terrain, 'Altitude max', '${altMax.round()} m'),
                  if (vMax != null) cell(Icons.bolt, 'Vitesse max.', '${vMax.toStringAsFixed(1).replaceAll('.', ',')} km/h'),
                  if (x['bpm'] != null) cell(Icons.favorite_border, 'Cardio moy.', '${x['bpm']} bpm'),
                  if (x['bpm_max'] != null) cell(Icons.favorite, 'Cardio max', '${x['bpm_max']} bpm'),
                  if (kcalTxt != null) cell(Icons.local_fire_department, 'Calories', kcalTxt),
                  if (stepsTxt != null) cell(Icons.directions_run, 'Foulées', stepsTxt),
                  if (ups + downs > 0) cell(Icons.north_east, 'Montées', '$ups'),
                  if (ups + downs > 0) cell(Icons.south_east, 'Descentes', '$downs'),
                ],
              ),
              if (climb >= 1) ...[
                Divider(color: Colors.grey.withValues(alpha: .3), height: 30),
                Row(children: [
                  Icon(Icons.terrain, color: mu, size: 30),
                  const SizedBox(width: 14),
                  Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Plus grande ascension', style: TextStyle(color: fg, fontSize: 17)),
                    Text('${climb.round()} m', style: TextStyle(color: fg, fontSize: 16)),
                  ]),
                ]),
              ],
              if (spd.length > 3) ...[
                section('Vitesse'),
                AreaChart(xs: spdX, ys: spd, color: const Color(0xFF5B9BE6), unit: 'km/h', back: alt.length > 3 ? (altX, alt) : null),
                line('Vitesse moy.', km > 0 && sec > 0 ? '${(km / sec * 3600).toStringAsFixed(1).replaceAll('.', ',')} km/h' : '—'),
                line('Vitesse max.', '${vMax!.toStringAsFixed(1).replaceAll('.', ',')} km/h'),
                line('Allure moy.', km > 0 ? '${fmtPace(sec / km)} /km' : '—'),
                line('Durée', fmtTime(sec)),
              ],
              if (alt.length > 3 && relief == null) ...[
                section('Altitude'),
                AreaChart(xs: altX, ys: alt, color: const Color(0xFF6A6A64), unit: 'm'),
                line('Dénivelé positif', x['elev'] == null ? '—' : '${x['elev']} m'),
                line('Altitude max', '${altMax!.round()} m'),
              ],
              if (splits.isNotEmpty) ...[
                section('Kilomètre par kilomètre'),
                for (var i = 0; i < splits.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(children: [
                      SizedBox(width: 44, child: Text('${i + 1}', style: TextStyle(color: fg, fontWeight: FontWeight.w600))),
                      Expanded(
                        child: LayoutBuilder(builder: (_, c) => Align(
                              alignment: Alignment.centerLeft,
                              child: Container(height: 18, width: c.maxWidth * (splits[i] / maxS).clamp(.15, 1.0), decoration: BoxDecoration(color: kYellow, borderRadius: BorderRadius.circular(6))),
                            )),
                      ),
                      SizedBox(width: 60, child: Text(fmtPace(splits[i].toDouble()), textAlign: TextAlign.right, style: TextStyle(color: fg, fontWeight: FontWeight.w700))),
                    ]),
                  ),
              ],
              if (trace.length <= 1) const Padding(padding: EdgeInsets.only(top: 14), child: Text('Pas de tracé GPS pour cette sortie.', style: TextStyle(color: kMuted))),
              section(coms.isEmpty ? 'Commentaires' : 'Commentaires (${coms.length})'),
              if (coms.isEmpty) Text('Sois le premier à commenter 💬', style: TextStyle(color: mu)),
              for (final c in coms)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: GestureDetector(
                    onLongPress: c['user_id'] == me?.id || me?.admin == true
                        ? () async {
                            await sb.from('comments').delete().eq('id', c['id']);
                            loadComs();
                          }
                        : () => signaler(context, '${c['user_id']}', 'commentaire', cible: '${c['id']}', extrait: '${c['body']}'),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      if (people['${c['user_id']}'] != null) Avatar(people['${c['user_id']}']!, size: 30),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text.rich(TextSpan(style: TextStyle(color: fg), children: [
                          TextSpan(text: '${people['${c['user_id']}']?.prenom ?? ''}  ', style: const TextStyle(fontWeight: FontWeight.w700)),
                          TextSpan(text: '${c['body']}'),
                          TextSpan(text: '  ${ago(DateTime.parse('${c['created_at']}').toLocal())}', style: TextStyle(color: mu, fontSize: 12)),
                        ])),
                      ),
                    ]),
                  ),
                ),
            ]),
          ),
        ),
      ]),
    );
  }
}

double hav(double a1, double o1, double a2, double o2) {
  const r = 6371000.0, k = 0.017453292519943295;
  final da = (a2 - a1) * k, dob = (o2 - o1) * k;
  final h = math.sin(da / 2) * math.sin(da / 2) + math.cos(a1 * k) * math.cos(a2 * k) * math.sin(dob / 2) * math.sin(dob / 2);
  return 2 * r * math.asin(math.sqrt(h));
}

/// Graphique en aire le long du parcours (axe km), façon Strava
class AreaChart extends StatelessWidget {
  const AreaChart({super.key, required this.xs, required this.ys, required this.color, required this.unit, this.back});
  final List<double> xs, ys;
  final Color color;
  final String unit;
  final (List<double>, List<double>)? back;
  @override
  Widget build(BuildContext context) => SizedBox(height: 220, width: double.infinity, child: CustomPaint(painter: _AreaPainter(xs, ys, color, unit, back)));
}

class _AreaPainter extends CustomPainter {
  _AreaPainter(this.xs, this.ys, this.color, this.unit, this.back);
  final List<double> xs, ys;
  final Color color;
  final String unit;
  final (List<double>, List<double>)? back;

  void txt(Canvas c, String t, Offset o, {bool right = false}) {
    final tp = TextPainter(text: TextSpan(text: t, style: const TextStyle(color: Color(0xFFB3B3B3), fontSize: 11)), textDirection: TextDirection.ltr)..layout();
    tp.paint(c, right ? o - Offset(tp.width, tp.height / 2) : o);
  }

  @override
  void paint(Canvas c, Size s) {
    const left = 38.0, bottom = 20.0;
    final w = s.width - left, h = s.height - bottom;
    final xMax = xs.last <= 0 ? 1.0 : xs.last;
    var lo = ys.reduce(math.min), hi = ys.reduce(math.max);
    if (unit == 'km/h') lo = 0;
    if (hi - lo < 1) hi = lo + 1;
    final pad = (hi - lo) * .12;
    lo = unit == 'km/h' ? 0 : lo - pad;
    hi += pad;
    final grid = Paint()..color = Colors.grey.withValues(alpha: .25);
    for (var i = 0; i <= 4; i++) {
      final y = h * i / 4;
      c.drawLine(Offset(left, y), Offset(s.width, y), grid);
      txt(c, (hi - (hi - lo) * i / 4).round().toString(), Offset(left - 4, y), right: true);
    }
    txt(c, unit, Offset(0, h + 4));
    for (var k = 1; k * 1000 < xMax; k++) {
      final x = left + w * k * 1000 / xMax;
      c.drawLine(Offset(x, 0), Offset(x, h), grid);
      txt(c, '$k km', Offset(x - 12, h + 4));
    }
    Path area(List<double> X, List<double> Y, double l0, double h0) {
      final p = Path()..moveTo(left, h);
      for (var i = 0; i < X.length; i++) {
        p.lineTo(left + w * X[i] / xMax, h - h * ((Y[i] - l0) / (h0 - l0)).clamp(0.0, 1.0));
      }
      return p
        ..lineTo(left + w * X.last / xMax, h)
        ..close();
    }
    final b = back;
    if (b != null && b.$2.length > 1) {
      final bl = b.$2.reduce(math.min), bh = b.$2.reduce(math.max) + 1;
      c.drawPath(area(b.$1, b.$2, bl - (bh - bl) * .2, bh), Paint()..color = Colors.white.withValues(alpha: .13));
    }
    c.drawPath(area(xs, ys, lo, hi), Paint()..color = color.withValues(alpha: .85));
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

/// Bouton « + » : choisir une de ses sorties puis la publier avec un texte et une photo
Future<void> sharePost(BuildContext context) async {
  final uid = me?.id;
  if (uid == null) return;
  List<Map<String, dynamic>> mine = [];
  try {
    final r = await sb.from('activities').select('id,user_id,km,seconds,created_at,sport,source,trace,note,photo').eq('user_id', uid).order('created_at', ascending: false).limit(40);
    mine = [for (final x in dedupeActs(r)) if (x['sport'] != 'marche') x].take(15).toList();
  } catch (_) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Impossible de charger tes sorties : vérifie ta connexion.')));
    return;
  }
  if (!context.mounted) return;
  if (mine.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Aucune sortie à partager pour l\u2019instant : va courir 🏃')));
    return;
  }
  final pick = await showModalBottomSheet<Map<String, dynamic>>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * .7),
        child: ListView(shrinkWrap: true, children: [
          const Padding(padding: EdgeInsets.fromLTRB(16, 0, 16, 8), child: Text('Quelle sortie veux-tu partager ?', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800))),
          for (final x in mine)
            ListTile(
              leading: const Icon(Icons.directions_run),
              title: Text('${km1((x['km'] as num).toDouble())} km · ${fmtTime((x['seconds'] as num?)?.toInt() ?? 0)}', style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(ago(DateTime.parse('${x['created_at']}').toLocal()) + ('${x['note'] ?? ''}'.isNotEmpty ? ' · déjà publiée' : '')),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.pop(c, x),
            ),
        ]),
      ),
    ),
  );
  if (pick == null || !context.mounted) return;
  await Navigator.push(context, MaterialPageRoute(builder: (_) => PostEditor(a: pick)));
}

class PostEditor extends StatefulWidget {
  const PostEditor({super.key, required this.a});
  final Map<String, dynamic> a;
  @override
  State<PostEditor> createState() => _PostEditorState();
}

class _PostEditorState extends State<PostEditor> {
  late final ctl = TextEditingController(text: noteSansAvec(widget.a['note']));
  late String? photo = widget.a['photo'] as String?;
  late final String note0 = noteSansAvec(widget.a['note']);
  late final String? photo0 = widget.a['photo'] as String?;
  bool busy = false;

  bool get dirty => ctl.text.trim() != note0 || photo != photo0;

  void snack(String t) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  }

  /// Photo ou vidéo : envoyée tout de suite, publiée seulement avec le bouton du bas
  Future<void> ajoute(Future<XFile?> Function() choisir) async {
    try {
      final x = await choisir();
      if (x == null) return;
      final video = estVideo(x);
      if (await x.length() > maxFichier) {
        snack('Vidéo trop lourde (50 Mo maximum). Raccourcis-la dans Photos, puis réessaie.');
        return;
      }
      if (mounted) setState(() => busy = true);
      final t = DateTime.now().millisecondsSinceEpoch;
      if (video) {
        final ext = x.path.contains('.') ? x.path.split('.').last.toLowerCase() : 'mp4';
        final path = '${me!.id}/sortie_$t.$ext';
        await sb.storage.from('posts').upload(path, File(x.path), fileOptions: FileOptions(contentType: ext == 'mov' ? 'video/quicktime' : ext == 'webm' ? 'video/webm' : ext == '3gp' ? 'video/3gpp' : 'video/mp4'));
        photo = sb.storage.from('posts').getPublicUrl(path);
      } else {
        final path = '${me!.id}/post_$t.jpg';
        await sb.storage.from('chat').uploadBinary(path, await x.readAsBytes(), fileOptions: const FileOptions(contentType: 'image/jpeg'));
        photo = sb.storage.from('chat').getPublicUrl(path);
      }
    } on StorageException catch (e) {
      snack('Envoi impossible : ${e.message}');
    } catch (_) {
      snack('Envoi impossible. Vérifie ta connexion et l\u2019accès aux photos, puis réessaie.');
    }
    if (mounted) setState(() => busy = false);
  }

  Future<bool> saveOnly() async {
    setState(() => busy = true);
    final avec = nomsAvec(widget.a['note']);
    final note = [if (ctl.text.trim().isNotEmpty) ctl.text.trim(), if (avec.isNotEmpty) '$_avec${avec.join(', ')}'].join('\n');
    var souci = '';
    for (var essai = 0; essai < 2; essai++) {
      final e = await modifierSortie('${widget.a['id']}', note, image: true, photo: photo);
      if (e == null) return true;
      souci = e;
      if (souci == 'refus') break;
      await Future.delayed(const Duration(seconds: 1));
    }
    // la sortie elle-même n'accepte pas le texte ou la photo : on en fait une publication dans les Actus
    if (souci != 'réseau' && (note.isNotEmpty || photo != null)) {
      try {
        final km = (widget.a['km'] as num?)?.toDouble() ?? 0, sec = (widget.a['seconds'] as num?)?.toInt() ?? 0;
        await sb.from('posts').insert({
          'body': note,
          'media': [
            if (photo != null) {'url': photo, 'video': estLienVideo(photo!)},
            {'titre': 'Ma sortie : ${km2(km)} km en ${fmtTime(sec)}'},
          ],
        });
        return true;
      } on PostgrestException catch (e) {
        souci = '$souci, ${e.code ?? e.message}';
      } catch (_) {
        souci = 'réseau';
      }
    }
    if (mounted) {
      setState(() => busy = false);
      snack(souci == 'réseau' ? 'Pas de réseau : réessaie dans un moment, ton texte est gardé.' : 'Publication impossible ($souci). Réessaie dans un moment.');
    }
    return false;
  }

  Future<void> publish() async {
    final ok = await saveOnly();
    if (ok && mounted) {
      snack('Publié dans les Actus 🎉');
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.a;
    final km = (a['km'] as num?)?.toDouble() ?? 0, sec = (a['seconds'] as num?)?.toInt() ?? 0;
    return UnsavedGuard(
      dirty: () => dirty,
      onSave: saveOnly,
      child: Scaffold(
      appBar: AppBar(title: const Text('Partager ma sortie', style: TextStyle(fontWeight: FontWeight.w800))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        ActivityCard(a: {...a, 'note': null, 'photo': null}),
        LigneAvec(
          a['note'],
          onModifier: () async {
            if (await choisirAvec(context, a) && mounted) setState(() {});
          },
        ),
        const SizedBox(height: 14),
        TextField(controller: ctl, maxLines: 4, minLines: 2, maxLength: 400, textCapitalization: TextCapitalization.sentences, decoration: InputDecoration(hintText: 'Raconte ta sortie : ${km2(km)} km en ${fmtTime(sec)}, comment c\u2019était ?', border: const OutlineInputBorder())),
        if (photo != null)
          Stack(children: [
            ClipRRect(borderRadius: BorderRadius.circular(14), child: estLienVideo(photo!) ? SizedBox(height: 300, width: double.infinity, child: PostVideo(key: ValueKey(photo), url: photo!)) : Image.network(photo!, height: 220, width: double.infinity, fit: BoxFit.cover)),
            Positioned(right: 6, top: 6, child: IconButton.filled(onPressed: () => setState(() => photo = null), icon: const Icon(Icons.close))),
          ]),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: OutlinedButton.icon(onPressed: busy ? null : () => ajoute(() => ImagePicker().pickImage(source: ImageSource.camera, maxWidth: 1600, maxHeight: 1600, imageQuality: 75)), icon: const Icon(Icons.photo_camera_outlined), label: const Text('Photo'))),
          const SizedBox(width: 10),
          Expanded(child: OutlinedButton.icon(onPressed: busy ? null : () => ajoute(() => ImagePicker().pickVideo(source: ImageSource.camera, maxDuration: const Duration(seconds: 60))), icon: const Icon(Icons.videocam_outlined), label: const Text('Vidéo'))),
        ]),
        const SizedBox(height: 10),
        SizedBox(width: double.infinity, child: OutlinedButton.icon(onPressed: busy ? null : () => ajoute(() => ImagePicker().pickMedia(maxWidth: 1600, maxHeight: 1600, imageQuality: 75)), icon: const Icon(Icons.photo_library_outlined), label: const Text('Choisir dans la galerie (photo ou vidéo)'))),
        const SizedBox(height: 16),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: kYellow, padding: const EdgeInsets.symmetric(vertical: 14)),
          onPressed: busy ? null : publish,
          icon: busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.send),
          label: const Text('Publier dans le Fil', style: TextStyle(fontWeight: FontWeight.w800)),
        ),
      ]),
    ));
  }
}


const _avec = '👥 Avec ';

/// Une sortie garde les personnes avec qui on a couru sur la dernière ligne de son texte : « 👥 Avec A B, C D »
String noteSansAvec(Object? note) => [for (final l in '${note ?? ''}'.split('\n')) if (!l.startsWith(_avec)) l].join('\n').trim();

/// Noms tels qu'ils sont écrits, même si la personne a quitté l'appli depuis
List<String> nomsAvec(Object? note) => [
      for (final l in '${note ?? ''}'.split('\n'))
        if (l.startsWith(_avec)) ...[for (final n in l.substring(_avec.length).split(', ')) if (n.trim().isNotEmpty) n.trim()],
    ];

Set<String> idsAvec(Object? note) {
  final n = nomsAvec(note).toSet();
  return {for (final p in people.values) if (p.id != me?.id && n.contains(p.full.trim())) p.id};
}

String noteAvec(String texte, Iterable<String> ids) {
  final noms = [for (final i in ids) if (people[i] != null) people[i]!.full.trim()];
  return [if (texte.trim().isNotEmpty) texte.trim(), if (noms.isNotEmpty) '$_avec${noms.join(', ')}'].join('\n');
}

/// Enregistre le texte (et la photo si [image]) d'une de mes sorties. Null si c'est fait, sinon la raison
Future<String?> modifierSortie(String id, String note, {bool image = false, String? photo}) async {
  try {
    final ok = await sb.rpc('modifier_sortie', params: {'sortie': id, 'texte': note, 'image': photo, 'avec_image': image}).timeout(const Duration(seconds: 15));
    if (ok == true) return null;
  } on PostgrestException catch (_) {
    // fonction pas encore installée : ancienne méthode juste après
  } catch (_) {
    return 'réseau';
  }
  try {
    final r = await sb.from('activities').update({'note': note, if (image) 'photo': photo}).eq('id', id).select('id').timeout(const Duration(seconds: 15));
    return r.isNotEmpty ? null : 'refus';
  } on PostgrestException catch (e) {
    return e.code ?? e.message;
  } catch (_) {
    return 'réseau';
  }
}

/// Choisir avec qui on a couru ; les nouveaux reçoivent un message. Renvoie true si c'est enregistré
Future<bool> choisirAvec(BuildContext context, Map<String, dynamic> a) async {
  final avant = idsAvec(a['note']);
  final s = await choisirMembres(context, avant);
  if (s == null || !context.mounted) return false;
  final messager = ScaffoldMessenger.of(context);
  void dit(String t) => messager.showSnackBar(SnackBar(content: Text(t)));
  final note = noteAvec(noteSansAvec(a['note']), s);
  if (note == '${a['note'] ?? ''}'.trim()) return false;
  final souci = await modifierSortie('${a['id']}', note);
  if (souci != null) {
    dit(souci == 'réseau' ? 'Pas enregistré : vérifie ta connexion et réessaie.' : 'Le serveur a refusé ($souci). Préviens l\u2019organisateur.');
    return false;
  }
  a['note'] = note;
  final km = (a['km'] as num?)?.toDouble() ?? 0;
  for (final id in s.difference(avant)) {
    try {
      await sb.from('messages').insert({'from_id': me!.id, 'to_id': id, 'body': '👥 J\u2019ai indiqué qu\u2019on a couru ensemble (${km1(km)} km). C\u2019est dans les Actus !'});
    } catch (_) {}
  }
  dit(s.isEmpty ? 'C\u2019est retiré.' : 'C\u2019est noté 👥');
  return true;
}

/// « Avec Thomas, Franck » sous une sortie
class LigneAvec extends StatelessWidget {
  const LigneAvec(this.note, {super.key, this.onModifier});
  final Object? note;
  final VoidCallback? onModifier;
  @override
  Widget build(BuildContext context) {
    final noms = nomsAvec(note);
    if (noms.isEmpty && onModifier == null) return const SizedBox.shrink();
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onModifier,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(children: [
          Icon(noms.isEmpty ? Icons.group_add : Icons.group, color: kYellow, size: 23),
          const SizedBox(width: 8),
          Expanded(child: Text(noms.isEmpty ? 'Ajouter avec qui tu as couru' : 'Avec ${noms.join(', ')}', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, height: 1.3, color: noms.isEmpty ? kYellow : null))),
          if (onModifier != null && noms.isNotEmpty) const Icon(Icons.edit_outlined, size: 19, color: kMuted, semanticLabel: 'Modifier'),
        ]),
      ),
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
  const ActivityCard({super.key, required this.a, this.kudos = 0, this.liked = false, this.onBravo, this.comments = const [], this.onBack});
  final Map<String, dynamic> a;
  final List<Map<String, dynamic>> comments;
  final VoidCallback? onBack;
  final int kudos;
  final bool liked;
  final VoidCallback? onBravo;

  Widget stat(String l, String v) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(l, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: kMuted, fontSize: 12)),
          Padding(padding: const EdgeInsets.only(right: 14), child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(v, maxLines: 1, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)))),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final p = people['${a['user_id']}'];
    final km = (a['km'] as num?)?.toDouble() ?? 0, sec = (a['seconds'] as num?)?.toInt() ?? 0;
    final end = DateTime.parse('${a['created_at']}').toLocal();
    final start = end.subtract(Duration(seconds: sec));
    final trace = shownTrace([for (final q in (a['trace'] as List? ?? [])) Pt(((q as List)[0] as num).toDouble(), (q[1] as num).toDouble())], '${a['user_id']}', showEnds: a['show_ends'] == true || a['trace_coupee'] == true);
    final src = a['source'] == null ? 'Porce\u2019run' : (a['source'] == 'sante' ? 'Apple Santé' : 'Health Connect');
    return GestureDetector(
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ActivityPage(id: '${a['id']}'))).then((_) => onBack?.call()),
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
          if (noteSansAvec(a['note']).isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(14, 4, 14, 0), child: Text(noteSansAvec(a['note']), style: const TextStyle(fontSize: 15, height: 1.3))),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: LigneAvec(
              a['note'],
              // proposé sur ses propres sorties, pendant une semaine
              onModifier: onBack == null || a['user_id'] != me?.id || DateTime.now().difference(end).inDays > 7
                  ? null
                  : () async {
                      if (await choisirAvec(context, a)) onBack?.call();
                    },
            ),
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(children: [stat('Distance', '${km2(km)} km'), stat('Allure', km > 0 ? '${fmtPace(sec / km)} /km' : '—'), stat('Temps', fmtTime(sec)), if (((a['elev'] as num?) ?? 0) > 0) stat('Dénivelé', '+${(a['elev'] as num).round()} m')]),
          ),
          const SizedBox(height: 10),
          if (trace.length > 1 || a['photo'] != null)
            SizedBox(
              height: 190,
              child: Row(children: [
                if (trace.length > 1) Expanded(child: IgnorePointer(child: RouteMap(points: trace, height: 190))),
                if (trace.length > 1 && a['photo'] != null) const SizedBox(width: 3),
                if (a['photo'] != null) Expanded(
                    child: estLienVideo('${a['photo']}')
                        ? Container(height: 190, color: kAsphalt, child: const Column(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(Icons.play_circle_fill, color: Colors.white, size: 54), SizedBox(height: 4), Text('Voir la vidéo', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700))]))
                        : Image.network('${a['photo']}', fit: BoxFit.cover, height: 190, errorBuilder: (_, __, ___) => const SizedBox())),
              ]),
            ),
          Row(children: [
            const SizedBox(width: 6),
            TextButton.icon(
              onPressed: a['user_id'] == me?.id ? null : onBravo,
              icon: Text('👏', style: TextStyle(fontSize: 20, color: liked ? null : Colors.black.withValues(alpha: .35))),
              label: Text(kudos == 0 ? 'Bravo' : '$kudos', style: TextStyle(color: liked ? kYellow : kMuted, fontWeight: FontWeight.w700)),
            ),
            TextButton.icon(
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ActivityPage(id: '${a['id']}', focusComment: true))).then((_) => onBack?.call()),
              icon: const Icon(Icons.mode_comment_outlined, color: kMuted, size: 20),
              label: Text(comments.isEmpty ? 'Commenter' : '${comments.length}', style: const TextStyle(color: kMuted, fontWeight: FontWeight.w700)),
            ),
            IconButton(icon: const Icon(Icons.ios_share, color: kMuted, size: 20), onPressed: () => Share.share('${p?.prenom ?? ''} : ${runTitle(start).toLowerCase()} de ${km2(km)} km en ${fmtTime(sec)}${km > 0 ? ' (${fmtPace(sec / km)} /km)' : ''} sur Porce\u2019run 🏃')),
            const Spacer(),
            const Padding(padding: EdgeInsets.only(right: 14), child: Icon(Icons.chevron_right, color: kMuted)),
          ]),
          if (comments.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
              child: Text.rich(TextSpan(children: [
                TextSpan(text: '${people['${comments.last['user_id']}']?.prenom ?? ''} ', style: const TextStyle(fontWeight: FontWeight.w700)),
                TextSpan(text: '${comments.last['body']}'),
              ]), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
            ),
        ]),
      ),
    );
  }
}


/// Tracé qui se dessine (touche la carte pour rejouer)
/// Lecture d'une sortie : un seul repère avance sur la carte, en même temps que sur la courbe d'altitude
class AnimTrace extends StatefulWidget {
  const AnimTrace({super.key, required this.trace, required this.curseur, this.height = 260, this.relief, this.haut = 0});
  final Relief? relief;
  final ValueNotifier<double?> curseur;
  final List<Pt> trace;
  final double height, haut;
  @override
  State<AnimTrace> createState() => _AnimTraceState();
}

class _AnimTraceState extends State<AnimTrace> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(seconds: 10), animationBehavior: AnimationBehavior.preserve);

  @override
  void initState() {
    super.initState();
    c.addListener(() => widget.curseur.value = c.value);
    c.addStatusListener((_) {
      if (mounted) setState(() {});
    });
    widget.curseur.addListener(_doigt);
    c.forward();
  }

  /// Le doigt posé sur la courbe prend la main ; la lecture repartira de là
  void _doigt() {
    final v = widget.curseur.value;
    if (v == null || v == c.value) return;
    c.stop();
    c.value = v;
    setState(() {});
  }

  void joue() {
    if (c.isAnimating) {
      c.stop();
    } else {
      c.forward(from: c.value >= 1 ? 0 : null);
    }
    setState(() {});
  }

  @override
  void dispose() {
    widget.curseur.removeListener(_doigt);
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(children: [
        // la carte ne bouge pas : seuls le trait bleu et sa flèche avancent
        SatMap(points: widget.trace, height: widget.height, haut: widget.haut, relief: widget.relief, progress: c),
        Positioned(
          right: 10,
          bottom: 28,
          child: Material(
            color: kYellow,
            shape: const CircleBorder(),
            elevation: 3,
            child: IconButton(tooltip: c.isAnimating ? 'Pause' : 'Revoir la course', iconSize: 30, icon: Icon(c.isAnimating ? Icons.pause : (c.value >= 1 ? Icons.replay : Icons.play_arrow), color: Colors.white), onPressed: joue),
          ),
        ),
      ]);
}


/// Admin : écrire un message qui part en notification à tous les membres
Future<void> broadcast(BuildContext context) async {
  final t = TextEditingController(), b = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('📣 Message à tout le monde'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: t, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(labelText: 'Titre (facultatif)', hintText: 'Ex. Sortie nocturne samedi')),
        TextField(controller: b, minLines: 3, maxLines: 6, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(labelText: 'Message')),
        const SizedBox(height: 8),
        const Text('Tous les membres reçoivent une notification, et le message reste 24 h en haut des Actus.', style: TextStyle(fontSize: 12, color: kMuted)),
      ]),
      actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Envoyer à tous'))],
    ),
  );
  if (ok != true || b.text.trim().isEmpty) return;
  try {
    await sb.from('announcements').insert({'title': t.text.trim(), 'body': b.text.trim()});
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Message envoyé à tout le monde 📣')));
  } catch (_) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Envoi impossible pour le moment.')));
  }
}


/// Badges humoristiques (avec progression « 2/5 » dans le libellé tant qu'ils sont verrouillés)
List<(String, String, bool)> humorBadges(List r, double km) {
  DateTime end(x) => DateTime.parse('${x['created_at']}').toLocal();
  int sec(x) => (x['seconds'] as num?)?.toInt() ?? 0;
  double k(x) => (x['km'] as num?)?.toDouble() ?? 0;
  DateTime start(x) => end(x).subtract(Duration(seconds: sec(x)));
  (String, String, bool) cnt(String e, String l, int n, int goal) => (e, n >= goal ? l : '$l\n${math.min(n, goal)}/$goal', n >= goal);
  var gap = false, streak = 0, best = 0;
  DateTime? prev;
  final weeks = <int>{};
  for (final x in r) {
    final d = end(x);
    if (prev != null && d.difference(prev).inDays >= 14) gap = true;
    prev = d;
    weeks.add(d.difference(DateTime(2024, 1, 1)).inDays ~/ 7);
  }
  final ws = weeks.toList()..sort();
  for (var i = 0; i < ws.length; i++) {
    streak = i > 0 && ws[i] == ws[i - 1] + 1 ? streak + 1 : 1;
    best = math.max(best, streak);
  }
  final month = <String, double>{};
  for (final x in r) {
    final d = end(x);
    month['${d.year}-${d.month}'] = (month['${d.year}-${d.month}'] ?? 0) + k(x);
  }
  return [
    cnt('🥐', 'Boulangerie ouverte', r.where((x) => end(x).hour * 60 + end(x).minute < 510).length, 1),
    ('🔄', 'Reprise assumée', gap),
    cnt('🇨🇭', 'Régularité suisse', best, 4),
    cnt('🏔', 'Cap des 250 km', km.round(), 250),
    cnt('✈️', 'Mode avion mental', r.where((x) => sec(x) >= 2700).length, 1),
    cnt('🐢', 'Pas pressé, mais là', r.where((x) => k(x) > 0 && sec(x) / k(x) > 420).length, 10),
    cnt('🎟', 'Fidèle au poste', mesSortiesVillage(r).length, 3),
    cnt('❄️', 'Édition d\u2019hiver', r.where((x) => [12, 1, 2].contains(end(x).month)).length, 5),
    cnt('🦉', 'Oiseau de nuit', r.where((x) => start(x).hour >= 21).length, 1),
    cnt('⛪', 'Messe du dimanche', r.where((x) => end(x).weekday == 7).length, 5),
    cnt('💨', 'Fusée de Porcelette', r.where((x) => k(x) >= 5 && sec(x) / k(x) < 330).length, 1),
    cnt('📅', 'Mois de folie', (month.values.fold<double>(0, math.max)).round(), 100),
  ];
}
