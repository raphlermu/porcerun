import 'dart:io';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'gpx.dart';
import 'main.dart';
import 'prefs.dart';
import 'securite.dart';
import 'social.dart';

const kSupaUrl = 'https://udvfkjmnnbpxbcmdvwzv.supabase.co';
const kSupaKey = 'sb_publishable_E312fbYHixh4Aw9aSoqDew_OZb3I3xs';

Future<void> initBackend() => Supabase.initialize(url: kSupaUrl, anonKey: kSupaKey);

SupabaseClient get sb => Supabase.instance.client;

// Profils de tous les coureurs, indexés par identifiant
Map<String, Profile> people = {};
// Courses déjà lancées sur cet appareil (évite d'ouvrir deux fois l'écran de course)
final Set<String> launchedKeys = {};

String launchKey(String runId, DateTime s) => '$runId${s.millisecondsSinceEpoch}';

Map<String, Set<String>> regsCache = {};
Set<String> checkedIn = {};
final Map<String, List<Pt>> routeCache = {};

Future<List<Pt>> routeFor(String id) async {
  final c = routeCache[id];
  if (c != null) return c;
  try {
    final row = await sb.from('runs').select('gpx').eq('id', id).single();
    final g = row['gpx'] as String?;
    final pts = g == null ? <Pt>[] : parseGpx(g);
    routeCache[id] = pts;
    return pts;
  } catch (_) {
    return [];
  }
}

// Infos privées (âge, téléphone) : table à part, lisible par moi seul (voir supabase/security.sql)
Map<String, dynamic>? _myPrivate;
// vrai quand la table profile_private existe côté Supabase
bool privateTable = false;

Future<void> _loadPrivate(String uid) async {
  try {
    final r = await sb.from('profile_private').select().eq('id', uid).maybeSingle();
    privateTable = true;
    _myPrivate = r == null ? null : Map<String, dynamic>.from(r);
  } catch (_) {
    privateTable = false;
  }
}

/// Enregistre âge et téléphone : dans la table privée si elle existe, sinon (ancienne base) dans profiles
Future<void> savePrivate(String uid, int? age, String? tel) async {
  await _loadPrivate(uid);
  final row = <String, dynamic>{'id': uid, 'age': age, 'telephone': tel};
  if (privateTable) {
    await sb.from('profile_private').upsert(row);
    _myPrivate = row;
  } else {
    await sb.from('profiles').update({'age': age, 'telephone': tel}).eq('id', uid);
  }
}

void _applyPrivate() {
  final p = me;
  final r = _myPrivate;
  if (p == null || r == null) return;
  p.age = ((r['age'] ?? 0) as num).toInt();
  p.telephone = r['telephone'] as String?;
}

Future<void> loadAll({bool light = false}) async {
  final uid = sb.auth.currentUser?.id;
  if (uid == null) {
    me = null;
    _myPrivate = null;
    return;
  }
  if (!light || people.isEmpty) {
    final pr = await sb.from('profiles').select();
    final map = <String, Profile>{};
    for (final r in pr) {
      final p = Profile.fromRow(r);
      map[p.id] = p;
    }
    people = map;
    crew
      ..clear()
      ..addAll(map.values.where((p) => p.id != uid));
    await chargeBlocages();
    await _loadPrivate(uid);
    if (privateTable && (map[uid]?.admin ?? false)) {
      // l'admin voit l'âge et le téléphone de tous (règle côté Supabase : voir security.sql)
      try {
        for (final r in await sb.from('profile_private').select()) {
          final p = map['${r['id']}'];
          if (p == null) continue;
          p.age = ((r['age'] ?? 0) as num).toInt();
          p.telephone = r['telephone'] as String?;
        }
      } catch (_) {}
    }
    final rg = await sb.from('registrations').select();
    final regs0 = <String, Set<String>>{};
    final chk = <String>{};
    for (final g in rg) {
      regs0.putIfAbsent(g['run_id'] as String, () => <String>{}).add(g['user_id'] as String);
      if (g['checked_in'] == true) chk.add('${g['run_id']}:${g['user_id']}');
    }
    checkedIn = chk;
    regsCache = regs0;
  }
  me = people[uid];
  _applyPrivate();
  final regs = regsCache;
  List<Map<String, dynamic>> rr;
  try {
    rr = await sb.from('runs').select('id,organizer,run_date,slot,km,level,start_at,lieu,description,event,photo,status').order('run_date', ascending: true);
  } catch (_) {
    try {
      rr = await sb.from('runs').select('id,organizer,run_date,slot,km,level,start_at,lieu,description,photo').order('run_date', ascending: true);
    } catch (_) {
      try {
        rr = await sb.from('runs').select('id,organizer,run_date,slot,km,level,start_at,lieu,description').order('run_date', ascending: true);
      } catch (_) {
        rr = await sb.from('runs').select('id,organizer,run_date,slot,km,level,start_at').order('run_date', ascending: true);
      }
    }
  }
  final now = DateTime.now();
  final list = <Run>[], finies = <Run>[], passees = <Run>[]; // les finies passent après celles à venir
  for (final r in rr) {
    final run = Run.fromRow(r, regs[r['id'] as String] ?? <String>{}, uid);
    // une course reste affichée jusqu'à 22 h le jour même, et au moins 4 h après le départ
    final start = heureSortie(run) ?? DateTime(run.date.year, run.date.month, run.date.day, 22);
    final soir = DateTime(start.year, start.month, start.day, 22), apres = start.add(const Duration(hours: 4));
    if ((apres.isAfter(soir) ? apres : soir).isAfter(now)) {
      (start.add(const Duration(hours: 2)).isAfter(now) ? list : finies).add(run);
    } else if (run.status == null && start.isAfter(now.subtract(const Duration(days: 365)))) {
      passees.insert(0, run);
    }
  }
  runs
    ..clear()
    ..addAll(list)
    ..addAll(finies);
  pastRuns
    ..clear()
    ..addAll(passees);
}

