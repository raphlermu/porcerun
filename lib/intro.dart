import 'dart:async';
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

/// Vidéo des nouveautés : seulement ce qui s'ajoute dans cette version.
/// À chaque mise à jour pour tous : remplacer assets/tour/nouveautes.mp4 et changer ce nom (vide : pas de vidéo).
const kVideoNouveautes = 'defi-bilan-accueil';

/// Montrée une fois par version ; true si elle vient de passer
Future<bool> showNouveautesOnce(BuildContext context) async {
  if (kVideoNouveautes.isEmpty) return false;
  try {
    final p = await SharedPreferences.getInstance();
    if (p.getString('video_nouveautes') == kVideoNouveautes || !context.mounted) return false;
    await p.setString('video_nouveautes', kVideoNouveautes);
    if (!context.mounted) return false;
    await showNouveautes(context);
    return true;
  } catch (_) {
    return false;
  }
}

Future<void> showNouveautes(BuildContext context) => Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<bool>(fullscreenDialog: true, builder: (_) => const IntroVideoPage(asset: 'assets/tour/nouveautes.mp4', canSkip: true)));

/// Vidéo « Météo en live », à revoir depuis Préférences › Thème
Future<void> showMeteoVideo(BuildContext context) => Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<bool>(fullscreenDialog: true, builder: (_) => const IntroVideoPage(asset: 'assets/tour/meteo.mp4', canSkip: true)));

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

class _IntroVideoPageState extends State<IntroVideoPage> with WidgetsBindingObserver {
  late final VideoPlayerController c;
  bool ready = false;
  bool done = false;
  bool parti = false;

  Timer? secours;

  /// La présentation se regarde jusqu'au bout ; les autres vidéos se passent d'un appui
  bool get libre => widget.canSkip || done;

  void fermer() {
    if (parti || !libre) return;
    parti = true;
    Navigator.pop(context, true);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    c = VideoPlayerController.asset(widget.asset, videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true));
    c.initialize().then((_) {
      if (!mounted) return;
      setState(() => ready = true);
      c.setVolume(0);
      c.play();
      // jamais bloqué devant l'écran si la lecture se fige
      secours = Timer(c.value.duration + const Duration(seconds: 30), () {
        if (mounted) setState(() => done = true);
      });
    }).catchError((_) {
      if (!mounted || parti) return;
      parti = true;
      Navigator.pop(context, false);
    });
    c.addListener(() {
      final v = c.value;
      if (v.hasError && !done && mounted) setState(() => done = true);
      if (!done && v.isInitialized && v.duration.inMilliseconds > 0 && v.position.inMilliseconds >= v.duration.inMilliseconds - 150) {
        if (mounted) setState(() => done = true);
      }
    });
  }

  // de retour dans l'appli : la vidéo reprend là où elle en était
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed && ready && !done) c.play();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    secours?.cancel();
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
                  onPressed: libre ? fermer : null,
                  child: Text(done ? 'C’est parti !' : widget.canSkip ? 'Passer' : 'Présentation d’une minute…', style: TextStyle(color: libre ? null : Colors.white70, fontWeight: FontWeight.w800, fontSize: 16)),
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
