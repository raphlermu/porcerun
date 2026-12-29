import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'weather.dart';

// ---------------------------------------------------------------------------
// Page météo : ciel animé en plein écran, heure par heure, 10 jours, détails
// ---------------------------------------------------------------------------

class _Heure {
  const _Heure(this.at, this.t, this.sky, this.day, this.pop, this.mm, this.vent, this.vue, this.uv, this.rosee);
  final DateTime at;
  final double t, mm, vent;
  final Sky sky;
  final bool day;
  final int pop;
  final double? vue, uv, rosee; // mètres, indice, degrés
}

class _Jour {
  const _Jour(this.date, this.sky, this.max, this.min, this.pop, this.mm, this.lever, this.coucher, this.uv);
  final DateTime date;
  final Sky sky;
  final double max, min, mm;
  final int pop;
  final DateTime? lever, coucher;
  final double? uv;
}

class _Meteo {
  const _Meteo(this.now, this.ressenti, this.humidite, this.rafales, this.dir, this.pression, this.heures, this.jours);
  final WeatherNow now;
  final double? ressenti, humidite, rafales, dir, pression;
  final List<_Heure> heures;
  final List<_Jour> jours;
}

Future<_Meteo?> _charge() async {
  final c = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  try {
    final rq = await c.getUrl(Uri.parse('https://api.open-meteo.com/v1/forecast?latitude=$wLat&longitude=$wLon'
        '&current=temperature_2m,apparent_temperature,relative_humidity_2m,is_day,precipitation,weather_code,wind_speed_10m,wind_direction_10m,wind_gusts_10m,pressure_msl'
        '&minutely_15=precipitation&forecast_minutely_15=16'
        '&hourly=temperature_2m,weather_code,precipitation_probability,precipitation,is_day,wind_speed_10m,visibility,uv_index,dew_point_2m'
        '&daily=weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,precipitation_sum,sunrise,sunset,uv_index_max'
        '&timezone=auto&forecast_days=10'));
    final rs = await rq.close().timeout(const Duration(seconds: 12));
    if (rs.statusCode != 200) return null;
    final j = jsonDecode(await rs.transform(utf8.decoder).join().timeout(const Duration(seconds: 12))) as Map<String, dynamic>;
    final cur = j['current'] as Map, h = j['hourly'] as Map, d = j['daily'] as Map;
    double? v(Map m, String k, [int? i]) {
      final x = i == null ? m[k] : (m[k] is List && i < (m[k] as List).length ? (m[k] as List)[i] : null);
      return x is num ? x.toDouble() : null;
    }

    final m15 = j['minutely_15'];
    final slots = <RainSlot>[
      if (m15 is Map)
        for (var i = 0; i < (m15['time'] as List).length; i++)
          if (v(m15, 'precipitation', i) != null) RainSlot(DateTime.parse('${(m15['time'] as List)[i]}'), v(m15, 'precipitation', i)!),
    ];
    final now = WeatherNow(skyFromCode((v(cur, 'weather_code') ?? 3).toInt()), (v(cur, 'is_day') ?? 1) == 1, v(cur, 'temperature_2m'), v(cur, 'wind_speed_10m'), precipNow: v(cur, 'precipitation') ?? 0, slots: slots);
    final ht = h['time'] as List, dt = d['time'] as List;
    final soleil = [for (final k in ['sunrise', 'sunset']) d[k] is List ? d[k] as List : const []];
    return _Meteo(
      now,
      v(cur, 'apparent_temperature'),
      v(cur, 'relative_humidity_2m'),
      v(cur, 'wind_gusts_10m'),
      v(cur, 'wind_direction_10m'),
      v(cur, 'pressure_msl'),
      [
        for (var i = 0; i < ht.length; i++)
          if (v(h, 'temperature_2m', i) != null)
            _Heure(DateTime.parse('${ht[i]}'), v(h, 'temperature_2m', i)!, skyFromCode((v(h, 'weather_code', i) ?? 3).toInt()), (v(h, 'is_day', i) ?? 1) == 1, (v(h, 'precipitation_probability', i) ?? 0).round(), v(h, 'precipitation', i) ?? 0, v(h, 'wind_speed_10m', i) ?? 0, v(h, 'visibility', i), v(h, 'uv_index', i), v(h, 'dew_point_2m', i)),
      ],
      [
        for (var i = 0; i < dt.length; i++)
          if (v(d, 'temperature_2m_max', i) != null && v(d, 'temperature_2m_min', i) != null)
            _Jour(DateTime.parse('${dt[i]}'), skyFromCode((v(d, 'weather_code', i) ?? 3).toInt()), v(d, 'temperature_2m_max', i)!, v(d, 'temperature_2m_min', i)!, (v(d, 'precipitation_probability_max', i) ?? 0).round(), v(d, 'precipitation_sum', i) ?? 0, i < soleil[0].length ? DateTime.tryParse('${soleil[0][i]}') : null, i < soleil[1].length ? DateTime.tryParse('${soleil[1][i]}') : null, v(d, 'uv_index_max', i)),
      ],
    );
  } catch (_) {
    return null;
  } finally {
    c.close(force: true);
  }
}

