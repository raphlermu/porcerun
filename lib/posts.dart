import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:video_player/video_player.dart';
import 'data.dart';
import 'securite.dart';
import 'look.dart';
import 'main.dart';
import 'past_runs.dart';
import 'social.dart';
import 'village.dart' show ago;

const maxFichier = 50 * 1024 * 1024; // limite du serveur, par fichier
const _maxMedias = 6;

class Post {
  Post(this.id, this.userId, this.body, this.media, this.runLabel, this.at, this.likes, {this.titre = '', this.runId, this.tags = const [], this.commentaire = false});
  final String titre;
  final String? runId;

  /// Membres identifiés
  final List<String> tags;

  /// Commentaire d'une sortie : visible sur la page de la sortie, pas dans les Actus
  final bool commentaire;
  final String id, userId, body;

  /// (adresse, vidéo ?)
  final List<(String, bool)> media;
  final String? runLabel;
  final DateTime at;
  final Set<String> likes;
}

String runLabel(Run r) => '${r.event ?? 'Sortie de groupe'} · ${r.long}';

/// Publications des 14 derniers jours, la plus récente d'abord ; ou toutes celles d'une sortie
Future<List<Post>> loadPosts({String? runId}) async {
  final since = DateTime.now().subtract(const Duration(days: 14)).toUtc().toIso8601String();
  final q = sb.from('posts').select('id,user_id,body,media,run_label,created_at,post_likes(user_id)');
  final rows = await (runId == null ? q.gte('created_at', since) : q.contains('media', jsonEncode([{'run': runId}]))).order('created_at', ascending: false).limit(60);
  final l = [for (final r in rows) if (!bloques.contains('${r['user_id']}')) _lire(r)];
  return runId == null ? [for (final p in l) if (!p.commentaire) p] : l;
}

/// Dans « media », l'élément sans adresse porte les détails : sortie, titre, membres identifiés
Post _lire(Map<String, dynamic> r) {
  final media = [for (final m in (r['media'] as List? ?? [])) if (m is Map) m];
  final d = media.where((m) => m['url'] == null).firstOrNull ?? const {};
  return Post(
    '${r['id']}',
    '${r['user_id']}',
    '${r['body'] ?? ''}',
    [for (final m in media) if (m['url'] != null) ('${m['url']}', m['video'] == true)],
    r['run_label'] as String?,
    DateTime.parse('${r['created_at']}').toLocal(),
    {for (final l in (r['post_likes'] as List? ?? [])) '${(l as Map)['user_id']}'},
    titre: '${d['titre'] ?? ''}',
    runId: d['run'] as String?,
    tags: [for (final t in (d['tags'] as List? ?? [])) '$t'],
    commentaire: d['com'] == true,
  );
}

/// Commentaire d'une sortie, visible par tous les membres
Future<void> commenterSortie(Run r, String texte) async {
  await sb.from('posts').insert({'body': texte, 'media': [{'run': r.id, 'com': true}], 'run_label': runLabel(r)});
  try {
    await sb.from('run_messages').insert({'run_id': r.id, 'body': '💬 $texte'}); // notification aux inscrits
  } catch (_) {}
}

