import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'data.dart';
import 'gpx.dart';
import 'nav.dart';
import 'parcours.dart';
import 'glucose.dart';

/// Lien avec l'Apple Watch + notifications de virage (toutes les montres)
const _ch = MethodChannel('porcerun/watch');
final _notif = FlutterLocalNotificationsPlugin();
bool _notifReady = false;
String wTurnText = '';
bool wTurnLeft = true;
double wTurnDist = 0;
int wBpm = 0;
/// Appelé quand on termine la sortie depuis la montre
void Function()? onWatchStop;

Future<void> initWatch() async {
  try {
    await _notif.initialize(const InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      iOS: DarwinInitializationSettings(requestAlertPermission: false, requestBadgePermission: false, requestSoundPermission: false),
    ));
    _notifReady = true;
  } catch (_) {}
  if (!Platform.isIOS) return;
  _ch.setMethodCallHandler((c) async {
    if (c.method != 'fromWatch') return;
    final m = Map<String, dynamic>.from(c.arguments as Map);
    if (m['type'] == 'hr') wBpm = (m['bpm'] as num).toInt();
    if (m['type'] == 'watchStop') onWatchStop?.call();
    if (m['type'] == 'askBG') {
      // sortie lancée depuis la montre : le téléphone lit la glycémie et la renvoie
      try {
        _low = await glucoseLow();
        final g = await readGlucose();
        final ok = g != null && g.minutes <= 15;
        await _ch.invokeMethod('message', {'type': 'bg', 'bg': ok ? g.label : '', 'bgv': ok ? g.value : 0, 'bga': ok ? g.arrow : '', 'low': ok && (g.value < _low || DateTime.now().difference(_dropAt).inMinutes < 5)});
      } catch (_) {}
    }
    if (m['type'] == 'done') {
      try {
        await saveActivity((m['km'] as num).toDouble(), (m['sec'] as num).toInt(), '');
      } catch (_) {}
    }
  });
  syncWatch();
}

List<List<double>> _pts(List<Pt> p, [int max = 400]) {
  final step = (p.length / max).ceil().clamp(1, 1000);
  return [for (var i = 0; i < p.length; i += step) [double.parse(p[i].lat.toStringAsFixed(5)), double.parse(p[i].lon.toStringAsFixed(5))]];
}

List<List<double>> _turns(List<Pt> p) => [for (final t in findTurns(p)) [p[t.index].lat, p[t.index].lon, t.left ? 1.0 : 0.0]];

/// Envoie les parcours du village et les chemins (champs, forêt) à la montre
Future<void> syncWatch() async {
  if (!Platform.isIOS) return;
  try {
    final list = await loadParcours();
    final ctx = <String, dynamic>{
      'parcours': [for (final p in list.take(20)) {'id': '${p.id}', 'name': p.name, 'km': p.km, 'pts': _pts(p.pts, 300), 'turns': _turns(p.pts)}],
    };
    final ch = await _chemins(list);
    if (ch.isNotEmpty) ctx['chemins'] = ch;
    await _ch.invokeMethod('context', ctx);
  } catch (_) {}
}

