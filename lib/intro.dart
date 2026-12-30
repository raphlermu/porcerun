import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';
import 'main.dart' show kOrange;
import 'tour.dart';

/// Vidéo de présentation de la grande mise à jour, montrée une fois à chacun (changer 'v2' pour la remontrer)
/// Renvoie true si la vidéo vient d'être vue en entier
Future<bool> showIntroOnce(BuildContext context) async {
  try {
    final p = await SharedPreferences.getInstance();
    if (p.getString('intro_seen') == 'v2') return false;
    if (!context.mounted) return false;
    final ok = await Navigator.of(context, rootNavigator: true).push<bool>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => const IntroVideoPage()));
    if (ok == true) {
      await p.setString('intro_seen', 'v2');
      return true;
    } else if (context.mounted) {
      // lecture impossible : on montre le diaporama
      await showTourOnce(context);
    }
  } catch (_) {}
  return false;
}

/// Vidéo « Créer ma boucle », montrée une seule fois ; on peut la passer
Future<void> showBoucleVideoOnce(BuildContext context) async {
  try {
    final p = await SharedPreferences.getInstance();
    if (p.getString('boucle_video') == 'v1' || !context.mounted) return;
    await p.setString('boucle_video', 'v1');
    if (context.mounted) await showBoucleVideo(context);
  } catch (_) {}
}

Future<void> showBoucleVideo(BuildContext context) => Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<bool>(fullscreenDialog: true, builder: (_) => const IntroVideoPage(asset: 'assets/tour/boucle.mp4', canSkip: true)));

class IntroVideoPage extends StatefulWidget {
  const IntroVideoPage({super.key, this.asset = 'assets/tour/presentation.mp4', this.canSkip = false});
  final String asset;
  final bool canSkip;
  @override
  State<IntroVideoPage> createState() => _IntroVideoPageState();
}

class _IntroVideoPageState extends State<IntroVideoPage> {
  late final VideoPlayerController c;
  bool ready = false;
  bool done = false;
  bool parti = false;

  /// Un appui n'importe où, ou le bouton, ferme la vidéo (une seule fois)
  void fermer() {
    if (parti) return;
    parti = true;
    Navigator.pop(context, true);
  }

  @override
  void initState() {
    super.initState();
    c = VideoPlayerController.asset(widget.asset, videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true));
    c.initialize().then((_) {
      if (!mounted) return;
      setState(() => ready = true);
      c.setVolume(0);
      c.play();
    }).catchError((_) {
      if (!mounted || parti) return;
      parti = true;
      Navigator.pop(context, false);
    });
    c.addListener(() {
      final v = c.value;
      if (!done && v.isInitialized && v.duration.inMilliseconds > 0 && v.position.inMilliseconds >= v.duration.inMilliseconds - 150) {
        if (mounted) setState(() => done = true);
      }
    });
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: widget.canSkip,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: fermer,
          child: SafeArea(
          child: Column(children: [
            Expanded(
              child: Center(
                child: ready
                    ? AspectRatio(aspectRatio: c.value.aspectRatio, child: VideoPlayer(c))
                    : const CircularProgressIndicator(color: kOrange),
              ),
            ),
            if (ready) VideoProgressIndicator(c, allowScrubbing: false, colors: const VideoProgressColors(playedColor: kOrange, bufferedColor: Colors.white24, backgroundColor: Colors.white12)),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 14, 24, 18),
              child: SizedBox(
                width: double.infinity,
                height: 52,
                child: FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: kOrange, disabledBackgroundColor: Colors.white12),
                  onPressed: fermer,
                  child: Text(done ? 'C’est parti !' : 'Passer', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                ),
              ),
            ),
          ]),
        ),
        ),
      ),
    );
  }
}