/// Choisir des membres à identifier
Future<Set<String>?> choisirMembres(BuildContext context, Set<String> deja, {Set<String> sortie = const {}}) {
  final sel = {...deja};
  var q = '';
  final tous = people.values.where((p) => p.id != me?.id).toList()
    ..sort((a, b) {
      final x = sortie.contains(a.id) ? 0 : 1, y = sortie.contains(b.id) ? 0 : 1;
      return x != y ? x - y : a.full.toLowerCase().compareTo(b.full.toLowerCase());
    });
  final autres = sortie.where((i) => i != me?.id && people[i] != null).toSet();
  return showModalBottomSheet<Set<String>>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => StatefulBuilder(
      builder: (c, maj) {
        final l = [for (final p in tous) if (q.isEmpty || p.full.toLowerCase().contains(q)) p];
        return Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom),
          child: SizedBox(
            height: MediaQuery.sizeOf(c).height * .72,
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextField(onChanged: (v) => maj(() => q = v.trim().toLowerCase()), decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: 'Chercher un membre', border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)))),
              ),
              if (autres.isNotEmpty && q.isEmpty)
                ListTile(tileColor: Colors.transparent, leading: Icon(Icons.groups, color: kYellow), title: Text('Tous les inscrits à la sortie (${autres.length})', style: const TextStyle(fontWeight: FontWeight.w800)), onTap: () => maj(() => sel.addAll(autres))),
              Expanded(
                child: ListView(children: [
                  for (final p in l)
                    CheckboxListTile(
                      tileColor: Colors.transparent,
                      activeColor: kYellow,
                      value: sel.contains(p.id),
                      onChanged: (v) => maj(() => v == true ? sel.add(p.id) : sel.remove(p.id)),
                      secondary: Avatar(p, size: 38),
                      title: Text(p.full, style: const TextStyle(fontWeight: FontWeight.w600)),
                    ),
                ]),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton(style: FilledButton.styleFrom(backgroundColor: kYellow, foregroundColor: Colors.white, minimumSize: const Size(0, 52)), onPressed: () => Navigator.pop(c, sel), child: Text(sel.isEmpty ? 'Personne' : 'Identifier ${sel.length} personne${sel.length > 1 ? 's' : ''}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
                  ),
                ),
              ),
            ]),
          ),
        );
      },
    ),
  );
}

bool estVideo(XFile x) {
  if (x.mimeType?.startsWith('video') ?? false) return true;
  return const {'mov', 'mp4', 'm4v', '3gp', 'webm', 'mkv', 'avi'}.contains(x.path.split('.').last.toLowerCase());
}

/// Même question pour un fichier déjà en ligne
bool estLienVideo(String url) => const {'mov', 'mp4', 'm4v', '3gp', 'webm', 'mkv', 'avi'}.contains(url.split('?').first.split('.').last.toLowerCase());

/// Écrire une publication : un mot, des photos, des vidéos. Renvoie true si c'est publié.
class NewPostPage extends StatefulWidget {
  const NewPostPage({super.key, this.runLabel, this.runId});

  /// Si renseigné : la publication est rangée avec la sortie et les inscrits sont prévenus
  final String? runId;

  /// Sortie concernée, ex. « Sortie nocturne · lundi 28 décembre »
  final String? runLabel;
  @override
  State<NewPostPage> createState() => _NewPostPageState();
}

class _NewPostPageState extends State<NewPostPage> {
  final ctl = TextEditingController(), titre = TextEditingController();
  final files = <XFile>[];
  Set<String> tags = {};

  /// Inscrits de la sortie liée
  Set<String> get inscrits => {for (final r in [...runs, ...pastRuns]) if (r.id == widget.runId) ...r.ids};
  bool busy = false;
  String etat = '';

  bool get vide => ctl.text.trim().isEmpty && titre.text.trim().isEmpty && files.isEmpty;

