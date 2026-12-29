import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/scheduler.dart';

enum Sky { clear, partly, cloudy, fog, rain, snow, storm }

Sky skyFromCode(int c) {
  if (c == 0 || c == 1) return Sky.clear;
  if (c == 2) return Sky.partly;
  if (c == 3) return Sky.cloudy;
  if (c == 45 || c == 48) return Sky.fog;
  if ((c >= 51 && c <= 67) || (c >= 80 && c <= 82)) return Sky.rain;
  if ((c >= 71 && c <= 77) || c == 85 || c == 86) return Sky.snow;
  if (c >= 95) return Sky.storm;
  return Sky.cloudy;
}

String skyLabel(Sky s, bool day) {
  switch (s) {
    case Sky.clear:
      return day ? 'Ciel dégagé' : 'Nuit claire';
    case Sky.partly:
      return 'Éclaircies';
    case Sky.cloudy:
      return 'Nuageux';
    case Sky.fog:
      return 'Brouillard';
    case Sky.rain:
      return 'Pluie';
    case Sky.snow:
      return 'Neige';
    case Sky.storm:
      return 'Orage';
  }
}

class RainSlot {
  const RainSlot(this.time, this.mm);
  final DateTime time; // début du créneau de 15 min
  final double mm; // précipitations sur 15 min
}

class WeatherNow {
  const WeatherNow(this.sky, this.day, this.temp, this.wind, {this.precipNow = 0, this.slots = const []});
  final Sky sky;
  final bool day;
  final double? temp;
  final double? wind;
  final double precipNow;
  final List<RainSlot> slots;
}

String hhmm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}h${t.minute.toString().padLeft(2, '0')}';

String _intensity(double mmPer15) {
  final h = mmPer15 * 4; // mm/h
  if (h < 2.5) return 'faible';
  if (h < 7.5) return 'modérée';
  return 'forte';
}

class RainInfo {
  const RainInfo(this.text, this.raining, this.soon);
  final String text;
  final bool raining;
  final bool soon; // pluie attendue dans l'heure
}

// Prévision de pluie par créneaux de 15 min (modèle DWD ICON-D2, ~2 km, via Open-Meteo)
RainInfo rainInfo(WeatherNow w, DateTime now) {
  final s = w.slots;
  if (s.isEmpty) return const RainInfo('Prévision de pluie indisponible', false, false);
  var cur = 0;
  for (var i = 0; i < s.length; i++) {
    if (!s[i].time.isAfter(now)) cur = i;
  }
  bool wet(int i) => s[i].mm >= 0.1 || (i == cur && w.precipNow >= 0.1);
  final word = w.sky == Sky.snow ? 'Neige' : 'Pluie';
  final hoursAhead = ((s.length - cur) * 15 / 60).floor();
  if (wet(cur)) {
    var peak = math.max(s[cur].mm, w.precipNow / 4);
    for (var j = cur + 1; j < s.length; j++) {
      if (!wet(j)) {
        final end = s[j].time;
        final mins = math.max(1, end.difference(now).inMinutes);
        return RainInfo('$word ${_intensity(peak)} · fin vers ${hhmm(end)} (dans $mins min)', true, true);
      }
      peak = math.max(peak, s[j].mm);
    }
    return RainInfo('$word ${_intensity(peak)} · encore plus de $hoursAhead h', true, true);
  }
  for (var j = cur + 1; j < s.length; j++) {
    if (wet(j)) {
      final start = s[j].time;
      final mins = start.difference(now).inMinutes;
      final inten = _intensity(s[j].mm);
      if (mins <= 1) return RainInfo('$word $inten : ça commence', false, true);
      return RainInfo('$word $inten dans $mins min (${hhmm(start)})', false, mins <= 60);
    }
  }
  return RainInfo('Pas de pluie dans les $hoursAhead prochaines heures', false, false);
}

// Position utilisée pour la météo : celle du téléphone si autorisée, sinon Porcelette
double wLat = 49.22;
double wLon = 6.68;
String wPlace = 'Porcelette';
final ValueNotifier<int> locTick = ValueNotifier(0);
bool _locAsked = false;

Future<void> initLocation() async {
  if (_locAsked) return;
  _locAsked = true;
  SharedPreferences? prefs;
  try {
    // Dernière position connue, gardée d'une ouverture (et d'une mise à jour) à l'autre
    prefs = await SharedPreferences.getInstance();
    final cl = prefs.getDouble('wLat'), cn = prefs.getDouble('wLon');
    if (cl != null && cn != null) {
      wLat = cl;
      wLon = cn;
      wPlace = prefs.getString('wPlace') ?? 'Ma position';
      locTick.value++;
    }
  } catch (_) {}
  try {
    if (!await Geolocator.isLocationServiceEnabled()) return;
    var perm = await Geolocator.checkPermission();
    // On ne redemande jamais à l'ouverture si la question a déjà été posée une fois
    if (perm == LocationPermission.denied && !(prefs?.getBool('locAskedOnce') ?? false)) {
      await prefs?.setBool('locAskedOnce', true);
      perm = await Geolocator.requestPermission();
    }
    if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) return;
    Position? p = await Geolocator.getLastKnownPosition();
    p ??= await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.low, timeLimit: Duration(seconds: 10)));
    wLat = double.parse(p.latitude.toStringAsFixed(3));
    wLon = double.parse(p.longitude.toStringAsFixed(3));
    wPlace = prefs?.getString('wPlace') ?? 'Ma position';
    locTick.value++;
    await prefs?.setDouble('wLat', wLat);
    await prefs?.setDouble('wLon', wLon);
    try {
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
      final req = await client.getUrl(Uri.parse('https://api.bigdatacloud.net/data/reverse-geocode-client?latitude=$wLat&longitude=$wLon&localityLanguage=fr'));
      final res = await req.close().timeout(const Duration(seconds: 8));
      final j = jsonDecode(await res.transform(utf8.decoder).join()) as Map<String, dynamic>;
      client.close();
      final name = (j['city'] as String?)?.trim().isNotEmpty == true ? j['city'] as String : (j['locality'] as String? ?? '');
      if (name.isNotEmpty) {
        wPlace = name;
        locTick.value++;
        await prefs?.setString('wPlace', name);
      }
    } catch (_) {}
  } catch (_) {}
}

