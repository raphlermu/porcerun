import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:record/record.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:video_player/video_player.dart';
import 'data.dart';
import 'look.dart';
import 'main.dart';
import 'social.dart';
import 'robot.dart';

const _titreVocal = '🎤 Message vocal';

bool estVocal(String t) => t.startsWith(_titreVocal) && t.contains('https://');
String urlVocal(String t) => t.substring(t.indexOf('https://')).trim();

/// Texte court d'un message pour les listes et les bandeaux
String apercu(String t) => t.startsWith('[img]') ? '📷 Photo' : (estVocal(t) ? _titreVocal : t);

/// L'adresse est placée après 180 caractères : la notification s'arrête avant et n'affiche que le titre
String corpsVocal(String url) => '${_titreVocal.padRight(181)}$url';

/// Lit un vocal jusqu'au bout, sans couper la musique du téléphone
Future<void> lireVocal(String url) async {
  final c = VideoPlayerController.networkUrl(Uri.parse(url), videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true, allowBackgroundPlayback: true));
  try {
    await c.initialize().timeout(const Duration(seconds: 10));
    final fin = Completer<void>();
    c.addListener(() {
      final v = c.value;
      if (!fin.isCompleted && (v.hasError || v.isCompleted)) fin.complete();
    });
    await c.play();
    await fin.future.timeout(c.value.duration + const Duration(seconds: 4), onTimeout: () {});
  } finally {
    await c.dispose();
  }
}

/// Bouton de lecture d'un vocal (discussion)
class VocalPlayer extends StatefulWidget {
  const VocalPlayer({super.key, required this.url, required this.color});
  final String url;
  final Color color;
  @override
  State<VocalPlayer> createState() => _VocalPlayerState();
}

class _VocalPlayerState extends State<VocalPlayer> {
  VideoPlayerController? c;
  bool charge = false, erreur = false;

  Future<void> touche() async {
    final p = c;
    if (p != null) {
      if (p.value.isPlaying) {
        await p.pause();
      } else {
        if (p.value.position >= p.value.duration) await p.seekTo(Duration.zero);
        await p.play();
      }
      return;
    }
    if (charge) return;
    setState(() {
      charge = true;
      erreur = false;
    });
    final n = VideoPlayerController.networkUrl(Uri.parse(widget.url));
    try {
      await n.initialize().timeout(const Duration(seconds: 10));
      if (!mounted) {
        n.dispose();
        return;
      }
      n.addListener(() {
        if (mounted) setState(() {});
      });
      setState(() => c = n);
      await n.play();
    } catch (_) {
      n.dispose();
      if (mounted) setState(() => erreur = true);
    }
    if (mounted) setState(() => charge = false);
  }

  @override
  void dispose() {
    c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final v = c?.value;
    return InkWell(
      onTap: touche,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        charge ? SizedBox(width: 30, height: 30, child: CircularProgressIndicator(strokeWidth: 2.5, color: widget.color)) : Icon(v?.isPlaying == true ? Icons.pause_circle : Icons.play_circle, size: 34, color: widget.color),
        const SizedBox(width: 8),
        Text(erreur ? 'Lecture impossible' : (v == null ? 'Message vocal' : 'Message vocal · ${v.duration.inSeconds} s'), style: TextStyle(color: widget.color, fontWeight: FontWeight.w700, fontSize: 15.5)),
      ]),
    );
  }
}

/// Encourager une ou plusieurs personnes en pleine course : phrase toute faite, texte ou vocal
Future<void> encouragerTous(BuildContext context, List<Profile> qui) async {
  if (qui.isEmpty) return;
  final n = await showModalBottomSheet<int>(context: context, isScrollControlled: true, showDragHandle: true, builder: (_) => _Encourager(qui));
  if (n == null || !context.mounted) return;
  if (n > 0) gagneRobot('casque');
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(n == 0 ? 'Encouragement non envoyé. Réessaie.' : qui.length == 1 ? 'Encouragement envoyé à ${qui.first.prenom} 🎉' : 'Encouragement envoyé à $n personne${n > 1 ? 's' : ''} 🎉')));
}

class _Encourager extends StatefulWidget {
  const _Encourager(this.qui);
  final List<Profile> qui;
  @override
  State<_Encourager> createState() => _EncouragerState();
}

class _EncouragerState extends State<_Encourager> {
  static const maxSec = 20;
  final ctl = TextEditingController();
  final rec = AudioRecorder();
  Timer? t;
  int sec = 0;
  bool enregistre = false, busy = false;
  String? fichier;

  @override
  void dispose() {
    t?.cancel();
    ctl.dispose();
    rec.dispose();
    super.dispose();
  }

