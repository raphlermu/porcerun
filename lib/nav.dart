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

class Voice {
  final FlutterTts tts = FlutterTts();
  bool enabled = true;
  bool _ready = false;

  Future<void> init() async {
    try {
      await tts.setLanguage('fr-FR');
      await tts.setSpeechRate(0.5);
      await tts.setIosAudioCategory(IosTextToSpeechAudioCategory.playback, [IosTextToSpeechAudioCategoryOptions.mixWithOthers, IosTextToSpeechAudioCategoryOptions.duckOthers], IosTextToSpeechAudioMode.voicePrompt);
      await tts.awaitSpeakCompletion(false);
      _ready = true;
    } catch (_) {}
  }

  Future<void> say(String s) async {
    if (!enabled) return;
    if (!_ready) await init();
    try {
      RadioPlayer.I.duck();
      await tts.speak(s);
    } catch (_) {}
  }

  Future<void> stop() async {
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