Future<WeatherNow?> fetchWeather() async {
  try {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    final req = await client.getUrl(Uri.parse('https://api.open-meteo.com/v1/forecast?latitude=$wLat&longitude=$wLon'
        '&current=temperature_2m,weather_code,wind_speed_10m,is_day,precipitation'
        '&minutely_15=precipitation&forecast_minutely_15=16&timezone=auto'));
    final res = await req.close().timeout(const Duration(seconds: 10));
    final body = await res.transform(utf8.decoder).join();
    client.close();
    final j = jsonDecode(body) as Map<String, dynamic>;
    final cur = j['current'] as Map<String, dynamic>;
    final slots = <RainSlot>[];
    final m = j['minutely_15'];
    if (m is Map<String, dynamic>) {
      final times = (m['time'] as List).cast<String>();
      final pr = m['precipitation'] as List;
      for (var i = 0; i < times.length && i < pr.length; i++) {
        final v = pr[i];
        if (v == null) continue;
        slots.add(RainSlot(DateTime.parse(times[i]), (v as num).toDouble()));
      }
    }
    return WeatherNow(
      skyFromCode((cur['weather_code'] as num).toInt()),
      (cur['is_day'] as num).toInt() == 1,
      (cur['temperature_2m'] as num).toDouble(),
      (cur['wind_speed_10m'] as num).toDouble(),
      precipNow: ((cur['precipitation'] ?? 0) as num).toDouble(),
      slots: slots,
    );
  } catch (_) {
    return null;
  }
}

// ---------------------------------------------------------------------------
// En-tête météo
// ---------------------------------------------------------------------------

class WeatherHeader extends StatefulWidget {
  const WeatherHeader({super.key, this.hint = true});
  final bool hint;
  @override
  State<WeatherHeader> createState() => _WeatherHeaderState();
}

class _TestCase {
  const _TestCase(this.w, this.msg, this.raining);
  final WeatherNow w;
  final String msg;
  final bool raining;
}

class _WeatherHeaderState extends State<WeatherHeader> with SingleTickerProviderStateMixin {
  final ValueNotifier<double> time = ValueNotifier(0);
  final ValueNotifier<Offset> par = ValueNotifier(Offset.zero);
  late final Ticker ticker;
  Timer? refresh;
  Timer? clock;
  WeatherNow? real;
  bool failed = false;
  int test = 0;
  double target = 0;
  double targetY = 0;
  bool dragging = false;

  static const tests = <_TestCase>[
    _TestCase(WeatherNow(Sky.clear, true, 12, 8), 'Pas de pluie dans les 3 prochaines heures', false),
    _TestCase(WeatherNow(Sky.clear, false, 2, 5), 'Pas de pluie dans les 3 prochaines heures', false),
    _TestCase(WeatherNow(Sky.partly, true, 9, 14), 'Pluie faible dans 25 min (18h10)', false),
    _TestCase(WeatherNow(Sky.cloudy, true, 7, 18), 'Pluie modérée dans 8 min (17h50)', false),
    _TestCase(WeatherNow(Sky.rain, true, 6, 25), 'Pluie modérée · fin vers 18h30 (dans 40 min)', true),
    _TestCase(WeatherNow(Sky.snow, true, -2, 10), 'Neige faible · encore plus de 3 h', true),
    _TestCase(WeatherNow(Sky.fog, true, 3, 3), 'Pas de pluie dans les 3 prochaines heures', false),
    _TestCase(WeatherNow(Sky.storm, true, 15, 40), 'Pluie forte · encore plus de 3 h', true),
  ];