/// Heure de départ d'une sortie (null si elle n'est pas précisée)
DateTime? heureSortie(Run run) {
  if (run.startAt != null) return run.startAt!.toLocal();
  final m = RegExp(r'(\d{1,2})\s*[hH:]\s*(\d{0,2})').firstMatch(run.slot);
  return m == null ? null : DateTime(run.date.year, run.date.month, run.date.day, int.parse(m.group(1)!), int.tryParse(m.group(2) ?? '') ?? 0);
}

/// Sorties du village que j'ai vraiment faites : lancées depuis la sortie, « Je suis là »,
/// ou inscrit avec une course (montre, sortie libre…) au même moment
Set<String> mesSortiesVillage(List acts) {
  final uid = sb.auth.currentUser?.id;
  final out = <String>{for (final x in acts) if (x['run_id'] != null) '${x['run_id']}'};
  if (uid == null) return out;
  for (final run in [...runs, ...pastRuns]) {
    if (run.status != null || out.contains(run.id)) continue;
    final h = heureSortie(run);
    if ((h ?? run.date).isAfter(DateTime.now())) continue;
    if (checkedIn.contains('${run.id}:$uid')) {
      out.add(run.id);
      continue;
    }
    if (!run.ids.contains(uid)) continue;
    for (final x in acts) {
      final fin = DateTime.tryParse('${x['created_at']}')?.toLocal();
      if (fin == null) continue;
      final deb = fin.subtract(Duration(seconds: (x['seconds'] as num?)?.toInt() ?? 0));
      final memeJour = deb.year == run.date.year && deb.month == run.date.month && deb.day == run.date.day;
      if (h == null ? memeJour : deb.difference(h).inMinutes.abs() <= 90) {
        out.add(run.id);
        break;
      }
    }
  }
  return out;
}

/// Sorties terminées des 12 derniers mois, la plus récente d'abord
final pastRuns = <Run>[];

/// Membres en train de courir (position partagée depuis moins de 3 minutes)
final enCourse = ValueNotifier<List<Profile>>(const []);

Future<List<Profile>> loadEnCourse() async {
  final now = DateTime.now(), lim = now.subtract(const Duration(minutes: 3));
  final out = <Profile>[];
  for (final r in await sb.from('live_positions').select('user_id,run_id,updated_at')) {
    final p = people['${r['user_id']}'];
    if (p == null || p.id == me?.id || !(DateTime.tryParse('${r['updated_at']}')?.toLocal().isAfter(lim) ?? false)) continue;
    // « Je pars » partage aussi une position : avant le départ, la personne est en route, elle ne court pas
    final run = runs.where((x) => x.id == '${r['run_id']}').firstOrNull;
    final depart = run == null ? null : (run.startAt ?? runStart(run));
    if (depart != null && depart.isAfter(now)) continue;
    out.add(p);
  }
  enCourse.value = out;
  return out;
}

Future<void> joinRun(Run r) async {
  await sb.from('registrations').insert({'run_id': r.id});
  r.ids.add(me!.id);
  r.joined = true;
}

Future<void> leaveRun(Run r) async {
  await sb.from('registrations').delete().eq('run_id', r.id).eq('user_id', me!.id);
  r.ids.remove(me!.id);
  r.joined = false;
}