/// Icône en couleur, lisible sur le ciel
Widget _icone(Sky s, bool day, {double size = 26}) {
  const soleil = Color(0xFFFFD02E), nuage = Color(0xFFF1F4F8), pluie = Color(0xFF7CC8FF);
  switch (s) {
    case Sky.clear:
      return Icon(day ? Icons.wb_sunny_rounded : Icons.nightlight_round, size: size, color: day ? soleil : const Color(0xFFFFF1C2));
    case Sky.partly:
      return SizedBox(
        width: size * 1.15,
        height: size,
        child: Stack(children: [
          Positioned(right: 0, top: 0, child: Icon(day ? Icons.wb_sunny_rounded : Icons.nightlight_round, size: size * .68, color: day ? soleil : const Color(0xFFFFF1C2))),
          Positioned(left: 0, bottom: -size * .04, child: Icon(Icons.cloud_rounded, size: size * .82, color: nuage)),
        ]),
      );
    case Sky.cloudy:
      return Icon(Icons.cloud_rounded, size: size, color: nuage);
    case Sky.fog:
      return Icon(Icons.foggy, size: size, color: nuage);
    case Sky.rain:
      return SizedBox(
        width: size * 1.1,
        height: size * 1.1,
        child: Stack(alignment: Alignment.topCenter, children: [
          Icon(Icons.cloud_rounded, size: size * .85, color: nuage),
          for (final x in [-.24, 0.0, .24]) Align(alignment: Alignment(x * 2, 1), child: Icon(Icons.water_drop_rounded, size: size * .3, color: pluie)),
        ]),
      );
    case Sky.snow:
      return Icon(Icons.ac_unit_rounded, size: size, color: Colors.white);
    case Sky.storm:
      return Icon(Icons.thunderstorm_rounded, size: size, color: soleil);
  }
}

/// Couleur d'une température, du bleu froid au rouge chaud
Color _teinte(double t) {
  const l = [(-10.0, Color(0xFF5B7BFF)), (0.0, Color(0xFF57B5FF)), (8.0, Color(0xFF5FD6C4)), (15.0, Color(0xFFB5DB4C)), (22.0, Color(0xFFFFCF33)), (28.0, Color(0xFFFF9635)), (36.0, Color(0xFFF2483B))];
  if (t <= l.first.$1) return l.first.$2;
  for (var i = 1; i < l.length; i++) {
    if (t <= l[i].$1) return Color.lerp(l[i - 1].$2, l[i].$2, (t - l[i - 1].$1) / (l[i].$1 - l[i - 1].$1))!;
  }
  return l.last.$2;
}

List<Color> _ciel(Sky s, bool day) {
  if (!day) {
    return switch (s) {
      Sky.clear || Sky.partly => const [Color(0xFF070D22), Color(0xFF16244A), Color(0xFF344676)],
      Sky.snow => const [Color(0xFF1C2434), Color(0xFF364158), Color(0xFF5A6780)],
      _ => const [Color(0xFF10141D), Color(0xFF222B3A), Color(0xFF3B4759)],
    };
  }
  return switch (s) {
    Sky.clear => const [Color(0xFF1B62B5), Color(0xFF3A87D3), Color(0xFF79B3E4)],
    Sky.partly => const [Color(0xFF2C67A6), Color(0xFF5289BD), Color(0xFF86A9C7)],
    Sky.cloudy => const [Color(0xFF4C5E73), Color(0xFF66798E), Color(0xFF8595A6)],
    Sky.fog => const [Color(0xFF616D79), Color(0xFF7A8590), Color(0xFF909AA3)],
    Sky.rain => const [Color(0xFF2F3E50), Color(0xFF47596D), Color(0xFF63758A)],
    Sky.snow => const [Color(0xFF55687F), Color(0xFF718499), Color(0xFF93A3B4)],
    Sky.storm => const [Color(0xFF1F2632), Color(0xFF363F50), Color(0xFF525C6F)],
  };
}