  @override
  void initState() {
    super.initState();
    ticker = createTicker((d) {
      final t = d.inMicroseconds / 1e6;
      time.value = t;
      final tx = dragging ? target : math.sin(t * .25) * .7;
      final ty = dragging ? targetY : math.cos(t * .21) * .3;
      par.value = Offset(par.value.dx + (tx - par.value.dx) * .08, par.value.dy + (ty - par.value.dy) * .08);
    })..start();
    load();
    locTick.addListener(load);
    refresh = Timer.periodic(const Duration(minutes: 5), (_) => load());
    clock = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  Future<void> load() async {
    final w = await fetchWeather();
    if (!mounted) return;
    setState(() {
      if (w != null) real = w;
      failed = w == null && real == null;
    });
  }

  @override
  void dispose() {
    locTick.removeListener(load);
    ticker.dispose();
    refresh?.cancel();
    clock?.cancel();
    time.dispose();
    par.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final testing = test > 0;
    WeatherNow w;
    String msg;
    bool raining;
    bool soon;
    if (testing) {
      final t = tests[test - 1];
      w = t.w;
      msg = t.msg;
      raining = t.raining;
      soon = t.raining || t.msg.contains('dans');
    } else if (real != null) {
      w = real!;
      final info = rainInfo(w, DateTime.now());
      msg = info.text;
      raining = info.raining;
      soon = info.soon;
      if (raining && w.sky != Sky.rain && w.sky != Sky.snow && w.sky != Sky.storm) {
        w = WeatherNow(Sky.rain, w.day, w.temp, w.wind, precipNow: w.precipNow, slots: w.slots);
      }
    } else {
      w = const WeatherNow(Sky.partly, true, null, null);
      msg = failed ? 'Météo indisponible' : 'Chargement de la météo…';
      raining = false;
      soon = false;
    }
    const shadow = [Shadow(color: Color(0xA6000000), blurRadius: 10)];
    final cfg = sceneFor(w.sky, w.day);
    return GestureDetector(
      onPanStart: (_) => dragging = true,
      onPanUpdate: (d) {
        final box = context.size;
        if (box != null && box.width > 0) {
          target = ((d.localPosition.dx / box.width) - .5) * 2;
          targetY = ((d.localPosition.dy / box.height) - .5) * 2;
        }
      },
      onPanEnd: (_) => dragging = false,
      onPanCancel: () => dragging = false,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: SizedBox(
          height: 164,
          child: Stack(children: [
            Positioned.fill(child: CustomPaint(painter: ScenePainter(cfg, time, par))),
            const Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x59000000), Color(0x00000000), Color(0x73000000)], stops: [0, .45, 1])))),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  const Text("Porce'run", style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: Colors.white, shadows: shadow)),
                  const Spacer(),
                  if (widget.hint)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(color: const Color(0x59000000), borderRadius: BorderRadius.circular(20), border: Border.all(color: const Color(0x55FFFFFF))),
                      child: const Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(Icons.calendar_view_week, size: 14, color: Colors.white),
                        SizedBox(width: 5),
                        Text('Semaine', style: TextStyle(fontSize: 12, color: Colors.white, fontWeight: FontWeight.w700)),
                        Icon(Icons.chevron_right, size: 16, color: Colors.white),
                      ]),
                    ),
                ]),
                const Spacer(),
                Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text(w.temp == null ? '--°' : '${w.temp!.round()}°', style: const TextStyle(fontSize: 42, fontWeight: FontWeight.w800, color: Colors.white, height: 1, shadows: shadow)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      Text(skyLabel(w.sky, w.day), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Colors.white, shadows: shadow)),
                      Text(
                        (w.wind == null ? wPlace : '$wPlace · vent ${w.wind!.round()} km/h'),
                        style: const TextStyle(fontSize: 12, color: Colors.white, shadows: shadow),
                      ),
                    ]),
                  ),
                  if (raining || soon) const SizedBox(width: 8),
                  if (raining || soon) ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * .42),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(
                        color: const Color(0x8C000000),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: soon ? const Color(0xFFF5C518) : const Color(0x33FFFFFF), width: soon ? 1.5 : 1),
                      ),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(raining ? Icons.water_drop : (soon ? Icons.umbrella : Icons.wb_sunny_outlined), size: 16, color: soon ? const Color(0xFFF5C518) : Colors.white),
                        const SizedBox(width: 6),
                        Flexible(child: Text(msg, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Colors.white, height: 1.15))),
                      ]),
                    ),
                  ),
                ]),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Scène en relief : ciel, soleil / lune, nuages, village, collines, route, météo
// ---------------------------------------------------------------------------

Color _c(int v) => Color(0xFF000000 | v);
Color _shade(Color c, double a) => a < 0 ? Color.lerp(c, Colors.black, -a)! : Color.lerp(c, Colors.white, a)!;
Color _a(Color c, double al) => c.withValues(alpha: (c.a * al).clamp(0.0, 1.0));

double rr(num i) {
  final v = math.sin(i * 127.1 + 311.7) * 43758.5453;
  return v - v.floorToDouble();
}

class SceneCfg {
  const SceneCfg({
    required this.sky,
    required this.h,
    required this.ch,
    required this.cb,
    required this.cs,
    required this.cl,
    this.sun = false,
    this.moon = false,
    this.rain = false,
    this.snow = false,
    this.fog = false,
    this.storm = false,
    this.dark = false,
    this.white = false,
  });
  final List<Color> sky;
  final List<Color> h;
  final Color ch, cb, cs;
  final List<int> cl;
  final bool sun, moon, rain, snow, fog, storm, dark, white;

  SceneCfg darker(double a) => SceneCfg(
        sky: sky.map((c) => _shade(c, -a)).toList(),
        h: h.map((c) => _shade(c, -a)).toList(),
        ch: _shade(ch, -a),
        cb: _shade(cb, -a),
        cs: _shade(cs, -a),
        cl: cl,
        rain: rain,
        snow: snow,
        fog: fog,
        storm: storm,
        dark: true,
        white: white,
      );
}