Future<DateTime> startForAll(Run r) async {
  final s = DateTime.now().add(const Duration(seconds: 12));
  await sb.from('runs').update({'start_at': s.toUtc().toIso8601String()}).eq('id', r.id);
  launchedKeys.add(launchKey(r.id, s));
  return s;
}


/// Courses gardées sur le téléphone quand l'envoi a échoué (réseau coupé en forêt…)
Future<void> _garder(Map<String, dynamic> row) async {
  final p = await SharedPreferences.getInstance();
  await p.setStringList('coursesEnAttente', [...p.getStringList('coursesEnAttente') ?? const <String>[], jsonEncode(row)]);
}

bool _envoiEnCours = false;

/// Renvoie les courses en attente. Nombre de courses envoyées.
Future<int> envoyerEnAttente() async {
  if (_envoiEnCours || sb.auth.currentUser == null) return 0;
  _envoiEnCours = true;
  var n = 0;
  try {
    final p = await SharedPreferences.getInstance();
    final uid = sb.auth.currentUser!.id;
    for (final x in List<String>.of(p.getStringList('coursesEnAttente') ?? const <String>[])) {
      final row = Map<String, dynamic>.from(jsonDecode(x) as Map);
      if (row['user_id'] != uid) continue; // course d'un autre compte sur ce téléphone
      if (!await _inserer(row)) continue;
      n++;
      await p.setStringList('coursesEnAttente', [...p.getStringList('coursesEnAttente') ?? const <String>[]]..remove(x));
    }
  } catch (_) {
  } finally {
    _envoiEnCours = false;
  }
  return n;
}

/// Essaie la course complète, puis sans la sortie de groupe (elle a pu être supprimée), puis l'essentiel
Future<bool> _inserer(Map<String, dynamic> row) async {
  const base = {'km', 'seconds', 'created_at', 'user_id'};
  final essais = [
    row,
    if (row.containsKey('run_id')) {...row}..remove('run_id'),
    // sans le détail : jamais pour une course privée, elle deviendrait publique
    if (row['private'] != true) {for (final e in row.entries) if (base.contains(e.key)) e.key: e.value},
  ];
  for (final r in essais) {
    try {
      await sb.from('activities').insert(r).timeout(const Duration(seconds: 15));
      return true;
    } on PostgrestException catch (_) {
      continue; // refusé par le serveur : on simplifie
    } catch (_) {
      return false; // pas de réseau : inutile d'insister
    }
  }
  return false;
}

/// Renvoie true si la course est en ligne, false si elle attend sur le téléphone
Future<bool> saveActivity(double km, int seconds, String runId, {bool priv = false, List<Pt> trail = const [], List<List<num>> at = const [], List<int> splits = const [], List<int> hrs = const [], double elev = 0}) async {
  final row = <String, dynamic>{'user_id': sb.auth.currentUser!.id, 'km': double.parse(km.toStringAsFixed(2)), 'seconds': seconds, 'created_at': DateTime.now().toUtc().toIso8601String()};
  if (runId.isNotEmpty) row['run_id'] = runId;
  final extra = <String, dynamic>{if (priv) 'private': true, if (!Prefs.blurEnds.value) 'show_ends': true};
  if (trail.length > 1) {
    final step = (trail.length / 600).ceil().clamp(1, 1000);
    extra['trace'] = [for (var i = 0; i < trail.length; i += step) [double.parse(trail[i].lat.toStringAsFixed(5)), double.parse(trail[i].lon.toStringAsFixed(5)), if (at.length == trail.length) ...at[i]]];
  }
  if (splits.isNotEmpty) extra['splits'] = splits;
  if (hrs.isNotEmpty) {
    extra['bpm'] = (hrs.reduce((a, b) => a + b) / hrs.length).round();
    extra['bpm_max'] = hrs.reduce((a, b) => a > b ? a : b);
  }
  if (elev > 0) extra['elev'] = elev.round();
  final tout = {...row, ...extra};
  if (await _inserer(tout)) return true;
  await _garder(tout);
  return false;
}

class Stats {
  const Stats(this.count, this.totalKm, this.totalSec, this.longestKm, this.bestPace, this.recentPace, this.weekKm, [this.premiere]);

  /// Toute première sortie enregistrée, quelle que soit la période demandée
  final DateTime? premiere;
  final int count;
  final double totalKm;
  final int totalSec;
  final double longestKm;
  final double bestPace;
  final double recentPace;
  final double weekKm;
}

