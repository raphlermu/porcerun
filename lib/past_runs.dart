import 'package:flutter/material.dart';
import 'data.dart';
import 'look.dart';
import 'main.dart';
import 'posts.dart';
import 'social.dart';
import 'village.dart' show ago;

/// Toutes les sorties précédentes
class PastRunsPage extends StatelessWidget {
  const PastRunsPage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Sorties précédentes', style: TextStyle(fontWeight: FontWeight.w800))),
        body: ListView(padding: const EdgeInsets.all(16), children: [for (final r in pastRuns) PastRunTile(run: r)]),
      );
}

class PastRunTile extends StatelessWidget {
  const PastRunTile({super.key, required this.run, this.onBack});
  final Run run;
  final VoidCallback? onBack;
  @override
  Widget build(BuildContext context) => RunTile(run: run, onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => PastRunPage(run: run))).then((_) => onBack?.call()));
}

/// Souvenir d'une sortie : qui était là, photos et vidéos, commentaires
class PastRunPage extends StatefulWidget {
  const PastRunPage({super.key, required this.run});
  final Run run;
  @override
  State<PastRunPage> createState() => _PastRunPageState();
}

class _PastRunPageState extends State<PastRunPage> {
  final ctl = TextEditingController();
  List<Post> posts = [];
  List<Map<String, dynamic>> coms = [];
  bool busy = false;

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    ctl.dispose();
    super.dispose();
  }

  Future<void> load() async {
    try {
      final p = await loadPosts(runId: widget.run.id);
      if (mounted) setState(() => posts = p);
    } catch (_) {}
    try {
      final c = await sb.from('run_messages').select('user_id,body,created_at').eq('run_id', widget.run.id).order('created_at');
      if (mounted) setState(() => coms = List<Map<String, dynamic>>.from(c));
    } catch (_) {}
  }

  void snack(String t) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  }

  Future<void> commenter() async {
    final t = ctl.text.trim();
    if (t.isEmpty || busy) return;
    setState(() => busy = true);
    try {
      await sb.from('run_messages').insert({'run_id': widget.run.id, 'body': t});
      ctl.clear();
      await load();
    } catch (_) {
      snack(widget.run.joined ? 'Commentaire non envoyé. Réessaie.' : 'Seuls les inscrits à cette sortie peuvent commenter.');
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> publier() async {
    final ok = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => NewPostPage(runLabel: runLabel(widget.run), runId: widget.run.id)));
    if (ok == true) load();
  }

  Future<void> supprimer() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Supprimer cette sortie ?'),
        content: const Text('La sortie et ses commentaires seront effacés pour tout le monde.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')),
          FilledButton(style: FilledButton.styleFrom(backgroundColor: kOrange), onPressed: () => Navigator.pop(c, true), child: const Text('Supprimer')),
        ],
      ),
    );
    if (yes != true) return;
    try {
      final r = await sb.from('runs').delete().eq('id', widget.run.id).select('id');
      if (r.isEmpty) throw Exception();
      pastRuns.removeWhere((x) => x.id == widget.run.id);
      if (mounted) Navigator.pop(context);
    } catch (_) {
      snack('Suppression impossible pour le moment.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.run;
    // si personne n'a touché « Je suis là », on montre les inscrits
    final venus = r.ids.where((i) => checkedIn.contains('${r.id}:$i')).toList();
    final gens = [for (final i in (venus.isEmpty ? r.ids : venus)) if (people[i] != null) people[i]!];
    return Scaffold(
      appBar: AppBar(
        title: Text(r.event ?? 'Sortie de groupe', style: const TextStyle(fontWeight: FontWeight.w800)),
        actions: [if (r.organizer.isNotEmpty && r.organizer == me?.id) IconButton(tooltip: 'Supprimer la sortie', onPressed: supprimer, icon: const Icon(Icons.delete_outline))],
      ),
      body: RefreshIndicator(
        onRefresh: load,
        child: ListView(padding: EdgeInsets.fromLTRB(16, 8, 16, 24 + MediaQuery.paddingOf(context).bottom), children: [
          if (r.photo != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: ClipRRect(borderRadius: BorderRadius.circular(18), child: Image.network(r.photo!, height: 170, width: double.infinity, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox()))),
          Text('${r.long} · ${km1(r.km)} km', style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
          const SizedBox(height: 16),
          SectionTitle(venus.isEmpty ? 'Les inscrits (${gens.length})' : 'Ils étaient là (${gens.length})', Icons.groups),
          const SizedBox(height: 10),
          Wrap(spacing: 14, runSpacing: 12, children: [
            for (final p in gens)
              GestureDetector(
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => PersonPage(p: p))),
                child: SizedBox(width: 62, child: Column(children: [Avatar(p, size: 48), const SizedBox(height: 4), Text(p.prenom, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13))])),
              ),
          ]),
          const SizedBox(height: 20),
          SectionTitle('Photos et vidéos', Icons.photo_library),
          const SizedBox(height: 10),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: kYellow, foregroundColor: Colors.white, minimumSize: const Size(0, 54), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
            onPressed: publier,
            icon: const Icon(Icons.add_a_photo),
            label: const Text('Publier une photo ou une vidéo', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          ),
          if (posts.isEmpty) const Padding(padding: EdgeInsets.only(top: 10), child: Text('Rien pour l’instant. Mets la première photo !', style: TextStyle(color: kMuted))),
          for (final p in posts) Padding(padding: const EdgeInsets.only(top: 12), child: PostCard(key: ValueKey(p.id), p: p, onDeleted: load)),
          const SizedBox(height: 20),
          SectionTitle('Commentaires', Icons.forum),
          const SizedBox(height: 6),
          for (final c in coms)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (people['${c['user_id']}'] != null) Avatar(people['${c['user_id']}']!, size: 36),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${people['${c['user_id']}']?.prenom ?? 'Coureur'} · ${ago(DateTime.parse('${c['created_at']}').toLocal())}', style: const TextStyle(color: kMuted, fontSize: 13, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 2),
                    if ('${c['body']}'.startsWith('[img]'))
                      ClipRRect(borderRadius: BorderRadius.circular(14), child: Image.network('${c['body']}'.substring(5), height: 200, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox()))
                    else
                      Text('${c['body']}', style: const TextStyle(fontSize: 16, height: 1.3)),
                  ]),
                ),
              ]),
            ),
          const SizedBox(height: 8),
          TextField(
            controller: ctl,
            minLines: 1,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              hintText: 'Écrire un commentaire…',
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
              suffixIcon: IconButton(tooltip: 'Envoyer', onPressed: busy ? null : commenter, icon: Icon(Icons.send, color: kYellow)),
            ),
          ),
          const Padding(padding: EdgeInsets.only(top: 8), child: Text('Les inscrits à cette sortie reçoivent une notification pour chaque commentaire ou photo.', style: TextStyle(color: kMuted, fontSize: 13))),
        ]),
      ),
    );
  }
}