SceneCfg sceneFor(Sky s, bool day) {
  SceneCfg base;
  switch (s) {
    case Sky.clear:
      if (!day) {
        return SceneCfg(sky: [_c(0x040820), _c(0x12204A), _c(0x3C5088)], h: [_c(0x222C55), _c(0x141C3A), _c(0x0B112A)], ch: _c(0x6B7BA8), cb: _c(0x3A4770), cs: _c(0x222B4C), cl: const [1, 1, 0], moon: true, dark: true);
      }
      base = SceneCfg(sky: [_c(0x2677D4), _c(0x5FB0F0), _c(0xCBE8FB)], h: [_c(0x86B0CC), _c(0x4E9560), _c(0x2E6E3F)], ch: _c(0xFFFFFF), cb: _c(0xEAF4FC), cs: _c(0xAFC9DE), cl: const [1, 1, 0], sun: true);
      break;
    case Sky.partly:
      if (!day) {
        return SceneCfg(sky: [_c(0x040820), _c(0x12204A), _c(0x3C5088)], h: [_c(0x222C55), _c(0x141C3A), _c(0x0B112A)], ch: _c(0x6B7BA8), cb: _c(0x3A4770), cs: _c(0x222B4C), cl: const [2, 3, 1], moon: true, dark: true);
      }
      base = SceneCfg(sky: [_c(0x3F88D2), _c(0x7DB8E6), _c(0xD8E9F5)], h: [_c(0x86AEC8), _c(0x4E9060), _c(0x2E6A3E)], ch: _c(0xFFFFFF), cb: _c(0xEEF4F9), cs: _c(0xA9BED1), cl: const [2, 3, 1], sun: true);
      break;
    case Sky.cloudy:
      base = SceneCfg(sky: [_c(0x66737F), _c(0x95A2AE), _c(0xC8CFD5)], h: [_c(0x8A9EA5), _c(0x5F7D69), _c(0x43614B)], ch: _c(0xE4E8EC), cb: _c(0xBAC3CB), cs: _c(0x7E8B96), cl: const [3, 4, 2]);
      break;
    case Sky.rain:
      base = SceneCfg(sky: [_c(0x323B45), _c(0x566370), _c(0x8895A0)], h: [_c(0x62727A), _c(0x405849), _c(0x2B4034)], ch: _c(0x9AA6B0), cb: _c(0x6B7782), cs: _c(0x454F59), cl: const [3, 4, 3], rain: true);
      break;
    case Sky.snow:
      base = SceneCfg(sky: [_c(0x7F90A3), _c(0xB2C0CE), _c(0xE6ECF1)], h: [_c(0xD8E2EA), _c(0xEAF0F4), _c(0xF8FAFB)], ch: _c(0xFFFFFF), cb: _c(0xE3EAF0), cs: _c(0xB2BFCC), cl: const [2, 3, 2], snow: true, white: true);
      break;
    case Sky.fog:
      base = SceneCfg(sky: [_c(0x9BA4AD), _c(0xC2C8CD), _c(0xE3E5E7)], h: [_c(0xBCC4C9), _c(0xA4AFB1), _c(0x8E9C9C)], ch: _c(0xF0F1F2), cb: _c(0xD5D9DC), cs: _c(0xB3BABF), cl: const [1, 2, 0], fog: true);
      break;
    case Sky.storm:
      return SceneCfg(sky: [_c(0x161B22), _c(0x2F3844), _c(0x58636F)], h: [_c(0x3C4650), _c(0x2A3830), _c(0x1B2822)], ch: _c(0x707C89), cb: _c(0x444E5A), cs: _c(0x262E37), cl: const [3, 4, 3], rain: true, storm: true);
  }
  return day ? base : base.darker(.55);
}

const List<List<double>> _puffs = [
  [0, 0, 16],
  [18, -9, 22],
  [40, -5, 21],
  [60, 2, 16],
  [24, 5, 17],
  [44, 7, 15],
  [8, 6, 12],
];

class ScenePainter extends CustomPainter {
  ScenePainter(this.cfg, this.time, this.par) : super(repaint: Listenable.merge([time, par]));
  final SceneCfg cfg;
  final ValueNotifier<double> time;
  final ValueNotifier<Offset> par;

  late Canvas cv;
  late double W;
  late double H;
  late double tm;

  double hy(double b, double a, double f, double ph, double x) => b + a * math.sin(x * f + ph) + a * .5 * math.sin(x * f * 2.3 + ph * 1.7);

  Paint lin(double x0, double y0, double x1, double y1, List<Color> cols, [List<double>? st]) =>
      Paint()..shader = ui.Gradient.linear(Offset(x0, y0), Offset(x1, y1), cols, st);

  void hill(double b, double a, double f, double ph, Color c1, Color c2, double ox) {
    final p = Path()..moveTo(-20, H + 5);
    for (var x = -20.0; x <= W + 20; x += 5) {
      p.lineTo(x + ox, hy(b, a, f, ph, x));
    }
    p.lineTo(W + 20, H + 5);
    p.close();
    cv.drawPath(p, lin(0, b - a, 0, H, [c1, c2]));
  }

  void puff(double x, double y, double r, double al) {
    final p = Paint()
      ..shader = ui.Gradient.radial(
        Offset(x, y),
        r * 1.05,
        [_a(cfg.ch, al), _a(cfg.cb, al), _a(cfg.cs, al)],
        const [0.0, .5, 1.0],
        TileMode.clamp,
        null,
        Offset(x - r * .3, y - r * .45),
        r * .1,
      );
    cv.drawCircle(Offset(x, y), r, p);
  }

  void cloud(double x, double y, double s, double al) {
    for (final p in _puffs) {
      puff(x + p[0] * s, y + p[1] * s, p[2] * s, al);
    }
  }

  void clouds(int layer, int n, double ox) {
    final sc = [.55, .9, 1.4][layer];
    final sp = [3.0, 7.0, 13.0][layer];
    final al = [.7, .92, .95][layer];
    for (var i = 0; i < n; i++) {
      final x = ((rr(i * 7 + layer * 31) * (W + 240) + tm * sp) % (W + 240)) - 120 + ox;
      final y = [18 + rr(i + 3) * 50, 26 + rr(i + 9) * 60, rr(i + 5) * 40][layer];
      cloud(x, y, sc, al);
    }
  }

  void house(double x, double y, double w, double h, Color col, bool lit) {
    final p = Paint()..color = col;
    cv.drawRect(Rect.fromLTWH(x, y - h, w, h), p);
    final r = Path()
      ..moveTo(x - 1.5, y - h)
      ..lineTo(x + w / 2, y - h - w * .55)
      ..lineTo(x + w + 1.5, y - h)
      ..close();
    cv.drawPath(r, p);
    if (lit) cv.drawRect(Rect.fromLTWH(x + w * .3, y - h * .65, 2.2, 2.6), Paint()..color = const Color(0xF2FFD66E));
  }