Future<List<Map<String, dynamic>>> _chemins(List<Parcours> list) async {
  final sp = await SharedPreferences.getInstance();
  final cached = sp.getString('chemins');
  final at = DateTime.tryParse(sp.getString('cheminsAt') ?? '');
  if (cached != null && at != null && DateTime.now().difference(at).inDays < 7) {
    return (jsonDecode(cached) as List).cast<Map<String, dynamic>>();
  }
  final all = [for (final p in list) ...p.pts];
  if (all.isEmpty) return [];
  var s = all.first.lat, n = s, w = all.first.lon, e = w;
  for (final p in all) {
    if (p.lat < s) s = p.lat;
    if (p.lat > n) n = p.lat;
    if (p.lon < w) w = p.lon;
    if (p.lon > e) e = p.lon;
  }
  const m = 0.01;
  final q = '[out:json][timeout:25];way["highway"~"^(track|path|footway|bridleway)\$"](${s - m},${w - m},${n + m},${e + m});out geom;';
  final r = await http.post(Uri.parse('https://overpass-api.de/api/interpreter'), headers: {'User-Agent': 'Porcerun/1.0 (fr.raphael.runapp)'}, body: {'data': q}).timeout(const Duration(seconds: 30));
  if (r.statusCode != 200) return [];
  final els = (jsonDecode(r.body)['elements'] as List?) ?? [];
  final out = <Map<String, dynamic>>[];
  for (final el in els.take(500)) {
    final g = (el['geometry'] as List?) ?? [];
    if (g.length < 2) continue;
    final pts = [for (final p in g) Pt((p['lat'] as num).toDouble(), (p['lon'] as num).toDouble())];
    out.add({'k': el['tags']?['highway'] == 'track' ? 'track' : 'path', 'p': _pts(pts, 40)});
  }
  sp.setString('chemins', jsonEncode(out));
  sp.setString('cheminsAt', DateTime.now().toIso8601String());
  return out;
}

Future<void> watchStart(List<Pt> route, String title) async {
  wBpm = 0;
  if (!Platform.isIOS) return;
  try {
    await _ch.invokeMethod('launch');
    await _ch.invokeMethod('context', {'route': _pts(route), 'turns': _turns(route), 'title': title, 'at': DateTime.now().millisecondsSinceEpoch});
  } catch (_) {}
}

int _lastLive = 0;
int _low = 80;
DateTime _dropAt = DateTime(2000);
Future<void> initGlucoseLow() async {
  _low = await glucoseLow();
  onGlucoseDrop = (d) {
    _dropAt = DateTime.now();
    if (_notifReady) {
      _notif.show(78, 'Glycémie en chute rapide', '−$d mg/dL d\u2019un coup (${glucoseNow.value?.label ?? ''})', const NotificationDetails(
        android: AndroidNotificationDetails('glycemie', 'Glycémie', importance: Importance.high, priority: Priority.high),
        iOS: DarwinNotificationDetails(presentAlert: true, presentSound: true, interruptionLevel: InterruptionLevel.timeSensitive),
      )).catchError((_) {});
    }
  };
}
void watchLive(double km, int sec) {
  if (!Platform.isIOS || sec == _lastLive || sec % 2 != 0) return;
  _lastLive = sec;
  String pace = '';
  if (km > 0.05) {
    final p = sec / km;
    pace = "${p ~/ 60}'${(p % 60).round().toString().padLeft(2, '0')}\"";
  }
  final g = glucoseNow.value;
  _ch.invokeMethod('message', {'type': 'live', 'km': km, 'sec': sec, 'pace': pace, 'turn': wTurnText, 'left': wTurnLeft, 'dist': wTurnDist, 'bg': g == null || g.minutes > 15 ? '' : g.label, 'bgv': g == null || g.minutes > 15 ? 0 : g.value, 'bga': g == null || g.minutes > 15 ? '' : g.arrow, 'low': g != null && g.minutes <= 15 && (g.value < _low || DateTime.now().difference(_dropAt).inMinutes < 5)}).catchError((_) {});
}

/// Virage : notification (relayée par toutes les montres) + vibration Apple Watch
void notifyTurn(String text, {bool now = false}) {
  if (_notifReady) {
    _notif.show(77, 'Porce’run', text, const NotificationDetails(
      android: AndroidNotificationDetails('guidage', 'Guidage', importance: Importance.high, priority: Priority.high, timeoutAfter: 15000),
      iOS: DarwinNotificationDetails(presentAlert: true, presentSound: true, interruptionLevel: InterruptionLevel.timeSensitive),
    )).catchError((_) {});
  }
  if (now && Platform.isIOS) _ch.invokeMethod('message', {'type': 'turnNow'}).catchError((_) {});
}

