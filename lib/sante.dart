import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:health/health.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'data.dart';
import 'main.dart' show Glass;
import 'package:url_launcher/url_launcher.dart';

/// Import des séances de course depuis Apple Santé / Health Connect (60 jours)
/// Détail technique du dernier import (affiché quand aucune séance n'est trouvée)
String santeDiag = '';

Future<String> importSante({int days = 60}) async {
  final h = Health();
  await h.configure();
  if (Platform.isAndroid) {
    final st = await h.getHealthConnectSdkStatus();
    if (st != HealthConnectSdkStatus.sdkAvailable) {
      await h.installHealthConnect();
      return 'Installe Health Connect puis réessaie';
    }
  }
  final types = [HealthDataType.WORKOUT, HealthDataType.HEART_RATE];
  final ok = await h.requestAuthorization(types, permissions: types.map((_) => HealthDataAccess.READ).toList());
  if (ok && Platform.isAndroid) {
    try {
      await const MethodChannel('porcerun/route').invokeMethod('ask');
    } catch (_) {}
  }
  if (!ok) {
    openSanteSettings();
    return Platform.isIOS ? 'Autorise Porce\u2019run dans Santé : Partage › Apps › Porce\u2019run' : 'Autorise Porce\u2019run dans Health Connect';
  }
  if (Platform.isAndroid) {
    try {
      if (!await h.isHealthDataHistoryAuthorized()) await h.requestHealthDataHistoryAuthorization();
    } catch (_) {}
  }
  // foulées : permission facultative, une absence de réponse n'empêche jamais l'import
  var canSteps = false;
  try {
    canSteps = await h.requestAuthorization([HealthDataType.STEPS], permissions: [HealthDataAccess.READ]);
  } catch (_) {}
  final end = DateTime.now(), start = end.subtract(Duration(days: days));
  final ws = await h.getHealthDataFromTypes(types: [HealthDataType.WORKOUT], startTime: start, endTime: end);
  List<HealthDataPoint> hr = [];
  try {
    hr = await h.getHealthDataFromTypes(types: [HealthDataType.HEART_RATE], startTime: start, endTime: end);
  } catch (_) {}
  String permSeances = '?', permCardio = '?';
  try {
    permSeances = '${await h.hasPermissions([HealthDataType.WORKOUT], permissions: [HealthDataAccess.READ])}';
    permCardio = '${await h.hasPermissions([HealthDataType.HEART_RATE], permissions: [HealthDataAccess.READ])}';
  } catch (_) {}
  {
    final types = <String, int>{}, sources = <String>{};
    var valides = 0;
    for (final w in ws) {
      final v = w.value;
      final t = v is WorkoutHealthValue ? v.workoutActivityType.name : w.type.name;
      types[t] = (types[t] ?? 0) + 1;
      sources.add(w.sourceName);
      if (v is WorkoutHealthValue && t.toUpperCase().contains('RUNNING') && (v.totalDistance ?? 0) >= 500 && w.dateTo.difference(w.dateFrom).inSeconds >= 60) valides++;
    }
    santeDiag = 'Plateforme : ${Platform.isIOS ? 'iOS' : 'Android'}\n'
        'Séances lues sur $days jours : ${ws.length}\n'
        'Types : ${types.isEmpty ? 'aucun' : types.entries.map((e) => '${e.key} x${e.value}').join(', ')}\n'
        'Sources : ${sources.isEmpty ? 'aucune' : sources.join(', ')}\n'
        'Courses valables (course, 500 m et 1 min minimum) : $valides\n'
        'Points de fréquence cardiaque : ${hr.length}\n'
        'Pas autorisés : $canSteps\n'
        'Porce\u2019run peut lire les séances : $permSeances\n'
        'Porce\u2019run peut lire le cardio : $permCardio';
  }
  final rows = <Map<String, dynamic>>[];
  for (final w in ws) {
    final v = w.value;
    if (v is! WorkoutHealthValue) continue;
    final t = v.workoutActivityType.name.toUpperCase();
    if (!t.contains('RUNNING')) continue;
    final m = (v.totalDistance ?? 0).toDouble();
    final sec = w.dateTo.difference(w.dateFrom).inSeconds;
    if (m < 500 || sec < 60) continue;
    final b = hr.where((p) => !p.dateFrom.isBefore(w.dateFrom) && !p.dateFrom.isAfter(w.dateTo)).map((p) => (p.value as NumericHealthValue).numericValue.toDouble()).toList();
    final tr = await workoutTrace(w.dateFrom, w.dateTo);
    int? steps;
    if (canSteps) {
      try {
        steps = await h.getTotalStepsInInterval(w.dateFrom, w.dateTo);
      } catch (_) {}
    }
    final kcal = (v.totalEnergyBurned ?? 0).round();
    rows.add({
      if (kcal > 0) 'kcal': kcal,
      if (steps != null && steps > 0) 'steps': steps,
      if (tr.$1.isNotEmpty) 'trace': tr.$1,
      if (tr.$2 > 0) 'elev': tr.$2,
      'km': double.parse((m / 1000).toStringAsFixed(2)),
      'seconds': sec,
      'created_at': w.dateTo.toUtc().toIso8601String(),
      'ext_id': w.uuid,
      'source': Platform.isIOS ? 'sante' : 'healthconnect',
      if (t.contains('WALK') || t.contains('HIK')) 'sport': 'marche',
      if (b.isNotEmpty) 'bpm': (b.reduce((a, c) => a + c) / b.length).round(),
    });
  }
  await enregistrerSeances(rows, start);
  await backfillRoutes();
  if (rows.isNotEmpty) (await SharedPreferences.getInstance()).setString('santeSync', end.toIso8601String());
  return rows.isEmpty ? 'Aucune séance trouvée sur $days jours' : '${rows.length} séances importées ✅';
}