  void village(double ox, Color col) {
    const b = 0.585, a = 6.0, f = .018, ph = .5;
    const xs = [.12, .17, .22, .38, .43, .5, .56, .62, .7];
    for (var i = 0; i < xs.length; i++) {
      final x = W * xs[i];
      final y = hy(H * b, a, f, ph, x) + 2;
      house(x + ox, y, 8 + rr(i) * 5, 6 + rr(i + 4) * 4, col, cfg.dark);
    }
    final x = W * .3;
    final y = hy(H * b, a, f, ph, x) + 2;
    final p = Paint()..color = col;
    cv.drawRect(Rect.fromLTWH(x + ox, y - 11, 15, 11), p);
    cv.drawRect(Rect.fromLTWH(x + ox + 15, y - 27, 7, 27), p);
    cv.drawPath(
        Path()
          ..moveTo(x + ox + 13.5, y - 27)
          ..lineTo(x + ox + 18.5, y - 42)
          ..lineTo(x + ox + 23.5, y - 27)
          ..close(),
        p);
    cv.drawPath(
        Path()
          ..moveTo(x + ox - 1, y - 11)
          ..lineTo(x + ox + 7.5, y - 18)
          ..lineTo(x + ox + 16, y - 11)
          ..close(),
        p);
    if (cfg.dark) cv.drawRect(Rect.fromLTWH(x + ox + 17.5, y - 22, 2.4, 4), Paint()..color = const Color(0xF2FFD66E));
  }

  void trees(double ox, Color c1, Color c2) {
    const b = 0.715, a = 8.0, f = .02, ph = 2.0;
    for (var x = -10.0; x < W + 30; x += 29) {
      final k = x / 29;
      final y = hy(H * b, a, f, ph, x) + 3;
      final s = .8 + rr(k) * .7;
      final xx = x + rr(k + 2) * 10 + ox;
      cv.drawPath(
          Path()
            ..moveTo(xx, y - 26 * s)
            ..lineTo(xx + 8 * s, y - 8 * s)
            ..lineTo(xx - 8 * s, y - 8 * s)
            ..close(),
          Paint()..color = c1);
      cv.drawPath(
          Path()
            ..moveTo(xx, y - 17 * s)
            ..lineTo(xx + 11 * s, y)
            ..lineTo(xx - 11 * s, y)
            ..close(),
          Paint()..color = c2);
      if (cfg.white) {
        cv.drawPath(
            Path()
              ..moveTo(xx, y - 26 * s)
              ..lineTo(xx + 4 * s, y - 17 * s)
              ..lineTo(xx - 4 * s, y - 17 * s)
              ..close(),
            Paint()..color = const Color(0xE6FFFFFF));
      }
    }
  }

  Offset roadPt(double t, double hz, double cx0, double ox) {
    final y = hz + (H - hz + 4) * math.pow(t, 1.15);
    final c = cx0 - W * .26 * t * t + math.sin(t * 3.2) * 10 * t + ox * (.3 + t);
    return Offset(c, y);
  }

