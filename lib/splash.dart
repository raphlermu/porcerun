import 'dart:async';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

final _splashEnd = Completer<void>();

/// Se termine quand la vidéo de lancement a disparu : aucune fenêtre ne doit s'ouvrir avant
Future<void> get splashDone => _splashEnd.future.timeout(const Duration(seconds: 15), onTimeout: () {});

/// Vidéo de lancement (6 s)
class SplashGate extends StatefulWidget {
  const SplashGate({super.key, required this.child});
  final Widget child;
  @override
  State<SplashGate> createState() => _SplashGateState();
}

class _SplashGateState extends State<SplashGate> {
  VideoPlayerController? c;
  bool ready = false;
  bool fade = false;
  bool show = true;
  Timer? guard;

  @override
  void initState() {
    super.initState();
    guard = Timer(const Duration(seconds: 4), () {
      if (!ready) finish();
    });
    try {
      final v = VideoPlayerController.asset('assets/tour/splash.mp4', videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true));
      c = v;
      v.initialize().then((_) {
        if (!mounted || fade) return;
        v.setVolume(0);
        v.play();
        setState(() => ready = true);
      }).catchError((_) => finish());
      v.addListener(() {
        final x = v.value;
        if (x.isInitialized && x.duration.inMilliseconds > 0 && x.position.inMilliseconds >= x.duration.inMilliseconds - 120) finish();
      });
    } catch (_) {
      show = false;
      if (!_splashEnd.isCompleted) _splashEnd.complete();
    }
  }

  void finish() {
    if (!mounted || fade) return;
    setState(() => fade = true);
    Future.delayed(const Duration(milliseconds: 380), () {
      if (mounted) setState(() => show = false);
      if (!_splashEnd.isCompleted) _splashEnd.complete();
    });
  }

  @override
  void dispose() {
    guard?.cancel();
    c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final v = c;
    return Stack(children: [
      widget.child,
      if (show)
        Positioned.fill(
          child: IgnorePointer(
            ignoring: fade,
            child: AnimatedOpacity(
              opacity: fade ? 0 : 1,
              duration: const Duration(milliseconds: 350),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: finish, // un appui ferme la vidéo
                child: ColoredBox(
                  color: const Color(0xFFEC6A33),
                  child: (ready && v != null)
                      ? SizedBox.expand(child: FittedBox(fit: BoxFit.cover, child: SizedBox(width: v.value.size.width, height: v.value.size.height, child: VideoPlayer(v))))
                      : null,
                ),
              ),
            ),
          ),
        ),
    ]);
  }
}