void watchStop() {
  wTurnText = '';
  if (_notifReady) _notif.cancel(77).catchError((_) {});
  if (Platform.isIOS) _ch.invokeMethod('message', {'type': 'stop'}).catchError((_) {});
}


/// Type de sol sous le coureur (OpenStreetMap) : bitume, chemin forestier, terre, herbe…
Future<String?> surfaceAt(Pt p) async {
  try {
    final q = '[out:json][timeout:8];way(around:18,${p.lat},${p.lon})[highway];out tags 3;';
    final r = await http.post(Uri.parse('https://overpass-api.de/api/interpreter'), headers: {'User-Agent': 'Porcerun/1.0 (fr.raphael.runapp)'}, body: {'data': q}).timeout(const Duration(seconds: 10));
    final els = (jsonDecode(r.body)['elements'] as List?) ?? [];
    if (els.isEmpty) return null;
    final t = Map<String, dynamic>.from(els.first['tags'] as Map);
    final hw = '${t['highway']}', sf = '${t['surface'] ?? ''}', tt = '${t['tracktype'] ?? ''}';
    if (['asphalt', 'concrete', 'paved', 'concrete:plates'].contains(sf)) return '🛣️ Bitume';
    if (['paving_stones', 'sett', 'cobblestone'].contains(sf)) return '🧱 Pavés';
    if (['gravel', 'fine_gravel', 'compacted', 'pebblestone'].contains(sf)) return '🪨 Gravier';
    if (['grass', 'grass_paver'].contains(sf)) return '🌿 Herbe';
    if (['dirt', 'earth', 'ground', 'mud', 'sand', 'unpaved'].contains(sf)) return hw == 'path' ? '🌲 Sentier en terre' : '🟤 Chemin de terre';
    if (hw == 'track') return tt == 'grade1' ? '🪨 Chemin stabilisé' : '🌾 Chemin de champ / forêt';
    if (hw == 'path' || hw == 'bridleway') return '🌲 Sentier';
    if (hw == 'footway' || hw == 'pedestrian') return '🚶 Trottoir / allée';
    if (hw == 'cycleway') return '🚲 Piste cyclable';
    if (hw == 'steps') return '🪜 Escaliers';
    return '🛣️ Route';
  } catch (_) {
    return null;
  }
}


/// « Sortie en direct » sur l'écran verrouillé et la Dynamic Island (iPhone)
const _liveCh = MethodChannel('porcerun/live');
int _lastLiveAct = -1;

String _paceText(double km, int sec) {
  if (km <= 0.05) return '';
  final p = sec / km;
  return "${p ~/ 60}'${(p % 60).round().toString().padLeft(2, '0')}\"";
}

void liveActStart(String title) {
  if (!Platform.isIOS) return;
  _lastLiveAct = -1;
  _liveCh.invokeMethod('start', {'title': title.isEmpty ? 'Sortie en direct' : title, 'km': 0.0, 'sec': 0, 'pace': '', 'paused': false}).catchError((_) {});
}

void liveActUpdate(double km, int sec, {bool paused = false, bool force = false, int elev = 0}) {
  if (!Platform.isIOS) return;
  if (!force && (sec == _lastLiveAct || sec % 3 != 0)) return;
  _lastLiveAct = sec;
  final g = glucoseNow.value;
  final okG = g != null && g.minutes <= 15;
  final turn = wTurnText.isEmpty ? '' : (wTurnDist < 30 ? 'Maintenant' : '${(wTurnDist / 10).round() * 10} m');
  _liveCh.invokeMethod('update', {'km': km, 'sec': sec, 'pace': _paceText(km, sec), 'paused': paused, 'bpm': wBpm, 'bg': okG ? '${g.value}' : '', 'bga': okG ? g.arrow : '', 'turn': turn, 'left': wTurnLeft, 'elev': elev}).catchError((_) {});
}

void liveActEnd() {
  if (!Platform.isIOS) return;
  _liveCh.invokeMethod('end').catchError((_) {});
}