  void road(double ox) {
    final hz = H * .775;
    final cx0 = W * .56;
    final col = cfg.white ? _c(0x9AA0A8) : (cfg.dark ? _c(0x1C2030) : _c(0x3B3D44));
    final pts = <List<double>>[];
    final path = Path();
    for (var i = 0; i <= 20; i++) {
      final t = i / 20;
      final o = roadPt(t, hz, cx0, ox);
      final wd = 1.5 + 34 * math.pow(t, 1.5);
      pts.add([o.dx, o.dy, wd.toDouble()]);
      if (i == 0) {
        path.moveTo(o.dx - wd, o.dy);
      } else {
        path.lineTo(o.dx - wd, o.dy);
      }
    }
    for (var i = 20; i >= 0; i--) {
      path.lineTo(pts[i][0] + pts[i][2], pts[i][1]);
    }
    path.close();
    cv.drawPath(path, lin(0, hz, 0, H, [col, cfg.dark ? _c(0x0E111D) : _c(0x2A2C32)]));
    cv.drawPath(path, Paint()..style = PaintingStyle.stroke..strokeWidth = 1..color = const Color(0x38FFFFFF));
    for (var k = 0; k < 9; k++) {
      final s = (k + (tm * .7) % 1) / 9;
      final s2 = math.min(1.0, s + .04);
      final t0 = math.pow(s, 1.7).toDouble();
      final t1 = math.pow(s2, 1.7).toDouble();
      final a = roadPt(t0, hz, cx0, ox);
      final b = roadPt(t1, hz, cx0, ox);
      final w0 = .4 + 2.2 * t0;
      final w1 = .4 + 2.2 * t1;
      cv.drawPath(
          Path()
            ..moveTo(a.dx - w0, a.dy)
            ..lineTo(a.dx + w0, a.dy)
            ..lineTo(b.dx + w1, b.dy)
            ..lineTo(b.dx - w1, b.dy)
            ..close(),
          Paint()..color = const Color(0xFFF5C518));
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    cv = canvas;
    W = size.width;
    H = size.height;
    tm = time.value;
    final px = par.value.dx;
    final py = par.value.dy;
    cv.drawRect(Offset.zero & size, lin(0, 0, 0, H, cfg.sky, const [0.0, .55, 1.0]));

    if (cfg.moon) {
      for (var i = 0; i < 34; i++) {
        final tw = .35 + .65 * math.sin(tm * 1.3 + i).abs();
        cv.drawCircle(Offset(rr(i) * W + px * 2, rr(i + 50) * H * .6), .6 + rr(i + 9) * 1.1, Paint()..color = Colors.white.withValues(alpha: tw));
      }
      final mx = W * .8 + px * 4, my = H * .26 + py * 3;
      cv.drawCircle(Offset(mx, my), 90, Paint()..shader = ui.Gradient.radial(Offset(mx, my), 90, [const Color(0x80BECDFF), const Color(0x00BECDFF)]));
      cv.drawCircle(
          Offset(mx, my),
          22,
          Paint()
            ..shader = ui.Gradient.radial(Offset(mx, my), 26, [const Color(0xFFFFFDF0), const Color(0xFFD9D2A8)], null, TileMode.clamp, null, Offset(mx - 6, my - 6), 3));
      final cr = Paint()..color = const Color(0x2E786E46);
      for (final c in const [
        [-7.0, -3.0, 5.0],
        [6.0, 5.0, 4.0],
        [2.0, -9.0, 3.0],
        [-3.0, 9.0, 3.2]
      ]) {
        cv.drawCircle(Offset(mx + c[0], my + c[1]), c[2], cr);
      }
    }

    if (cfg.sun) {
      final sx = W * .78 + px * 4, sy = H * .27 + py * 3;
      cv.drawCircle(
          Offset(sx, sy),
          170,
          Paint()
            ..shader = ui.Gradient.radial(Offset(sx, sy), 170, const [Color(0xF2FFF6C4), Color(0x73FFE68C), Color(0x00FFDC78)], const [0.0, .25, 1.0]));
      cv.save();
      cv.translate(sx, sy);
      cv.rotate(tm * .08);
      for (var r = 0; r < 10; r++) {
        cv.rotate(math.pi / 5);
        cv.drawPath(
            Path()
              ..moveTo(0, 0)
              ..lineTo(330, -26)
              ..lineTo(330, 26)
              ..close(),
            Paint()..color = const Color(0x1AFFF4BE));
      }
      cv.restore();
      cv.drawCircle(
          Offset(sx, sy),
          24,
          Paint()
            ..shader = ui.Gradient.radial(Offset(sx, sy), 27, const [Color(0xFFFFFDE6), Color(0xFFFFE36B), Color(0xFFFFC93A)], const [0.0, .6, 1.0], TileMode.clamp, null, Offset(sx - 5, sy - 5), 2));
      for (final f in const [
        [.35, 5.0, .18],
        [.6, 9.0, .12],
        [.85, 4.0, .14]
      ]) {
        final fx = sx + (W * .4 - sx) * f[0] * 1.6;
        final fy = sy + (H * .55 - sy) * f[0] * 1.6;
        cv.drawCircle(Offset(fx, fy), f[1], Paint()..color = const Color(0xFFFFF0AA).withValues(alpha: f[2]));
      }
    }

    clouds(0, cfg.cl[0], px * 3);
    final vcol = cfg.white ? _c(0x7F8EA0) : (cfg.dark ? _c(0x0C1330) : _shade(cfg.h[0], -.35));
    hill(H * .585, 6, .018, .5, cfg.h[0], cfg.h[0], px * 4);
    village(px * 4, vcol);
    cv.drawRect(Rect.fromLTWH(0, H * .55, W, H * .11), lin(0, H * .55, 0, H * .66, [const Color(0x00FFFFFF), Colors.white.withValues(alpha: cfg.fog ? .5 : .16)]));
    clouds(1, cfg.cl[1], px * 7);
    hill(H * .715, 8, .02, 2, cfg.h[1], _shade(cfg.h[1], -.25), px * 8);
    trees(px * 8, _shade(cfg.h[1], -.3), _shade(cfg.h[1], -.15));
    hill(H * .82, 5, .012, 4, cfg.h[2], _shade(cfg.h[2], -.35), px * 14);
    road(px * 14);
    clouds(2, cfg.cl[2], px * 14);

    if (cfg.fog) {
      for (var f = 0; f < 4; f++) {
        final fy = H * (.3 + f * .17) + math.sin(tm * .4 + f) * 4;
        final fx = math.sin(tm * .25 + f * 1.7) * 30;
        cv.drawRect(Rect.fromLTWH(-40 + fx, fy - 30, W + 80, 60),
            lin(0, fy - 30, 0, fy + 30, const [Color(0x00EBEEF0), Color(0x8CEBEEF0), Color(0x00EBEEF0)], const [0.0, .5, 1.0]));
      }
    }

    if (cfg.rain) {
      const layers = [
        [26.0, 520.0, 8.0, .28, .8],
        [26.0, 700.0, 14.0, .42, 1.2],
        [18.0, 900.0, 22.0, .6, 1.8],
      ];
      for (var li = 0; li < layers.length; li++) {
        final l = layers[li];
        final p = Paint()
          ..color = const Color(0xFFE1EBF5).withValues(alpha: l[3])
          ..strokeWidth = l[4]
          ..strokeCap = StrokeCap.round;
        final n = l[0].toInt();
        for (var i = 0; i < n; i++) {
          final y = ((rr(i + li * 40) * (H + 60) + tm * l[1]) % (H + 60)) - 30;
          final x = rr(i * 3 + li * 17) * (W + 60) - y * .22 + px * (6 + li * 6);
          cv.drawLine(Offset(x, y), Offset(x - l[2] * .22, y + l[2]), p);
        }
      }
      for (var i = 0; i < 14; i++) {
        final p = (tm * 1.7 + rr(i) * 3) % 1;
        final sx2 = rr(i + 80) * W;
        final sy2 = H * (.88 + rr(i + 9) * .1);
        cv.drawOval(
            Rect.fromCenter(center: Offset(sx2, sy2), width: (2 + 7 * p) * 2, height: (1 + 2 * p) * 2),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1
              ..color = const Color(0xFFE1EBF5).withValues(alpha: .5 * (1 - p)));
      }
    }

    if (cfg.snow) {
      const layers = [
        [34.0, 18.0, 1.6, .55],
        [26.0, 32.0, 2.6, .8],
        [16.0, 55.0, 4.0, .95],
      ];
      for (var li = 0; li < layers.length; li++) {
        final l = layers[li];
        final n = l[0].toInt();
        for (var i = 0; i < n; i++) {
          final y = ((rr(i + li * 33) * (H + 20) + tm * l[1]) % (H + 20)) - 10;
          final x = rr(i * 5 + li * 9) * W + math.sin(tm * 1.2 + i) * 9 + px * (5 + li * 7);
          cv.drawCircle(Offset(x, y), l[2], Paint()..color = Colors.white.withValues(alpha: l[3]));
        }
      }
    }

    if (cfg.storm) {
      final n = (tm / 5).floor();
      final ph = tm - n * 5;
      if (ph < .45) {
        final fl = 1 - ph / .45;
        cv.drawRect(Offset.zero & size, Paint()..color = const Color(0xFFEBF0FF).withValues(alpha: fl * .38));
        var bx = W * (.2 + .6 * rr(n));
        var by = 30.0;
        final bolt = Path()..moveTo(bx, by);
        while (by < H * .8) {
          bx += (rr(by + n) - .5) * 34;
          by += 14 + rr(by) * 12;
          bolt.lineTo(bx, by);
        }
        cv.drawPath(
            bolt,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 5
              ..color = const Color(0xFFBED2FF).withValues(alpha: fl)
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
        cv.drawPath(
            bolt,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.2
              ..color = Colors.white.withValues(alpha: fl));
      }
    }

    cv.drawRect(Rect.fromLTWH(0, 0, W, H), lin(0, H * .35, 0, H, const [Color(0x00000000), Color(0x80000000)]));
  }

  @override
  bool shouldRepaint(covariant ScenePainter old) => old.cfg != cfg;
}

// ---------------------------------------------------------------------------
// Fond de l'appli : la météo du moment, en flou
// ---------------------------------------------------------------------------

class AppBackdrop extends StatefulWidget {
  const AppBackdrop({super.key});
  @override
  State<AppBackdrop> createState() => _AppBackdropState();
}

class _AppBackdropState extends State<AppBackdrop> {
  final ValueNotifier<double> time = ValueNotifier(0);
  final ValueNotifier<Offset> par = ValueNotifier(Offset.zero);
  Timer? anim;
  Timer? refresh;
  WeatherNow? w;
  double t = 0;

  @override
  void initState() {
    super.initState();
    load();
    locTick.addListener(load);
    refresh = Timer.periodic(const Duration(minutes: 10), (_) => load());
    anim = Timer.periodic(const Duration(milliseconds: 250), (_) {
      t += .25;
      time.value = t;
    });
  }

  Future<void> load() async {
    final x = await fetchWeather();
    if (mounted && x != null) setState(() => w = x);
  }

  @override
  void dispose() {
    locTick.removeListener(load);
    anim?.cancel();
    refresh?.cancel();
    time.dispose();
    par.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    var sky = w?.sky ?? Sky.partly;
    final day = w?.day ?? true;
    if (w != null && w!.precipNow >= 0.1 && sky != Sky.snow && sky != Sky.storm) sky = Sky.rain;
    final cfg = sceneFor(sky, day);
    return Stack(children: [
      Positioned.fill(
        child: RepaintBoundary(
          child: ImageFiltered(
            imageFilter: ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16, tileMode: TileMode.clamp),
            child: CustomPaint(painter: ScenePainter(cfg, time, par)),
          ),
        ),
      ),
      Positioned.fill(child: ColoredBox(color: MediaQuery.platformBrightnessOf(context) == Brightness.dark ? const Color(0xC20E1014) : (day ? const Color(0xB8F5F1E8) : const Color(0xA6F5F1E8)))),
    ]);
  }
}


// ---------------------------------------------------------------------------
// Météo du créneau d'une course (prévision heure par heure)
// ---------------------------------------------------------------------------

class HourW {
  const HourW(this.h, this.t, this.sky, this.pop);
  final int h;
  final double t;
  final Sky sky;
  final int pop;
}

List<int> slotHours(String slot) {
  final m = RegExp(r'(\d{1,2})h').allMatches(slot).map((e) => int.parse(e.group(1)!)).toList();
  if (m.isEmpty) return [9, 12];
  if (m.length == 1) return [m[0], m[0] + 3];
  return [m.first, m.last];
}

Future<List<HourW>?> fetchSlotWeather(DateTime date, String slot) async {
  try {
    final d = '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    final req = await client.getUrl(Uri.parse('https://api.open-meteo.com/v1/forecast?latitude=$wLat&longitude=$wLon'
        '&hourly=temperature_2m,weather_code,precipitation_probability&timezone=auto&start_date=$d&end_date=$d'));
    final res = await req.close().timeout(const Duration(seconds: 10));
    final body = await res.transform(utf8.decoder).join();
    client.close();
    final j = jsonDecode(body) as Map<String, dynamic>;
    final h = j['hourly'];
    if (h is! Map<String, dynamic>) return null;
    final times = (h['time'] as List).cast<String>();
    final temps = h['temperature_2m'] as List;
    final codes = h['weather_code'] as List;
    final pops = (h['precipitation_probability'] ?? []) as List;
    final hs = slotHours(slot);
    final out = <HourW>[];
    for (var i = 0; i < times.length; i++) {
      final hr = DateTime.parse(times[i]).hour;
      if (hr < hs[0] || hr > hs[1] || temps[i] == null || codes[i] == null) continue;
      out.add(HourW(hr, (temps[i] as num).toDouble(), skyFromCode((codes[i] as num).toInt()), i < pops.length && pops[i] != null ? (pops[i] as num).toInt() : 0));
    }
    if (out.length > 6) {
      final step = (out.length / 6).ceil();
      return [for (var i = 0; i < out.length; i += step) out[i]];
    }
    return out.isEmpty ? null : out;
  } catch (_) {
    return null;
  }
}