  void snack(String t) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  }

  Future<void> ajoute(Future<List<XFile>> Function() choisir) async {
    try {
      final l = await choisir();
      for (final x in l) {
        if (files.length >= _maxMedias) {
          snack('$_maxMedias photos et vidéos maximum.');
          break;
        }
        if (await x.length() > maxFichier) {
          snack('Vidéo trop lourde (50 Mo maximum). Raccourcis-la dans Photos, puis réessaie.');
          continue;
        }
        files.add(x);
      }
    } catch (_) {
      snack('Impossible d’ouvrir tes photos. Vérifie l’autorisation dans les réglages.');
    }
    if (mounted) setState(() {});
  }

  Future<void> publier() async {
    FocusScope.of(context).unfocus();
    setState(() => busy = true);
    final store = sb.storage.from('posts');
    final envoyes = <String>[];
    try {
      final media = <Map<String, dynamic>>[];
      for (var i = 0; i < files.length; i++) {
        setState(() => etat = 'Envoi ${i + 1} sur ${files.length}…');
        final x = files[i], video = estVideo(x);
        final ext = x.path.contains('.') ? x.path.split('.').last.toLowerCase() : (video ? 'mp4' : 'jpg');
        final type = video
            ? (ext == 'mov' ? 'video/quicktime' : ext == 'webm' ? 'video/webm' : ext == '3gp' ? 'video/3gpp' : 'video/mp4')
            : (ext == 'png' ? 'image/png' : ext == 'webp' ? 'image/webp' : ext == 'gif' ? 'image/gif' : ext == 'heic' ? 'image/heic' : 'image/jpeg');
        final path = '${me!.id}/${DateTime.now().millisecondsSinceEpoch}_${i}_${alea()}.$ext';
        await store.upload(path, File(x.path), fileOptions: FileOptions(contentType: type));
        envoyes.add(path);
        media.add({'url': store.getPublicUrl(path), 'video': video});
      }
      if (mounted) setState(() => etat = 'Publication…');
      final nb = media.length;
      final t = titre.text.trim();
      if (widget.runId != null || t.isNotEmpty || tags.isNotEmpty) {
        media.add({if (widget.runId != null) 'run': widget.runId, if (t.isNotEmpty) 'titre': t, if (tags.isNotEmpty) 'tags': tags.toList()});
      }
      await sb.from('posts').insert({'body': ctl.text.trim(), 'media': media, 'run_label': widget.runLabel});
      if (widget.runId != null) {
        try {
          await sb.from('run_messages').insert({'run_id': widget.runId, 'body': nb == 0 ? '📝 J’ai publié un mot sur la sortie dans les Actus' : '📸 J’ai publié des photos de la sortie dans les Actus'});
        } catch (_) {}
      }
      // les inscrits de la sortie sont déjà prévenus : un message aux autres membres identifiés
      final prevenus = widget.runId == null ? const <String>{} : inscrits;
      for (final id in tags.difference(prevenus)) {
        try {
          await sb.from('messages').insert({'to_id': id, 'body': '📸 Je t’ai identifié dans une publication${t.isEmpty ? '' : ' : « $t »'}. Regarde dans les Actus !'});
        } catch (_) {}
      }
      if (!mounted) return;
      snack('Publié dans les Actus 🎉');
      Navigator.pop(context, true);
      return;
    } on StorageException catch (e) {
      snack(e.statusCode == '404' || e.message.contains('Bucket not found') ? 'Les publications ne sont pas encore activées sur le serveur.' : 'Envoi impossible : ${e.message}');
    } on PostgrestException catch (e) {
      snack(e.code == '42P01' || e.code == 'PGRST205' ? 'Les publications ne sont pas encore activées sur le serveur.' : 'Publication impossible pour le moment.');
    } catch (_) {
      snack('Envoi impossible. Vérifie ta connexion et réessaie : ton texte est gardé.');
    }
    if (envoyes.isNotEmpty) {
      try {
        await store.remove(envoyes);
      } catch (_) {}
    }
    if (mounted) {
      setState(() {
        busy = false;
        etat = '';
      });
    }
  }

  Future<void> quitter() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Abandonner la publication ?'),
        actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Continuer')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Abandonner'))],
      ),
    );
    if (ok == true && mounted) Navigator.pop(context);
  }

  @override
  void dispose() {
    ctl.dispose();
    titre.dispose();
    super.dispose();
  }

  Widget bouton(IconData i, String t, VoidCallback f) => Expanded(
        child: OutlinedButton(
          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 64), padding: const EdgeInsets.symmetric(horizontal: 4), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
          onPressed: busy ? null : f,
          child: Column(mainAxisSize: MainAxisSize.min, children: [Icon(i), const SizedBox(height: 3), Text(t, style: const TextStyle(fontWeight: FontWeight.w700))]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final pick = ImagePicker();
    return PopScope(
      canPop: vide && !busy,
      onPopInvokedWithResult: (did, _) {
        if (!did && !busy) quitter();
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Publier', style: TextStyle(fontWeight: FontWeight.w800))),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          if (widget.runLabel != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(children: [Icon(Icons.directions_run, color: kYellow), const SizedBox(width: 8), Expanded(child: Text(widget.runLabel!, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)))]),
            ),
          TextField(
            controller: titre,
            enabled: !busy,
            maxLength: 80,
            onChanged: (_) => setState(() {}),
            textCapitalization: TextCapitalization.sentences,
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
            decoration: InputDecoration(hintText: 'Titre (facultatif)', counterText: '', border: OutlineInputBorder(borderRadius: BorderRadius.circular(16))),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: ctl,
            enabled: !busy,
            minLines: 3,
            maxLines: 10,
            maxLength: 1000,
            onChanged: (_) => setState(() {}),
            textCapitalization: TextCapitalization.sentences,
            style: const TextStyle(fontSize: 17),
            decoration: InputDecoration(hintText: 'Description : raconte la sortie, écris ce que tu veux…', border: OutlineInputBorder(borderRadius: BorderRadius.circular(16))),
          ),
          const SizedBox(height: 6),
          Row(children: [
            bouton(Icons.photo_library, 'Photos, vidéos', () => ajoute(() => pick.pickMultipleMedia(maxWidth: 1600, maxHeight: 1600, imageQuality: 78))),
            const SizedBox(width: 8),
            bouton(Icons.photo_camera, 'Photo', () => ajoute(() async {
                  final x = await pick.pickImage(source: ImageSource.camera, maxWidth: 1600, maxHeight: 1600, imageQuality: 78);
                  return [if (x != null) x];
                })),
            const SizedBox(width: 8),
            bouton(Icons.videocam, 'Filmer', () => ajoute(() async {
                  final x = await pick.pickVideo(source: ImageSource.camera, maxDuration: const Duration(seconds: 30));
                  return [if (x != null) x];
                })),
          ]),
          if (files.isNotEmpty) ...[
            const SizedBox(height: 14),
            SizedBox(
              height: 130,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: files.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (_, i) => Stack(children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: estVideo(files[i])
                        ? Container(width: 130, height: 130, color: const Color(0xFF2A2D32), child: const Column(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(Icons.videocam, color: Colors.white, size: 36), Text('Vidéo', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700))]))
                        : Image.file(File(files[i].path), width: 130, height: 130, fit: BoxFit.cover, cacheWidth: 400),
                  ),
                  Positioned(
                    right: 2,
                    top: 2,
                    child: IconButton.filled(
                      tooltip: 'Retirer',
                      style: IconButton.styleFrom(backgroundColor: Colors.black54, foregroundColor: Colors.white),
                      onPressed: busy ? null : () => setState(() => files.removeAt(i)),
                      icon: const Icon(Icons.close, size: 20),
                    ),
                  ),
                ]),
              ),
            ),
          ],
          const SizedBox(height: 12),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 52), alignment: Alignment.centerLeft, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
            onPressed: busy
                ? null
                : () async {
                    final s = await choisirMembres(context, tags, sortie: inscrits);
                    if (s != null && mounted) setState(() => tags = s);
                  },
            icon: const Icon(Icons.person_add_alt_1),
            label: Text(tags.isEmpty ? 'Identifier des membres' : 'Avec ${[for (final i in tags) people[i]?.prenom ?? ''].join(', ')}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
          ),
          if (tags.isNotEmpty) const Padding(padding: EdgeInsets.only(top: 4, left: 4), child: Text('Ils seront prévenus par un message.', style: TextStyle(color: kMuted, fontSize: 13))),
          const SizedBox(height: 18),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: kYellow, foregroundColor: Colors.white, minimumSize: const Size(0, 54)),
            onPressed: busy || vide ? null : publier,
            icon: busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send),
            label: Text(busy ? etat : 'Publier', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
          ),
          Padding(padding: const EdgeInsets.only(top: 10), child: Text('${widget.runId == null ? 'Visible par tous les membres dans les Actus pendant 14 jours.' : 'Visible par tous les membres dans les Actus pendant 14 jours, et toujours sur la page de la sortie.'} Demande leur accord aux personnes qu’on reconnaît sur tes photos.', style: const TextStyle(color: kMuted, fontSize: 13, height: 1.3))),
        ]),
      ),
    );
  }
}

