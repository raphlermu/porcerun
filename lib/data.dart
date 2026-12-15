import 'package:supabase_flutter/supabase_flutter.dart';
import 'main.dart';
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

Future<void> loadAll() async {
  final uid = sb.auth.currentUser?.id;
  if (uid == null) {
    me = null;
    return;
  }
  final pr = await sb.from('profiles').select();
  final map = <String, Profile>{};
  for (final r in pr) {
    final p = Profile.fromRow(r);
    map[p.id] = p;
  }
  people = map;
  me = map[uid];
  crew
    ..clear()
    ..addAll(map.values.where((p) => p.id != uid));
  final rr = await sb.from('runs').select().order('run_date');
  final rg = await sb.from('registrations').select();
  final regs = <String, Set<String>>{};
  for (final g in rg) {
    regs.putIfAbsent(g['run_id'] as String, () => <String>{}).add(g['user_id'] as String);
  }
  final limit = DateTime.now().subtract(const Duration(days: 1));
  final list = <Run>[];
  for (final r in rr) {
    final run = Run.fromRow(r, regs[r['id'] as String] ?? <String>{}, uid);
    if (run.date.isAfter(limit)) list.add(run);
  }
  runs
    ..clear()
    ..addAll(list);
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