  void snack(String s) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
  }

  Future<void> micro() async {
    if (busy) return;
    if (enregistre) return arreter();
    try {
      if (!await rec.hasPermission()) {
        snack('Autorise le micro dans les réglages du téléphone.');
        return;
      }
      final path = '${Directory.systemTemp.path}/vocal_${DateTime.now().millisecondsSinceEpoch}.m4a';
      await rec.start(const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 64000, numChannels: 1), path: path);
      if (!mounted) return;
      setState(() {
        enregistre = true;
        fichier = null;
        sec = 0;
      });
      t = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() => sec++);
        if (sec >= maxSec) arreter();
      });
    } catch (_) {
      snack('Enregistrement impossible.');
    }
  }

  Future<void> arreter() async {
    t?.cancel();
    if (!enregistre) return;
    setState(() => enregistre = false);
    try {
      final p = await rec.stop();
      if (mounted) setState(() => fichier = p);
    } catch (_) {
      snack('Enregistrement impossible.');
    }
  }

  Future<void> envoyer(String corps) async {
    var n = 0;
    for (final p in widget.qui) {
      try {
        await sb.from('messages').insert({'from_id': me!.id, 'to_id': p.id, 'body': corps});
        n++;
      } catch (_) {}
    }
    if (mounted) Navigator.pop(context, n);
  }

  Future<void> texte(String s) async {
    if (s.trim().isEmpty || busy) return;
    setState(() => busy = true);
    await envoyer('📣 ${s.trim()}');
  }

  Future<void> vocal() async {
    final f = fichier;
    if (f == null || busy) return;
    setState(() => busy = true);
    try {
      final path = '${me!.id}/vocal_${DateTime.now().millisecondsSinceEpoch}_${math.Random().nextInt(1 << 32)}.m4a';
      // un .m4a est un fichier MP4 sans image : c'est le type que l'espace de rangement accepte
      await sb.storage.from('posts').upload(path, File(f), fileOptions: const FileOptions(contentType: 'video/mp4'));
      await envoyer(corpsVocal(sb.storage.from('posts').getPublicUrl(path)));
    } catch (_) {
      if (mounted) setState(() => busy = false);
      snack('Vocal non envoyé. Vérifie ta connexion et réessaie.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final seul = widget.qui.length == 1;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, MediaQuery.viewInsetsOf(context).bottom + 16),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(seul ? 'Encourager ${widget.qui.first.prenom}' : 'Encourager les ${widget.qui.length} coureurs', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            const SizedBox(height: 2),
            const Text('Le message est lu à voix haute pendant la course 🎧', style: TextStyle(color: kMuted, fontSize: 15)),
            const SizedBox(height: 14),
            Wrap(spacing: 8, runSpacing: 4, children: [
              for (final s in [seul ? 'Allez ${widget.qui.first.prenom} ! 💪' : 'Allez tout le monde ! 💪', 'Lâche rien !', 'Tu gères 🔥', 'Plus que quelques km !'])
                ActionChip(label: Text(s, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)), onPressed: busy ? null : () => texte(s)),
            ]),
            const SizedBox(height: 10),
            TextField(
              controller: ctl,
              enabled: !busy,
              textCapitalization: TextCapitalization.sentences,
              onSubmitted: texte,
              decoration: InputDecoration(
                hintText: 'Écris ton message…',
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
                suffixIcon: IconButton(tooltip: 'Envoyer', icon: Icon(Icons.send, color: kYellow), onPressed: busy ? null : () => texte(ctl.text)),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: enregistre ? const Color(0xFFD32F2F) : (fichier == null ? kYellow : kAsphalt), foregroundColor: Colors.white, minimumSize: const Size(0, 56)),
                onPressed: busy ? null : micro,
                icon: Icon(enregistre ? Icons.stop : Icons.mic, size: 28),
                label: Text(enregistre ? 'Arrêter · $sec s sur $maxSec' : (fichier == null ? 'Enregistrer un vocal' : 'Recommencer le vocal'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              ),
            ),
            if (fichier != null && !enregistre) ...[
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: kYellow, foregroundColor: Colors.white, minimumSize: const Size(0, 56)),
                  onPressed: busy ? null : vocal,
                  icon: busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white)) : const Icon(Icons.send),
                  label: Text(busy ? 'Envoi…' : 'Envoyer le vocal ($sec s)', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                ),
              ),
            ],
          ]),
        ),
      ),
    );
  }
}

/// Bandeau de l'accueil : qui court en ce moment
class LiveBanner extends StatelessWidget {
  const LiveBanner({super.key});

  Future<void> ouvrir(BuildContext context, List<Profile> l) async {
    if (l.length == 1) return encouragerTous(context, l);
    final choix = await showModalBottomSheet<List<Profile>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * .7),
          child: ListView(shrinkWrap: true, children: [
            ListTile(tileColor: Colors.transparent, leading: Icon(Icons.groups, color: kYellow, size: 34), title: const Text('Encourager tout le monde', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17)), trailing: const Icon(Icons.chevron_right), onTap: () => Navigator.pop(c, l)),
            for (final p in l) ListTile(tileColor: Colors.transparent, leading: Avatar(p, size: 40), title: Text(p.full, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)), trailing: const Icon(Icons.chevron_right), onTap: () => Navigator.pop(c, [p])),
          ]),
        ),
      ),
    );
    if (choix != null && context.mounted) await encouragerTous(context, choix);
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<List<Profile>>(
        valueListenable: enCourse,
        builder: (_, l, __) {
          if (l.isEmpty) return const SizedBox.shrink();
          final noms = l.length == 1 ? '${l.first.prenom} court en ce moment' : l.length == 2 ? '${l[0].prenom} et ${l[1].prenom} courent en ce moment' : '${l.length} personnes courent en ce moment';
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Material(
              color: const Color(0xFF1D6B45),
              borderRadius: BorderRadius.circular(20),
              child: InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () => ouvrir(context, l),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(children: [
                    const Icon(Icons.campaign, color: Colors.white, size: 34),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(noms, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 17)),
                        const Text('Encourage par écrit ou en vocal', style: TextStyle(color: Colors.white, fontSize: 15)),
                      ]),
                    ),
                    const Icon(Icons.chevron_right, color: Colors.white),
                  ]),
                ),
              ),
            ),
          );
        },
      );
}