/// Enregistre des séances importées (Santé, Health Connect, Strava…) : sans doublon, sans ressusciter une sortie supprimée
Future<void> enregistrerSeances(List<Map<String, dynamic>> rows, DateTime start) async {
  // ne pas réimporter une sortie que tu as supprimée toi-même
  final oubliees = await santeOubliees();
  rows.removeWhere((r) => oubliees.contains('${r['ext_id']}'));
  // ne pas réimporter une sortie déjà présente (Porce'run, autre source)
  try {
    final have = await sb.from('activities').select('id,km,created_at,trace,bpm,bpm_max,elev,kcal,steps').eq('user_id', sb.auth.currentUser!.id).gte('created_at', start.toUtc().toIso8601String());
    // une course arrêtée trop tôt dans Porce'run ne doit pas cacher la vraie, plus longue, de la montre
    bool coupee(Map h, Map r) => ((r['km'] as num?) ?? 0) > ((h['km'] as num?) ?? 0) * 1.4;
    final seen = <DateTime>[];
    final merges = <(dynamic, Map<String, dynamic>)>[];
    rows.removeWhere((r) {
      final d = DateTime.parse(r['created_at'] as String);
      // sortie déjà enregistrée (ex. « Courir seul ») : on la complète avec le tracé et le cardio de la montre
      for (final h in have) {
        final e = DateTime.tryParse('${h['created_at']}');
        if (e == null || e.difference(d).inMinutes.abs() >= 45 || coupee(h, r)) continue;
        final up = <String, dynamic>{
          if (h['trace'] == null && r['trace'] != null) 'trace': r['trace'],
          if (h['bpm'] == null && r['bpm'] != null) 'bpm': r['bpm'],
          if (h['elev'] == null && r['elev'] != null) 'elev': r['elev'],
          if (h['kcal'] == null && r['kcal'] != null) 'kcal': r['kcal'],
          if (h['steps'] == null && r['steps'] != null) 'steps': r['steps'],
          if (h['bpm_max'] == null && r['bpm_max'] != null) 'bpm_max': r['bpm_max'],
        };
        if (up.isNotEmpty) merges.add((h['id'], up));
      }
      final dup = have.any((h) => (DateTime.tryParse('${h['created_at']}')?.difference(d).inMinutes.abs() ?? 999) < 45 && !coupee(h, r)) || seen.any((e) => e.difference(d).inMinutes.abs() < 45);
      if (!dup) seen.add(d);
      return dup;
    });
    for (final m in merges) {
      try {
        await sb.from('activities').update(m.$2).eq('id', m.$1);
      } catch (_) {}
    }
  } catch (_) {}
  if (rows.isNotEmpty) {
    try {
      await sb.from('activities').upsert(rows, onConflict: 'ext_id', ignoreDuplicates: true);
    } catch (_) {
      for (final r in rows) {
        r.remove('trace');
        r.remove('elev');
        r.remove('kcal');
        r.remove('steps');
      }
      await sb.from('activities').upsert(rows, onConflict: 'ext_id', ignoreDuplicates: true);
    }
  }
}

/// Sorties supprimées par l'utilisateur : on ne les réimporte plus depuis Santé / Health Connect
Future<Set<String>> santeOubliees() async {
  try {
    return ((await SharedPreferences.getInstance()).getStringList('santeOubliees') ?? const <String>[]).toSet();
  } catch (_) {
    return <String>{};
  }
}