/// Une publication dans les Actus
class PostCard extends StatefulWidget {
  const PostCard({super.key, required this.p, required this.onDeleted, this.lien = true});

  /// Toucher le nom de la sortie ouvre sa page
  final bool lien;
  final Post p;
  final VoidCallback onDeleted;
  @override
  State<PostCard> createState() => _PostCardState();
}

class _PostCardState extends State<PostCard> {
  int page = 0;

  Future<void> bravo() async {
    final id = me?.id, l = widget.p.likes;
    if (id == null) return;
    final avait = l.contains(id);
    setState(() => avait ? l.remove(id) : l.add(id));
    try {
      if (avait) {
        await sb.from('post_likes').delete().eq('post_id', widget.p.id).eq('user_id', id);
      } else {
        await sb.from('post_likes').insert({'post_id': widget.p.id});
      }
    } catch (_) {
      if (mounted) setState(() => avait ? l.add(id) : l.remove(id));
    }
  }

  Future<void> supprimer() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Supprimer cette publication ?'),
        content: const Text('Personne ne la verra plus.'),
        actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')), FilledButton(style: FilledButton.styleFrom(backgroundColor: kOrange), onPressed: () => Navigator.pop(c, true), child: const Text('Supprimer'))],
      ),
    );
    if (ok != true) return;
    try {
      final r = await sb.from('posts').delete().eq('id', widget.p.id).select('id');
      if (r.isEmpty) throw Exception();
      try {
        await sb.storage.from('posts').remove([for (final m in widget.p.media) Uri.decodeFull(m.$1.split('/posts/').last)]);
      } catch (_) {}
      widget.onDeleted();
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Suppression impossible pour le moment.')));
    }
  }

  Widget media((String, bool) m) => m.$2
      ? PostVideo(url: m.$1)
      : GestureDetector(
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => _PhotoPage(m.$1))),
          child: Image.network(m.$1, width: double.infinity, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const Center(child: Icon(Icons.broken_image_outlined, color: kMuted, size: 40))),
        );

  @override
  Widget build(BuildContext context) {
    final p = widget.p, u = people[p.userId], aime = p.likes.contains(me?.id);
    final sortie = [...runs, ...pastRuns].where((r) => r.id == p.runId).firstOrNull;
    final avec = [for (final i in p.tags) if (people[i] != null) people[i]!];
    if (bloques.contains(p.userId)) return const SizedBox.shrink();
    return Glass(
      padding: EdgeInsets.zero,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 4, 6),
          child: Row(children: [
            if (u != null) Avatar(u, size: 40),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(u?.full ?? '', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                Text(ago(p.at), style: const TextStyle(color: kMuted, fontSize: 13)),
              ]),
            ),
            if (p.userId == me?.id || me?.admin == true) IconButton(tooltip: 'Supprimer', onPressed: supprimer, icon: const Icon(Icons.delete_outline, color: kMuted)),
            MenuMembre(userId: p.userId, genre: 'publication', cible: p.id, extrait: p.body, couleur: kMuted, onChange: () => setState(() {})),
          ]),
        ),
        if (p.runLabel != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: sortie == null || !widget.lien ? null : () => Navigator.push(context, MaterialPageRoute(builder: (_) => PastRunPage(run: sortie))),
              child: Row(children: [Icon(Icons.directions_run, color: kYellow, size: 18), const SizedBox(width: 6), Expanded(child: Text(p.runLabel!, style: TextStyle(color: kYellow, fontWeight: FontWeight.w800))), if (sortie != null && widget.lien) Icon(Icons.chevron_right, color: kYellow)]),
            ),
          ),
        if (p.titre.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(14, 0, 14, 6), child: Text(p.titre, style: const TextStyle(fontSize: 20, height: 1.2, fontWeight: FontWeight.w800))),
        if (p.body.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(14, 0, 14, 10), child: Text(p.body, style: const TextStyle(fontSize: 16, height: 1.35))),
        if (avec.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
            child: Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              const Text('Avec', style: TextStyle(color: kMuted, fontWeight: FontWeight.w600)),
              for (final x in avec)
                GestureDetector(
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => PersonPage(p: x))),
                  child: Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5), decoration: BoxDecoration(color: kYellow.withValues(alpha: .14), borderRadius: BorderRadius.circular(99)), child: Text(x.prenom, style: const TextStyle(fontWeight: FontWeight.w700))),
                ),
            ]),
          ),
        if (p.media.isNotEmpty)
          SizedBox(
            height: 320,
            child: Stack(children: [
              PageView(onPageChanged: (i) => setState(() => page = i), children: [for (final m in p.media) media(m)]),
              if (p.media.length > 1)
                Positioned(right: 10, top: 10, child: Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4), decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(99)), child: Text('${page + 1} / ${p.media.length}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)))),
            ]),
          ),
        TextButton.icon(
          onPressed: bravo,
          icon: Text('👏', style: TextStyle(fontSize: 20, color: aime ? null : Colors.black.withValues(alpha: .35))),
          label: Text(p.likes.isEmpty ? 'Bravo' : '${p.likes.length}', style: TextStyle(color: aime ? kYellow : kMuted, fontWeight: FontWeight.w700)),
        ),
      ]),
    );
  }
}

