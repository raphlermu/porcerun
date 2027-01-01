import 'dart:io';
import 'radio.dart';
import 'dart:math' as math;
import 'package:flutter_tts/flutter_tts.dart';
import 'gpx.dart';

class Turn {
  const Turn(this.index, this.alongM, this.left, this.sharp);
  final int index;
  final double alongM;
  final bool left;
  final bool sharp;
}

double bearing(Pt a, Pt b) {
  final la1 = a.lat * math.pi / 180, la2 = b.lat * math.pi / 180;
  final dl = (b.lon - a.lon) * math.pi / 180;
  final y = math.sin(dl) * math.cos(la2);
  final x = math.cos(la1) * math.sin(la2) - math.sin(la1) * math.cos(la2) * math.cos(dl);
  return (math.atan2(y, x) * 180 / math.pi + 360) % 360;
}

// Distances cumulées le long du tracé
List<double> cumulative(List<Pt> p) {
  final out = <double>[0];
  for (var i = 1; i < p.length; i++) {
    out.add(out.last + metersBetween(p[i - 1], p[i]));
  }
  return out;
}

// Repère les virages : changement de cap de plus de 35° entre les 25 m avant et les 25 m après un point
List<Turn> findTurns(List<Pt> p) {
  if (p.length < 5) return [];
  final cum = cumulative(p);
  int at(double d) {
    var lo = 0, hi = cum.length - 1;
    while (lo < hi) {
      final m = (lo + hi) ~/ 2;
      if (cum[m] < d) {
        lo = m + 1;
      } else {
        hi = m;
      }
    }
    return lo;
  }

  final turns = <Turn>[];
  var lastAlong = -1000.0;
  for (var i = 1; i < p.length - 1; i++) {
    final a = at(cum[i] - 25), b = at(cum[i] + 25);
    if (a >= i || b <= i) continue;
    var d = bearing(p[i], p[b]) - bearing(p[a], p[i]);
    d = (d + 540) % 360 - 180;
    if (d.abs() < 35) continue;
    if (cum[i] - lastAlong < 40) continue;
    turns.add(Turn(i, cum[i], d < 0, d.abs() > 100));
    lastAlong = cum[i];
  }
  return turns;
}

class Guide {
  Guide(this.route) : cum = cumulative(route), turns = findTurns(route);
  final List<Pt> route;
  final List<double> cum;
  final List<Turn> turns;
  int _near = 0;

  // Position sur le tracé (en mètres depuis le départ), recherche autour du dernier point connu
  double along(Pt me) {
    if (route.isEmpty) return 0;
    var best = _near, bestD = double.infinity;
    final from = math.max(0, _near - 30), to = math.min(route.length - 1, _near + 120);
    for (var i = from; i <= to; i++) {
      final d = metersBetween(route[i], me);
      if (d < bestD) {
        bestD = d;
        best = i;
      }
    }
    if (bestD > 80) {
      for (var i = 0; i < route.length; i++) {
        final d = metersBetween(route[i], me);
        if (d < bestD) {
          bestD = d;
          best = i;
        }
      }
    }
    _near = best;
    return cum[best];
  }

  Turn? nextTurn(double alongM) {
    for (final t in turns) {
      if (t.alongM > alongM + 5) return t;
    }
    return null;
  }
}

/// La voix parle par-dessus n'importe quelle musique : elle la baisse, met un podcast en pause, puis rend le son
class Voice {
  final FlutterTts tts = FlutterTts();
  bool enabled = true;
  bool _ready = false;

  // une phrase après l'autre : une annonce ne coupe plus la précédente
  Future<void> _file = Future.value();
  int _tour = 0, _attente = 0;

  Future<void> init() async {
    try {
      await tts.setLanguage('fr-FR');
      await tts.setSpeechRate(0.5);
      await tts.setVolume(1);
      await tts.awaitSpeakCompletion(true);
      await _son();
      _ready = true;
    } catch (_) {}
  }

  /// iPhone : redemandé avant chaque phrase, car une vidéo, la radio ou une autre appli peut avoir changé le réglage entre-temps
  Future<void> _son() async {
    if (!Platform.isIOS) return;
    await tts.setIosAudioCategory(
      IosTextToSpeechAudioCategory.playback,
      [IosTextToSpeechAudioCategoryOptions.mixWithOthers, IosTextToSpeechAudioCategoryOptions.duckOthers, IosTextToSpeechAudioCategoryOptions.interruptSpokenAudioAndMixWithOthers],
      IosTextToSpeechAudioMode.voicePrompt,
    );
    await tts.setSharedInstance(true);
  }

  Future<void> say(String s) {
    if (!enabled) return Future.value();
    final tour = _tour, ne = DateTime.now();
    _attente++;
    return _file = _file.then((_) async {
      try {
        // trop vieille, elle ne sert plus : « tourne à gauche » doit arriver avant le virage
        if (!enabled || tour != _tour || DateTime.now().difference(ne).inSeconds > 20) return;
        if (!_ready) await init();
        try {
          await _son();
        } catch (_) {}
        RadioPlayer.I.baisse();
        // jamais bloqué si le téléphone ne signale pas la fin de la phrase
        await tts.speak(s, focus: true).timeout(Duration(milliseconds: 2500 + s.length * 110), onTimeout: () => null);
      } catch (_) {
      } finally {
        _attente--;
        if (_attente == 0) RadioPlayer.I.remonte();
      }
    });
  }

  Future<void> stop() async {
    _tour++;
    try {
      await tts.stop();
    } catch (_) {}
  }
}

String paceWords(double secPerKm) {
  final m = secPerKm ~/ 60;
  final s = (secPerKm % 60).round();
  return '$m minutes ${s == 0 ? '' : s} par kilomètre';
}