/// [until] : fin de la période, non comprise
Future<Stats?> myStats({DateTime? since, DateTime? until}) async {
  final uid = sb.auth.currentUser?.id;
  if (uid == null) return null;
  List all;
  try {
    all = await sb.from('activities').select('km,seconds,created_at,source,sport').eq('user_id', uid).order('created_at', ascending: false);
  } catch (_) {
    all = await sb.from('activities').select('km,seconds,created_at').eq('user_id', uid).order('created_at', ascending: false);
  }
  // pas de marche, et pas de doublon : une même sortie peut venir de Porce'run, de la montre, de Strava… (fins à moins de 45 min d'écart)
  final kept = dedupeActs([for (final r in all) if (r['sport'] != 'marche') r]);
  final rows = kept.where((r) {
    final d = DateTime.tryParse('${r['created_at']}');
    return (since == null || (d != null && !d.isBefore(since))) && (until == null || (d != null && d.isBefore(until)));
  }).toList();
  var tk = 0.0, ts = 0, longest = 0.0, best = 0.0, wk = 0.0;
  final now = DateTime.now();
  final weekAgo = DateTime(now.year, now.month, now.day).subtract(Duration(days: now.weekday - 1));
  final recent = <double>[];
  for (final r in rows) {
    final k = (r['km'] as num).toDouble();
    final s = (r['seconds'] as num).toInt();
    tk += k;
    ts += s;
    if (k > longest) longest = k;
    if (k >= 1) {
      final p = s / k;
      if (best == 0 || p < best) best = p;
      if (recent.length < 5) recent.add(p);
    }
    final d = DateTime.tryParse('${r['created_at']}');
    if (d != null && d.isAfter(weekAgo)) wk += k;
  }
  final rp = recent.isEmpty ? 0.0 : recent.reduce((a, b) => a + b) / recent.length;
  return Stats(rows.length, tk, ts, longest, best, rp, wk, kept.isEmpty ? null : DateTime.tryParse('${kept.last['created_at']}')?.toLocal());
}


// ---------------------------------------------------------------------------
// Boîte de réception façon Messenger
// ---------------------------------------------------------------------------

class Conv {
  Conv({required this.key, this.person, this.runId, required this.title, required this.last, required this.at, required this.lastFromMe, this.lastSender});
  final String key;
  final Profile? person;
  final String? runId;
  final String title;
  final String last;
  final DateTime at;
  final bool lastFromMe;
  final String? lastSender;
  bool unread = false;
}

List<Conv> convs = [];
int unreadCount = 0;
String? openChat;
Map<String, int> _lastRead = {};
bool _readLoaded = false;

Future<void> _loadRead() async {
  if (_readLoaded) return;
  try {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString('lastRead');
    if (raw != null) _lastRead = Map<String, int>.from((jsonDecode(raw) as Map).map((k, v) => MapEntry('$k', (v as num).toInt())));
  } catch (_) {}
  _readLoaded = true;
}

Future<void> markRead(String key) async {
  _lastRead[key] = DateTime.now().millisecondsSinceEpoch;
  for (final c in convs) {
    if (c.key == key) c.unread = false;
  }
  unreadCount = convs.where((c) => c.unread).length;
  try {
    final p = await SharedPreferences.getInstance();
    await p.setString('lastRead', jsonEncode(_lastRead));
  } catch (_) {}
}

Future<void> loadConvs() async {
  final uid = sb.auth.currentUser?.id;
  if (uid == null) return;
  await _loadRead();
  final out = <String, Conv>{};
  try {
    final dm = await sb.from('messages').select('from_id,to_id,body,created_at').order('created_at', ascending: false).limit(400);
    for (final m in dm) {
      final other = (m['from_id'] == uid ? m['to_id'] : m['from_id']) as String;
      final key = 'dm:$other';
      if (out.containsKey(key) || bloques.contains(other)) continue;
      final p = people[other];
      out[key] = Conv(key: key, person: p, title: p?.full ?? 'Coureur', last: '${m['body']}', at: DateTime.parse('${m['created_at']}').toLocal(), lastFromMe: m['from_id'] == uid, lastSender: m['from_id'] as String?);
    }
  } catch (_) {}
  try {
    final rm = await sb.from('run_messages').select('run_id,user_id,body,created_at').order('created_at', ascending: false).limit(400);
    for (final m in rm) {
      final rid = m['run_id'] as String;
      final key = 'run:$rid';
      if (out.containsKey(key) || bloques.contains('${m['user_id']}')) continue;
      Run? r;
      for (final x in [...runs, ...pastRuns]) {
        if (x.id == rid) r = x;
      }
      out[key] = Conv(key: key, runId: rid, title: r == null ? 'Sortie' : 'Sortie du ${r.long.toLowerCase()}', last: '${m['body']}', at: DateTime.parse('${m['created_at']}').toLocal(), lastFromMe: m['user_id'] == uid, lastSender: m['user_id'] as String?);
    }
  } catch (_) {}
  final list = out.values.toList()..sort((a, b) => b.at.compareTo(a.at));
  for (final c in list) {
    final lr = _lastRead[c.key] ?? 0;
    c.unread = !c.lastFromMe && c.at.millisecondsSinceEpoch > lr && c.key != openChat;
  }
  convs = list;
  unreadCount = list.where((c) => c.unread).length;
}