class _CielPainter extends CustomPainter {
  _CielPainter(this.sky, this.day, this.vent, this.t) : super(repaint: t);
  final Sky sky;
  final bool day;
  final double vent;
  final ValueNotifier<double> t;

  @override
  void paint(Canvas c, Size z) {
    final s = t.value, w = z.width, h = z.height, r = Offset.zero & z;
    c.drawRect(r, Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: _ciel(sky, day)).createShader(r));
    final p = Paint();
    if (!day && (sky == Sky.clear || sky == Sky.partly)) {
      for (var i = 0; i < 90; i++) {
        final a = .35 + .5 * (0.5 + .5 * math.sin(s * (.6 + rr(i + 7)) + i));
        p.color = Colors.white.withValues(alpha: a * (.35 + .65 * rr(i + 40)));
        c.drawCircle(Offset(rr(i) * w, rr(i + 200) * h * .75), .6 + rr(i + 90) * 1.2, p);
      }
    }
    if (day && (sky == Sky.clear || sky == Sky.partly)) {
      final o = Offset(w * .82, h * .09), rad = w * (.72 + .03 * math.sin(s * .5));
      c.drawCircle(o, rad, Paint()..shader = RadialGradient(colors: const [Color(0xCCFFF3C4), Color(0x55FFE08A), Color(0x00FFE08A)], stops: const [0, .22, 1]).createShader(Rect.fromCircle(center: o, radius: rad)));
      c.drawCircle(o, 30, Paint()..color = const Color(0xFFFFF6D8)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
    }
    if (sky != Sky.clear) {
      final n = sky == Sky.partly ? 4 : 8;
      final sombre = sky == Sky.rain || sky == Sky.storm;
      for (var i = 0; i < n; i++) {
        final large = w * (.55 + rr(i + 11) * .5), v = (4 + vent * .35) * (.5 + rr(i + 21));
        final x = (rr(i + 31) * (w + large) + s * v) % (w + large) - large / 2;
        final y = h * (.02 + rr(i + 51) * (sky == Sky.partly ? .26 : .34));
        final rr0 = Rect.fromCenter(center: Offset(x, y), width: large, height: large * .42);
        final col = (sombre ? const Color(0xFF1C2430) : Colors.white).withValues(alpha: day ? (sombre ? .34 : .26) : .16);
        c.drawOval(rr0, Paint()..shader = RadialGradient(colors: [col, col.withValues(alpha: 0)]).createShader(rr0));
      }
    }
    if (sky == Sky.fog) {
      for (var i = 0; i < 5; i++) {
        final y = h * (.12 + i * .17) + math.sin(s * .2 + i) * 14;
        final b = Rect.fromLTWH(0, y, w, h * .16);
        c.drawRect(b, Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x00FFFFFF), Color(0x26FFFFFF), Color(0x00FFFFFF)]).createShader(b));
      }
    }
    if (sky == Sky.rain || sky == Sky.storm) {
      p
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 1.3;
      final pente = (vent / 60).clamp(0.0, .6);
      for (var i = 0; i < 110; i++) {
        final v = 620 + rr(i + 5) * 420, l = 13 + rr(i + 9) * 13;
        final y = (rr(i + 300) * (h + 60) + s * v) % (h + 60) - 30, x = (rr(i) * w * 1.3 + y * pente) % (w * 1.3) - w * .1;
        p.color = Colors.white.withValues(alpha: .12 + rr(i + 3) * .2);
        c.drawLine(Offset(x, y), Offset(x + l * pente, y + l), p);
      }
    }
    if (sky == Sky.snow) {
      for (var i = 0; i < 90; i++) {
        final v = 28 + rr(i + 5) * 46;
        final y = (rr(i + 300) * (h + 20) + s * v) % (h + 20) - 10, x = (rr(i) * w + math.sin(s * .7 + i) * 16 + s * vent * .6) % w;
        p.color = Colors.white.withValues(alpha: .35 + rr(i + 3) * .5);
        c.drawCircle(Offset(x, y), 1.2 + rr(i + 77) * 2.4, p);
      }
    }
    if (sky == Sky.storm) {
      final k = s % 7;
      if (k < .28) c.drawRect(r, Paint()..color = Colors.white.withValues(alpha: .28 * (1 - k / .28)));
    }
  }

  @override
  bool shouldRepaint(covariant _CielPainter o) => o.sky != sky || o.day != day || o.vent != vent;
}