Future<void> santeOublier(String extId) async {
  try {
    final p = await SharedPreferences.getInstance();
    final l = p.getStringList('santeOubliees') ?? <String>[];
    if (!l.contains(extId)) await p.setStringList('santeOubliees', [...l, extId]);
  } catch (_) {}
}

DateTime? _dernierEssai;

/// Synchro discrète au démarrage et au retour dans l'appli (si déjà autorisé), au plus toutes les 10 min
Future<bool> autoSante() async {
  final now = DateTime.now();
  if (_dernierEssai != null && now.difference(_dernierEssai!).inMinutes < 10) return false;
  _dernierEssai = now;
  try {
    final p = await SharedPreferences.getInstance();
    final last = DateTime.tryParse(p.getString('santeSync') ?? '');
    if (last == null) return false;
    await importSante(days: 14);
    return true;
  } catch (_) {
    return false;
  }
}

class SanteTile extends StatefulWidget {
  const SanteTile({super.key});
  @override
  State<SanteTile> createState() => _SanteTileState();
}

class _SanteTileState extends State<SanteTile> {
  String? msg;
  bool busy = false;
  bool done = true;
  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => done = p.getString('santeSync') != null);
    });
  }

  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.only(bottom: 10), child: Glass(padding: EdgeInsets.zero, child: tile()));

  Widget tile() => ListTile(
        tileColor: Colors.transparent,
        leading: const Icon(Icons.favorite, color: Color(0xFFE24B4A)),
        title: Text(done ? 'Synchroniser mes sorties' : Platform.isIOS ? 'Importer depuis Apple Santé' : 'Importer depuis Health Connect', style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(msg ?? (done ? 'Il manque une course ? Touche ici pour relire ${Platform.isIOS ? 'Apple Santé' : 'Health Connect'}.' : 'Tes sorties des 2 derniers mois (Apple Watch, Garmin…) avec la fréquence cardiaque')),
        trailing: busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.download),
        onTap: busy
            ? null
            : () async {
                setState(() => busy = true);
                String r;
                try {
                  r = await importSante();
                } catch (e) {
                  r = 'Erreur : $e';
                }
                if (!mounted) return;
                setState(() {
                  busy = false;
                  msg = r;
                });
                if (r.contains('✅')) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(r)));
                  setState(() => done = true);
                } else if (r.startsWith('Aucune séance')) {
                  await showSanteResult(context, r);
                }
              },
      );
}

/// Ouvre directement l'écran d'autorisation (app Santé / Health Connect)
Future<void> openSanteSettings() async {
  try {
    if (Platform.isIOS) {
      await launchUrl(Uri.parse('x-apple-health://'));
    } else {
      await launchUrl(Uri.parse('market://details?id=com.google.android.apps.healthdata'));
    }
  } catch (_) {}
}

/// Affiche le résultat d'un import ; s'il n'y a aucune séance, explique où autoriser l'envoi depuis la montre
Future<void> showSanteResult(BuildContext context, String r) async {
  if (!context.mounted) return;
  if (!r.startsWith('Aucune séance')) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(r)));
    return;
  }
  final ios = Platform.isIOS;
  final hub = ios ? 'Santé' : 'Health Connect';
  await showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Aucune séance trouvée'),
      content: SingleChildScrollView(
        child: Text(
          '${santeDiag.isEmpty ? '' : 'DÉTAIL TECHNIQUE\n$santeDiag\n\n'}'
          'Porce\u2019run lit tes courses dans $hub, mais il n\u2019y en a pas encore.\n\n'
          'Si tu as une montre Garmin, il faut activer l\u2019envoi vers $hub dans l\u2019app Garmin Connect :\n'
          '1. Ouvre Garmin Connect › Plus › Paramètres › Apps connectées › $hub\n'
          '2. Active le partage (séances, fréquence cardiaque, itinéraires)\n'
          '3. Synchronise ta montre, puis refais une course\n'
          '4. Reviens ici et relance l\u2019import\n\n'
          'Les anciennes courses ne sont pas renvoyées : seules les nouvelles arrivent.\n\n'
          'Vérifie aussi dans $hub que Porce\u2019run a bien accès à l\u2019exercice, à la fréquence cardiaque et à l\u2019itinéraire.',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () async {
            try {
              await launchUrl(
                Uri.parse(ios ? 'itms-apps://apps.apple.com/app/id583446403' : 'market://details?id=com.garmin.android.apps.connectmobile'),
                mode: LaunchMode.externalApplication,
              );
            } catch (_) {}
          },
          child: const Text('Ouvrir Garmin Connect'),
        ),
        if (santeDiag.isNotEmpty)
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: santeDiag));
              if (c.mounted) ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content: Text('Détail copié')));
            },
            child: const Text('Copier le détail'),
          ),
        TextButton(onPressed: openSanteSettings, child: Text('Ouvrir $hub')),
        FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Fermer')),
      ],
    ),
  );
}