IconData skyIcon(Sky s) {
  switch (s) {
    case Sky.clear:
      return Icons.wb_sunny;
    case Sky.partly:
      return Icons.wb_cloudy;
    case Sky.cloudy:
      return Icons.cloud;
    case Sky.fog:
      return Icons.foggy;
    case Sky.rain:
      return Icons.water_drop;
    case Sky.snow:
      return Icons.ac_unit;
    case Sky.storm:
      return Icons.thunderstorm;
  }
}


// ---------------------------------------------------------------------------
// Météo de la semaine
// ---------------------------------------------------------------------------

class DayW {
  const DayW(this.date, this.sky, this.tmax, this.tmin, this.pop, this.rain, this.wind);
  final DateTime date;
  final Sky sky;
  final double tmax, tmin, rain, wind;
  final int pop;
}

Future<List<DayW>?> fetchWeek() async {
  try {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    final req = await client.getUrl(Uri.parse('https://api.open-meteo.com/v1/forecast?latitude=$wLat&longitude=$wLon'
        '&daily=weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,precipitation_sum,wind_speed_10m_max&timezone=auto&forecast_days=10'));
    final res = await req.close().timeout(const Duration(seconds: 10));
    final body = await res.transform(utf8.decoder).join();
    client.close();
    final d = (jsonDecode(body) as Map<String, dynamic>)['daily'] as Map<String, dynamic>;
    final t = (d['time'] as List).cast<String>();
    num n(String k, int i) => ((d[k] as List)[i] ?? 0) as num;
    return [
      for (var i = 0; i < t.length; i++)
        DayW(DateTime.parse(t[i]), skyFromCode(n('weather_code', i).toInt()), n('temperature_2m_max', i).toDouble(), n('temperature_2m_min', i).toDouble(), n('precipitation_probability_max', i).toInt(), n('precipitation_sum', i).toDouble(), n('wind_speed_10m_max', i).toDouble()),
    ];
  } catch (_) {
    return null;
  }
}