class WeekWeatherPage extends StatefulWidget {
  const WeekWeatherPage({super.key});
  @override
  State<WeekWeatherPage> createState() => _WeekWeatherPageState();
}

class _WeekWeatherPageState extends State<WeekWeatherPage> with SingleTickerProviderStateMixin {
  final temps = ValueNotifier<double>(0);
  late final Ticker ticker;
  _Meteo? m;
  bool loading = true;
  int ouvert = -1; // jour déplié
  static const jours = ['Lundi', 'Mardi', 'Mercredi', 'Jeudi', 'Vendredi', 'Samedi', 'Dimanche'];
  static const _gris = Color(0xD9FFFFFF);

  @override
  void initState() {
    super.initState();
    ticker = createTicker((d) => temps.value = d.inMicroseconds / 1e6)..start();
    load();
  }

  Future<void> load() async {
    final x = await _charge();
    if (mounted) setState(() {
      m = x ?? m;
      loading = false;
    });
  }

  @override
  void dispose() {
    ticker.dispose();
    temps.dispose();
    super.dispose();
  }

  Widget carte(String titre, IconData i, Widget enfant, {EdgeInsets pad = const EdgeInsets.fromLTRB(14, 12, 14, 14)}) => Container(
        padding: pad,
        decoration: BoxDecoration(color: const Color(0x3D0B1626), borderRadius: BorderRadius.circular(20), border: Border.all(color: const Color(0x24FFFFFF))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(i, size: 15, color: _gris),
            const SizedBox(width: 6),
            Expanded(child: Text(titre, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _gris, fontSize: 13, fontWeight: FontWeight.w700))),
          ]),
          const SizedBox(height: 10),
          enfant,
        ]),
      );

  /// Bande défilante d'heures ; le lever et le coucher du soleil s'y glissent
  Widget heures(List<_Heure> l, {bool maintenant = false}) {
    final cases = <(DateTime, Widget)>[
      for (var i = 0; i < l.length; i++)
        (
          l[i].at,
          _case(maintenant && i == 0 ? 'Maintenant' : '${l[i].at.hour} h', _icone(l[i].sky, l[i].day), '${l[i].t.round()}°', l[i].pop >= 10 ? '${l[i].pop} %' : '')
        ),
      if (l.isNotEmpty)
        for (final d in m!.jours)
          for (final (x, nom, ic) in [(d.lever, 'Lever', Icons.wb_twilight), (d.coucher, 'Coucher', Icons.nights_stay)])
            if (x != null && x.isAfter(l.first.at) && x.isBefore(l.last.at)) (x, _case(hhmm(x), Icon(ic, size: 24, color: const Color(0xFFFFC46B)), nom, '')),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    return SizedBox(height: 104, child: ListView(scrollDirection: Axis.horizontal, padding: EdgeInsets.zero, children: [for (final c in cases) c.$2]));
  }

  Widget _case(String h, Widget ic, String t, String pop) => SizedBox(
        width: 60,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: SizedBox(
            width: 60,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              FittedBox(fit: BoxFit.scaleDown, child: Text(h, maxLines: 1, style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w700))),
              const SizedBox(height: 7),
              SizedBox(height: 30, child: Center(child: ic)),
              Text(pop, style: const TextStyle(color: Color(0xFF9ED8FF), fontSize: 12, fontWeight: FontWeight.w800)),
              const SizedBox(height: 3),
              FittedBox(fit: BoxFit.scaleDown, child: Text(t, maxLines: 1, style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700))),
            ]),
          ),
        ),
      );

  Widget tuile(String titre, IconData i, String valeur, String bas, [Widget? dessin]) => SizedBox(
        height: 154,
        child: carte(
          titre,
          i,
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(valeur, maxLines: 1, style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w700, height: 1.1)))),
                if (dessin != null) dessin,
              ]),
              const Spacer(),
              Text(bas, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.25)),
            ]),
          ),
        ),
      );

  /// Meilleure heure pour courir d'ici ce soir (ou demain s'il est tard)
  (String, String)? moment() {
    final n = DateTime.now();
    var l = m!.heures.where((h) => h.at.isAfter(n.subtract(const Duration(minutes: 30))) && h.at.day == n.day && h.at.hour >= 7 && h.at.hour <= 20).toList();
    var demain = false;
    if (l.length < 2) {
      final d = DateTime(n.year, n.month, n.day + 1);
      l = m!.heures.where((h) => h.at.year == d.year && h.at.month == d.month && h.at.day == d.day && h.at.hour >= 7 && h.at.hour <= 20).toList();
      demain = true;
    }
    if (l.isEmpty) return null;
    double note(_Heure h) =>
        h.pop * .5 + h.mm * 25 + (h.t - 11).abs() * 1.6 + math.max(0, h.vent - 15) * .8 + (h.day ? 0 : 8) + (h.sky == Sky.storm ? 100 : 0) + (h.sky == Sky.fog ? 8 : 0);
    final b = l.reduce((a, c) => note(c) < note(a) ? c : a);
    final risques = [if (b.pop >= 50) 'pluie probable', if (b.t <= 1) 'attention au verglas', if (b.vent >= 35) 'vent fort', if (!b.day) 'il fera nuit, prends une lampe'];
    return ('${demain ? 'Demain vers' : 'Vers'} ${b.at.hour} h', '${b.t.round()}°, ${b.pop} % de risque de pluie, vent ${b.vent.round()} km/h${risques.isEmpty ? '' : '\n${risques.join(', ')}'}');
  }

  @override
  Widget build(BuildContext context) {
    final x = m;
    var sky = x?.now.sky ?? Sky.partly;
    final h0 = DateTime.now().hour;
    final day = x?.now.day ?? (h0 >= 8 && h0 < 18);
    if (x != null && rainInfo(x.now, DateTime.now()).raining && sky != Sky.snow && sky != Sky.storm) sky = Sky.rain;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: _ciel(sky, day).last,
        body: DefaultTextStyle.merge(
          style: const TextStyle(color: Colors.white),
          child: Stack(children: [
            Positioned.fill(child: RepaintBoundary(child: CustomPaint(painter: _CielPainter(sky, day, x?.now.wind ?? 8, temps)))),
            SafeArea(
              bottom: false,
              child: x == null
                  ? Center(
                      child: loading
                          ? const CircularProgressIndicator(color: Colors.white)
                          : Column(mainAxisSize: MainAxisSize.min, children: [
                              const Text('Météo indisponible pour le moment.'),
                              const SizedBox(height: 10),
                              FilledButton(
                                onPressed: () {
                                  setState(() => loading = true);
                                  load();
                                },
                                child: const Text('Réessayer'),
                              ),
                            ]),
                    )
                  : RefreshIndicator(onRefresh: load, child: contenu(x, sky, day)),
            ),
            SafeArea(child: IconButton(tooltip: 'Retour', icon: const Icon(Icons.arrow_back_ios_new, color: Colors.white), onPressed: () => Navigator.pop(context))),
          ]),
        ),
      ),
    );
  }

  Widget contenu(_Meteo x, Sky sky, bool day) {
    const ombre = [Shadow(color: Color(0x59000000), blurRadius: 12)];
    final n = DateTime.now();
    final suite = x.heures.where((h) => h.at.isAfter(n.subtract(const Duration(hours: 1)))).take(25).toList();
    final act = suite.isEmpty ? null : suite.first;
    final j0 = x.jours.isEmpty ? null : x.jours.first;
    final pluie = rainInfo(x.now, n);
    final mom = moment();
    final lo = x.jours.isEmpty ? 0.0 : x.jours.map((e) => e.min).reduce(math.min);
    final hi = x.jours.isEmpty ? 1.0 : math.max(lo + 1, x.jours.map((e) => e.max).reduce(math.max));
    final uv = act?.uv, vue = act?.vue;
    const pts = ['nord', 'nord-est', 'est', 'sud-est', 'sud', 'sud-ouest', 'ouest', 'nord-ouest'];
    Widget paire(Widget a, Widget b) => Padding(padding: const EdgeInsets.only(top: 10), child: Row(children: [Expanded(child: a), const SizedBox(width: 10), Expanded(child: b)]));
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(16, 26, 16, 24 + MediaQuery.paddingOf(context).bottom),
      children: [
        Text(wPlace, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w600, shadows: ombre)),
        Text(x.now.temp == null ? '--' : ' ${x.now.temp!.round()}°', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 96, fontWeight: FontWeight.w300, height: 1.1, shadows: ombre)),
        Text(skyLabel(sky, day), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w700, shadows: ombre)),
        if (j0 != null) Text('Max. ${j0.max.round()}°   Min. ${j0.min.round()}°', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w600, shadows: ombre)),
        const SizedBox(height: 26),
        carte(pluie.text, pluie.raining || pluie.soon ? Icons.umbrella : Icons.check_circle_outline, heures(suite, maintenant: true)),
        if (mom != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: carte(
              'Meilleur moment pour courir',
              Icons.directions_run,
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(mom.$1, style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800)),
                const SizedBox(height: 2),
                Text(mom.$2, style: const TextStyle(color: Colors.white, fontSize: 15, height: 1.3)),
              ]),
            ),
          ),
        const SizedBox(height: 10),
        carte(
          'Prévisions sur ${x.jours.length} jours',
          Icons.calendar_month,
          Column(children: [
            for (var i = 0; i < x.jours.length; i++) ...[
              if (i > 0) const Divider(height: 1, color: Color(0x2EFFFFFF)),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() => ouvert = ouvert == i ? -1 : i),
                child: Padding(padding: const EdgeInsets.symmetric(vertical: 9), child: ligne(x, i, lo, hi)),
              ),
              if (ouvert == i) Padding(padding: const EdgeInsets.only(bottom: 10), child: heures(x.heures.where((h) => h.at.day == x.jours[i].date.day && h.at.month == x.jours[i].date.month).toList())),
            ],
          ]),
          pad: const EdgeInsets.fromLTRB(14, 12, 14, 6),
        ),
        paire(
          tuile('Ressenti', Icons.thermostat, x.ressenti == null ? '--' : '${x.ressenti!.round()}°', x.ressenti == null || x.now.temp == null ? '' : x.ressenti! <= x.now.temp! - 2 ? 'Le vent et l\u2019humidité rafraîchissent.' : x.ressenti! >= x.now.temp! + 2 ? 'Il paraît plus chaud qu\u2019en vrai.' : 'Proche de la vraie température.'),
          tuile(
            'Vent',
            Icons.air,
            '${(x.now.wind ?? 0).round()} km/h',
            '${x.dir == null ? '' : 'Vient du ${pts[((x.dir! % 360) / 45).round() % 8]}. '}${x.rafales == null ? '' : 'Rafales ${x.rafales!.round()} km/h.'}'.replaceAll('du est', 'de l\u2019est').replaceAll('du ouest', 'de l\u2019ouest'),
            x.dir == null ? null : Transform.rotate(angle: (x.dir! + 180) * math.pi / 180, child: const Icon(Icons.navigation, color: Colors.white, size: 26)),
          ),
        ),
        paire(
          tuile('Pluie du jour', Icons.water_drop, j0 == null ? '--' : '${j0.mm.toStringAsFixed(j0.mm >= 10 ? 0 : 1).replaceAll('.', ',')} mm', x.jours.length > 1 ? 'Demain : ${x.jours[1].mm.toStringAsFixed(1).replaceAll('.', ',')} mm.' : ''),
          tuile('Humidité', Icons.water, x.humidite == null ? '--' : '${x.humidite!.round()} %', act?.rosee == null ? '' : 'Point de rosée : ${act!.rosee!.round()}°.'),
        ),
        paire(
          tuile('Soleil', Icons.wb_twilight, j0?.lever == null ? '--' : (j0!.coucher != null && n.isAfter(j0.lever!) && n.isBefore(j0.coucher!) ? hhmm(j0.coucher!) : hhmm(n.isAfter(j0.lever!) && x.jours.length > 1 && x.jours[1].lever != null ? x.jours[1].lever! : j0.lever!)), j0?.lever == null || j0?.coucher == null ? '' : (n.isAfter(j0!.lever!) && n.isBefore(j0.coucher!) ? 'Coucher du soleil.\nLever : ${hhmm(j0.lever!)}' : 'Lever du soleil.\nCoucher : ${hhmm(j0.coucher!)}')),
          tuile('Indice UV', Icons.wb_sunny_outlined, uv == null ? '--' : '${uv.round()}', uv == null ? '' : '${uv < 3 ? 'Faible' : uv < 6 ? 'Modéré : crème conseillée' : uv < 8 ? 'Élevé : protège-toi' : 'Très élevé : évite le plein soleil'}.${j0?.uv == null ? '' : ' Max. ${j0!.uv!.round()} aujourd\u2019hui.'}'),
        ),
        paire(
          tuile('Visibilité', Icons.visibility, vue == null ? '--' : vue >= 10000 ? '${(vue / 1000).round()} km' : '${(vue / 1000).toStringAsFixed(1).replaceAll('.', ',')} km', vue == null ? '' : vue < 1000 ? 'Brouillard : porte du réfléchissant.' : vue < 5000 ? 'Vue réduite.' : 'Bonne vue.'),
          tuile('Pression', Icons.speed, x.pression == null ? '--' : '${x.pression!.round()} hPa', x.pression == null ? '' : x.pression! >= 1018 ? 'Temps plutôt stable.' : x.pression! <= 1005 ? 'Temps plutôt perturbé.' : 'Dans la moyenne.'),
        ),
        const SizedBox(height: 14),
        const Text('Données : Open-Meteo.com', textAlign: TextAlign.center, style: TextStyle(color: _gris, fontSize: 12)),
      ],
    );
  }

  Widget ligne(_Meteo x, int i, double lo, double hi) {
    final d = x.jours[i];
    return Row(children: [
      SizedBox(width: 92, child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(i == 0 ? 'Aujourd\u2019hui' : i == 1 ? 'Demain' : jours[d.date.weekday - 1], maxLines: 1, softWrap: false, style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700)))),
      SizedBox(
        width: 46,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          _icone(d.sky, true, size: 24),
          if (d.pop >= 10) FittedBox(fit: BoxFit.scaleDown, child: Text('${d.pop} %', maxLines: 1, style: const TextStyle(color: Color(0xFF9ED8FF), fontSize: 12, fontWeight: FontWeight.w800))),
        ]),
      ),
      SizedBox(width: 36, child: Text('${d.min.round()}°', maxLines: 1, softWrap: false, textAlign: TextAlign.right, style: const TextStyle(color: _gris, fontSize: 16, fontWeight: FontWeight.w600))),
      const SizedBox(width: 8),
      Expanded(
        child: LayoutBuilder(builder: (_, c) {
          final a = (d.min - lo) / (hi - lo) * c.maxWidth, b = (d.max - lo) / (hi - lo) * c.maxWidth, w = math.max(8.0, b - a);
          final t = x.now.temp;
          return SizedBox(
            height: 10,
            child: Stack(children: [
              Positioned(left: 0, right: 0, top: 2, height: 6, child: Container(decoration: BoxDecoration(color: const Color(0x33000000), borderRadius: BorderRadius.circular(3)))),
              Positioned(left: math.min(a, c.maxWidth - w), width: w, top: 2, height: 6, child: Container(decoration: BoxDecoration(gradient: LinearGradient(colors: [_teinte(d.min), _teinte(d.max)]), borderRadius: BorderRadius.circular(3)))),
              if (i == 0 && t != null)
                Positioned(left: ((t - lo) / (hi - lo) * c.maxWidth - 5).clamp(0.0, math.max(0.0, c.maxWidth - 10)).toDouble(), top: 0, child: Container(width: 10, height: 10, decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle, border: Border.all(color: const Color(0x66000000), width: 2)))),
            ]),
          );
        }),
      ),
      SizedBox(width: 38, child: Text('${d.max.round()}°', maxLines: 1, softWrap: false, textAlign: TextAlign.right, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800))),
      Icon(ouvert == i ? Icons.expand_less : Icons.expand_more, size: 18, color: const Color(0x99FFFFFF)),
    ]);
  }
}