/// À la première ouverture : quelle montre ? puis « remonter tes données de santé ? » (oui / non)
Future<void> askSanteOnce(BuildContext context) async {
  final p = await SharedPreferences.getInstance();
  if (p.getString('santeSync') != null || p.getBool('santeAnswered') == true) return;
  if (!context.mounted) return;
  final watch = await showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (c) => SimpleDialog(
      title: const Text('Tu as une montre connectée ?'),
      children: [
        for (final w in const [('Apple Watch', '\u231a'), ('Garmin', '\u23f1'), ('Une autre montre', '\u2728')])
          SimpleDialogOption(onPressed: () => Navigator.pop(c, w.$1), child: Text('${w.$2}  ${w.$1}', style: const TextStyle(fontSize: 16))),
        SimpleDialogOption(onPressed: () => Navigator.pop(c, 'aucune'), child: const Text('Non, pas de montre', style: TextStyle(fontSize: 16))),
      ],
    ),
  );
  if (watch == null) return;
  await p.setString('watchKind', watch);
  if (!context.mounted) return;
  final src = Platform.isIOS ? 'Apple Santé' : 'Health Connect';
  final garmin = watch == 'Garmin' ? '\n\nAstuce Garmin : dans l\u2019app Garmin Connect, active l\u2019envoi vers $src.' : '';
  final yes = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (c) => AlertDialog(
      title: const Text('Remonter tes données de santé ?'),
      content: Text('Porce\u2019run peut récupérer tes sorties du dernier mois et plus (jusqu\u2019à 2 mois) depuis $src, avec la fréquence cardiaque et le tracé.$garmin'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Non')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Oui')),
      ],
    ),
  );
  await p.setBool('santeAnswered', true);
  if (yes != true) return;
  final r = await importSante(days: 60).catchError((e) => 'Erreur : $e');
  if (context.mounted) await showSanteResult(context, r);
}


const _wch = MethodChannel('porcerun/watch');

/// Tracé GPS + dénivelé d'un entraînement Santé (iPhone)
Future<(List<List<double>>, int)> workoutTrace(DateTime from, DateTime to) async {
  try {
    final l = await (Platform.isIOS ? _wch : const MethodChannel('porcerun/route')).invokeMethod<List>('route', {'start': from.millisecondsSinceEpoch.toDouble(), 'end': to.millisecondsSinceEpoch.toDouble()});
    final pts = [for (final p in l ?? []) [for (final v in p as List) (v as num).toDouble()]];
    if (pts.length < 2) return (<List<double>>[], 0);
    var gain = 0.0, alt = pts.first[2];
    for (final p in pts) {
      if ((p[2] - alt).abs() >= 2) {
        if (p[2] > alt) gain += p[2] - alt;
        alt = p[2];
      }
    }
    final step = (pts.length / 600).ceil().clamp(1, 1000);
    return ([for (var i = 0; i < pts.length; i += step) [double.parse(pts[i][0].toStringAsFixed(5)), double.parse(pts[i][1].toStringAsFixed(5)), if (pts[i].length > 2) pts[i][2].roundToDouble(), if (pts[i].length > 3) pts[i][3].roundToDouble()]], gain.round());
  } catch (_) {
    return (<List<double>>[], 0);
  }
}

/// Ajoute le tracé aux sorties déjà importées qui n'en ont pas (sans rien supprimer)
Future<void> backfillRoutes() async {
  try {
    final rows = await sb.from('activities').select('id,created_at,seconds').eq('user_id', sb.auth.currentUser!.id).not('source', 'is', null).isFilter('trace', null).limit(60);
    for (final r in rows) {
      final end = DateTime.parse('${r['created_at']}').toLocal();
      final st = end.subtract(Duration(seconds: (r['seconds'] as num).toInt()));
      final tr = await workoutTrace(st, end);
      if (tr.$1.isEmpty) continue;
      await sb.from('activities').update({'trace': tr.$1, if (tr.$2 > 0) 'elev': tr.$2}).eq('id', r['id']);
    }
  } catch (_) {}
}