Future<void> checkIn(String runId, bool v) async {
  await sb.from('registrations').update({'checked_in': v}).eq('run_id', runId).eq('user_id', me!.id);
  final k = '$runId:${me!.id}';
  if (v) {
    checkedIn.add(k);
  } else {
    checkedIn.remove(k);
  }
}

// Heure de départ d'une course à partir de son créneau (« 9h30 – 12h »)
DateTime? runStart(Run r) {
  final m = RegExp(r'(\d{1,2})h(\d{2})?').firstMatch(r.slot);
  if (m == null) return null;
  return DateTime(r.date.year, r.date.month, r.date.day, int.parse(m.group(1)!), int.parse(m.group(2) ?? '0'));
}

class LivePos {
  const LivePos(this.userId, this.pt, this.speed, this.at);
  final String userId;
  final Pt pt;
  final double speed;
  final DateTime at;
}

Future<void> sharePosition(String runId, Pt p, double speed) async {
  await sb.from('live_positions').upsert({'user_id': me!.id, 'run_id': runId, 'lat': p.lat, 'lon': p.lon, 'speed': speed, 'updated_at': DateTime.now().toUtc().toIso8601String()});
}

Future<void> stopSharing() async {
  await sb.from('live_positions').delete().eq('user_id', me!.id);
}

Future<List<LivePos>> positionsFor(String runId) async {
  final rows = await sb.from('live_positions').select().eq('run_id', runId);
  final limit = DateTime.now().subtract(const Duration(minutes: 5));
  final out = <LivePos>[];
  for (final r in rows) {
    final at = DateTime.parse('${r['updated_at']}').toLocal();
    if (at.isBefore(limit)) continue;
    out.add(LivePos(r['user_id'] as String, Pt((r['lat'] as num).toDouble(), (r['lon'] as num).toDouble()), ((r['speed'] ?? 0) as num).toDouble(), at));
  }
  return out;
}


// Statut « en ligne » : on note l'heure de la dernière activité (au plus une fois par minute)
DateTime? _lastTouch;
bool _platformSaved = false;
Future<void> touchSeen({bool force = false}) async {
  final uid = sb.auth.currentUser?.id;
  if (uid == null) return;
  final now = DateTime.now();
  if (!force && _lastTouch != null && now.difference(_lastTouch!).inSeconds < 60) return;
  _lastTouch = now;
  try {
    await sb.from('profiles').update({'last_seen': now.toUtc().toIso8601String()}).eq('id', uid);
  } catch (_) {}
  if (!_platformSaved) {
    _platformSaved = true;
    try {
      await sb.from('profiles').update({'platform': Platform.isIOS ? 'ios' : 'android'}).eq('id', uid);
      await sb.from('profiles').update({'app_build': const int.fromEnvironment('BUILD', defaultValue: 0)}).eq('id', uid);
    } catch (_) {}
  }
}


/// Une même sortie peut arriver par Porce'run, la montre, Strava… : on n'en garde qu'une (fins à moins de 45 min, même coureur)
List<Map<String, dynamic>> dedupeActs(List rows) {
  final sorted = [for (final r in rows) Map<String, dynamic>.from(r as Map)]
    ..sort((a, b) => (a['source'] == null ? 0 : 1).compareTo(b['source'] == null ? 0 : 1));
  final kept = <Map<String, dynamic>>[];
  double km(Map r) => (r['km'] as num?)?.toDouble() ?? 0;
  for (final r in sorted) {
    final d = DateTime.tryParse('${r['created_at']}');
    if (d == null) continue;
    final i = kept.indexWhere((k) => '${k['user_id']}' == '${r['user_id']}' && DateTime.parse('${k['created_at']}').difference(d).inMinutes.abs() < 45);
    if (i < 0) {
      kept.add(r);
    } else if (km(r) > km(kept[i]) * 1.4) {
      kept[i] = r; // enregistrement coupé trop tôt : on garde la sortie complète
    }
  }
  kept.sort((a, b) => '${b['created_at']}'.compareTo('${a['created_at']}'));
  return kept;
}