class _PhotoPage extends StatelessWidget {
  const _PhotoPage(this.url);
  final String url;
  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white),
        body: SizedBox.expand(child: InteractiveViewer(maxScale: 5, child: Image.network(url, fit: BoxFit.contain))),
      );
}

/// Vidéo d'une publication : on touche pour lire ou mettre en pause
class PostVideo extends StatefulWidget {
  const PostVideo({super.key, required this.url});
  final String url;
  @override
  State<PostVideo> createState() => _PostVideoState();
}

class _PostVideoState extends State<PostVideo> {
  late final VideoPlayerController c = VideoPlayerController.networkUrl(Uri.parse(widget.url));
  bool erreur = false;

  @override
  void initState() {
    super.initState();
    c.initialize().then((_) {
      if (mounted) setState(() {});
    }).catchError((_) {
      if (mounted) setState(() => erreur = true);
    });
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  void touche() {
    if (!c.value.isInitialized) return;
    if (c.value.isPlaying) {
      c.pause();
    } else {
      if (c.value.position >= c.value.duration) c.seekTo(Duration.zero);
      c.play();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (erreur) return Container(color: Colors.black, alignment: Alignment.center, child: const Text('Vidéo illisible sur ce téléphone', style: TextStyle(color: Colors.white)));
    return Semantics(
      button: true,
      label: 'Lire ou mettre en pause la vidéo',
      child: GestureDetector(
        onTap: touche,
        child: Container(
          color: Colors.black,
          child: ValueListenableBuilder<VideoPlayerValue>(
            valueListenable: c,
            builder: (_, v, __) => Stack(alignment: Alignment.center, children: [
              if (v.isInitialized) Center(child: AspectRatio(aspectRatio: v.aspectRatio, child: VideoPlayer(c))),
              if (!v.isInitialized || v.isBuffering && v.isPlaying) const CircularProgressIndicator(color: Colors.white),
              if (v.isInitialized && !v.isPlaying) Container(width: 68, height: 68, decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle), child: const Icon(Icons.play_arrow, color: Colors.white, size: 44)),
              if (v.isInitialized) Positioned(left: 0, right: 0, bottom: 0, child: VideoProgressIndicator(c, allowScrubbing: true, colors: VideoProgressColors(playedColor: kYellow))),
            ]),
          ),
        ),
      ),
    );
  }
}