class WeekWeatherPage extends StatefulWidget {
  const WeekWeatherPage({super.key});
  @override
  State<WeekWeatherPage> createState() => _WeekWeatherPageState();
}

class _WeekWeatherPageState extends State<WeekWeatherPage> {
  List<DayW>? days;
  bool loading = true;
  static const jours = ['Lundi', 'Mardi', 'Mercredi', 'Jeudi', 'Vendredi', 'Samedi', 'Dimanche'];

  @override
  void initState() {
    super.initState();
    fetchWeek().then((v) {
      if (mounted) setState(() {
        days = v;
        loading = false;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final card = dark ? const Color(0xE61E2126) : const Color(0xF2FFFFFF);
    final d = days;
    double lo = 0, hi = 1;
    if (d != null && d.isNotEmpty) {
      lo = d.map((e) => e.tmin).reduce(math.min);
      hi = d.map((e) => e.tmax).reduce(math.max);
      if (hi - lo < 1) hi = lo + 1;
    }
    return Scaffold(
      appBar: AppBar(title: Text('Météo à $wPlace', style: const TextStyle(fontWeight: FontWeight.w700))),
      body: loading
          ? const Center(child: CircularProgressIndicator(color: Color(0xFFF5C518)))
          : d == null
              ? const Center(child: Text('Météo indisponible pour le moment.'))
              : ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 20), children: [
                  const WeatherHeader(hint: false),
                  const SizedBox(height: 16),
                  for (var i = 0; i < d.length; i++)
                    Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(color: card, borderRadius: BorderRadius.circular(18), boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 12, offset: Offset(0, 5))]),
                      child: Row(children: [
                        SizedBox(
                          width: 94,
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(i == 0 ? 'Aujourd\u2019hui' : i == 1 ? 'Demain' : jours[d[i].date.weekday - 1], maxLines: 1, softWrap: false, style: const TextStyle(fontWeight: FontWeight.w700))),
                            Text('${d[i].date.day}/${d[i].date.month}', style: const TextStyle(fontSize: 12, color: Color(0xFF8E9197))),
                          ]),
                        ),
                        Icon(skyIcon(d[i].sky), color: d[i].sky == Sky.clear ? const Color(0xFFF5A700) : const Color(0xFF8E9197)),
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 44,
                          child: Text(d[i].pop > 0 ? '${d[i].pop} %' : '', style: const TextStyle(fontSize: 12, color: Color(0xFF4A90D9), fontWeight: FontWeight.w700)),
                        ),
                        SizedBox(width: 32, child: Text('${d[i].tmin.round()}°', maxLines: 1, softWrap: false, textAlign: TextAlign.right, style: const TextStyle(color: Color(0xFF8E9197)))),
                        const SizedBox(width: 6),
                        Expanded(
                          child: LayoutBuilder(builder: (_, c) {
                            final a = (d[i].tmin - lo) / (hi - lo) * c.maxWidth;
                            final b = (d[i].tmax - lo) / (hi - lo) * c.maxWidth;
                            return Stack(children: [
                              Container(height: 6, decoration: BoxDecoration(color: const Color(0x228E9197), borderRadius: BorderRadius.circular(3))),
                              Positioned(left: a, width: math.max(6.0, b - a), child: Container(height: 6, decoration: BoxDecoration(gradient: const LinearGradient(colors: [Color(0xFF6BA5D6), Color(0xFFF5C518), Color(0xFFE08A6B)]), borderRadius: BorderRadius.circular(3)))),
                            ]);
                          }),
                        ),
                        const SizedBox(width: 6),
                        SizedBox(width: 32, child: Text('${d[i].tmax.round()}°', maxLines: 1, softWrap: false, textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w800))),
                      ]),
                    ),
                  const SizedBox(height: 6),
                  Text('Prévisions Open-Meteo pour $wPlace. Le pourcentage bleu = risque de pluie.', style: TextStyle(fontSize: 12, color: Color(0xFF8E9197))),
                ]),
    );
  }
}
