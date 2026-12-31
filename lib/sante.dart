import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:health/health.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'data.dart';
import 'main.dart' show Glass, km1;
import 'look.dart';
import 'prefs.dart';
import 'package:url_launcher/url_launcher.dart';
import 'gpx.dart';
import 'montre.dart';

/// Import des séances de course depuis Apple Santé / Health Connect (60 jours)
/// Détail technique du dernier import (affiché quand aucune séance n'est trouvée)
String santeDiag = '';

/// Pourquoi la dernière lecture n'a rien donné
enum Souci { aucun, pasInstalle, droits, lecture, vide, pasCourse, sansDistance, delai, envoi }

Souci santeSouci = Souci.aucun;

/// Android : courses dont le tracé GPS est lisible, bloqué par une autorisation, ou jamais envoyé par la montre
int tracesOui = 0, tracesBloques = 0, tracesSans = 0;

Future<void> _compteTraces(DateTime start, DateTime end, bool demander) async {
  try {
    final m = await _rch.invokeMethod<Map>('traces', {'start': start.millisecondsSinceEpoch, 'end': end.millisecondsSinceEpoch, 'demander': demander});
    tracesOui = (m?['oui'] as num?)?.toInt() ?? 0;
    tracesBloques = (m?['bloque'] as num?)?.toInt() ?? 0;
    tracesSans = (m?['sans'] as num?)?.toInt() ?? 0;
  } catch (_) {}
}

/// Ce qu'il faut dire du tracé après une synchronisation ; vide si tout va bien
String noteTraces() => tracesBloques > 0
    ? 'Le parcours sur la carte est encore bloqué. Touche « Recommencer » et autorise les parcours, pour toutes tes courses si Android te le propose.'
    : tracesSans > 0 && tracesOui == 0
        ? 'Ta montre partage la course, mais pas le parcours. Pour l\u2019avoir sur la carte : accueil › Importer, avec le fichier GPX ou FIT de la course.'
        : '';

/// Propose une fois d'afficher les parcours, quand seule l'autorisation d'Android les bloque
Future<void> demandeTracesOnce(BuildContext context) async {
  if (!Platform.isAndroid || tracesBloques == 0) return;
  final p = await SharedPreferences.getInstance();
  if (p.getBool('tracesDemandees') == true || !context.mounted) return;
  await p.setBool('tracesDemandees', true);
  if (!context.mounted) return;
  final oui = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Voir tes parcours sur la carte ?'),
      content: const Text('Tes courses arrivent, mais Android bloque leur tracé GPS. Il va te demander l\u2019autorisation : choisis toutes tes courses s\u2019il te le propose.\n\nTon départ et ton arrivée restent masqués aux autres.', style: TextStyle(fontSize: 16, height: 1.35)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Plus tard')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Autoriser')),
      ],
    ),
  );
  if (oui == true && context.mounted) await synchroniserVisible(context);
}
int _nbSeances = 0, _nbSansDistance = 0;
Set<String> _sources = {};

/// La raison en clair, puis quoi faire
(String, String) raisonSante(String? montre) {
  final ios = Platform.isIOS, hub = ios ? 'Apple Santé' : 'Health Connect';
  final garmin = montre == 'Garmin';
  final appli = garmin ? 'Garmin Connect' : montre == 'Apple Watch' ? 'l\u2019app Exercice de ta montre' : 'l\u2019appli de ta montre';
  switch (santeSouci) {
    case Souci.pasInstalle:
      return ('Health Connect n\u2019est pas prêt sur ton téléphone.', 'C\u2019est lui qui fait le lien entre ta montre et Porce\u2019run. Installe-le ou mets-le à jour depuis le Play Store, puis recommence.');
    case Souci.droits:
      return ('Porce\u2019run n\u2019a pas le droit de lire tes courses.', ios ? 'Ouvre Santé, touche ta photo, puis Apps, puis Porce\u2019run, et active tout.' : 'Ouvre Health Connect, puis Autorisations des applis, puis Porce\u2019run, et active au moins « Exercice » et « Distance ».');
    case Souci.lecture:
      return ('$hub n\u2019a pas répondu.', 'Ferme complètement Porce\u2019run, rouvre-la et recommence. Si ça continue, redémarre le téléphone.');
    case Souci.delai:
      return ('La recherche a pris trop de temps.', 'Vérifie ta connexion internet, garde l\u2019appli ouverte et recommence.');
    case Souci.envoi:
      return ('Tes courses n\u2019ont pas pu être enregistrées.', 'C\u2019est sûrement la connexion internet. Vérifie-la et recommence.');
    case Souci.pasCourse:
      return ('J\u2019ai trouvé $_nbSeances activité${_nbSeances > 1 ? 's' : ''}, mais aucune n\u2019est une course à pied.', 'Sur ta montre, choisis « Course à pied » au départ. Une activité enregistrée en marche, vélo ou autre n\u2019est pas reprise. Tu peux aussi changer son type dans $appli.');
    case Souci.sansDistance:
      return ('J\u2019ai trouvé $_nbSansDistance course${_nbSansDistance > 1 ? 's' : ''}, mais sans distance ou de moins de 500 m.', 'La distance n\u2019est pas partagée : dans $appli, active aussi « Distance » dans le partage vers $hub, puis vérifie que Porce\u2019run a le droit de la lire.');
    case Souci.vide:
      return (
        garmin ? 'Garmin n\u2019a envoyé aucune activité à $hub.' : '$hub ne contient aucune activité que je peux lire.',
        ios
            ? 'Il y a deux raisons possibles, et l\u2019iPhone ne me dit pas laquelle : ${montre == 'Apple Watch' ? 'aucune course n\u2019est encore arrivée de la montre' : 'le partage vers Apple Santé n\u2019est pas activé dans $appli'}, ou Porce\u2019run n\u2019a pas le droit de lire Santé. Fais les étapes ci-dessous dans l\u2019ordre.'
            : 'Le partage vers Health Connect n\u2019est pas activé dans $appli, ou aucune course n\u2019a été faite depuis que tu l\u2019as activé. Fais les étapes ci-dessous dans l\u2019ordre.',
      );
    case Souci.aucun:
      return ('Je n\u2019ai pas pu lire tes courses.', 'Recommence dans un moment.');
  }
}

/// Garmin choisi, mais rien ne vient de Garmin dans ce qui a été lu
bool garminAbsent(String? montre) => montre == 'Garmin' && _sources.isNotEmpty && !_sources.any((x) => x.toLowerCase().contains('garmin') || x.toLowerCase() == 'connect');

/// Dernière lecture réussie de Santé / Health Connect
final santeLu = ValueNotifier<DateTime?>(null);

/// Course la plus récente trouvée pendant la dernière lecture : (fin, km)
(DateTime, double)? santeDerniere;

Future<void> chargeSanteLu() async {
  try {
    santeLu.value ??= DateTime.tryParse((await SharedPreferences.getInstance()).getString('santeLu') ?? '');
  } catch (_) {}
}

String quandLu(DateTime d) {
  final n = DateTime.now(), h = '${d.hour} h ${d.minute.toString().padLeft(2, '0')}';
  if (n.difference(d).inMinutes < 1) return 'à l\u2019instant';
  final j = DateTime(n.year, n.month, n.day).difference(DateTime(d.year, d.month, d.day)).inHours;
  return j < 12 ? 'aujourd\u2019hui à $h' : j < 36 ? 'hier à $h' : 'le ${d.day}/${d.month} à $h';
}

/// Synchronisation demandée à la main : une fenêtre montre la recherche, puis le résultat
Future<void> synchroniserVisible(BuildContext context) async {
  final aider = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => const _SynchroFeuille(),
  );
  if (aider != null && context.mounted) await aideMontre(context, resultat: aider);
}

class _SynchroFeuille extends StatefulWidget {
  const _SynchroFeuille();
  @override
  State<_SynchroFeuille> createState() => _SynchroFeuilleState();
}

class _SynchroFeuilleState extends State<_SynchroFeuille> {
  String? r; // null : recherche en cours

  @override
  void initState() {
    super.initState();
    lance();
  }

  Future<void> lance() async {
    setState(() => r = null);
    String x;
    try {
      x = await importSante().timeout(const Duration(minutes: 3));
    } on TimeoutException {
      santeSouci = Souci.delai;
      x = 'C\u2019est trop long : vérifie ta connexion et réessaie.';
    } catch (_) {
      x = 'La synchronisation n\u2019a pas marché. Réessaie.';
    }
    if (!mounted) return;
    if (Prefs.haptics.value) HapticFeedback.mediumImpact();
    // rien trouvé : la page qui explique pourquoi s'ouvre toute seule
    if (!x.contains('✅')) {
      if (ModalRoute.of(context)?.isCurrent ?? false) Navigator.pop(context, x);
      return;
    }
    setState(() => r = x);
  }

  @override
  Widget build(BuildContext context) {
    final x = r, ok = x?.contains('✅') ?? false;
    final hub = Platform.isIOS ? 'Apple Santé' : 'Health Connect';
    final d = santeDerniere;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 4, 24, 20),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(
            height: 76,
            child: Center(
              child: x == null
                  ? SizedBox(width: 56, height: 56, child: CircularProgressIndicator(strokeWidth: 5, color: kYellow))
                  : const Icon(Icons.check_circle, size: 72, color: Color(0xFF38E08C)),
            ),
          ),
          const SizedBox(height: 12),
          Semantics(
            liveRegion: true,
            child: Text(x == null ? 'Synchronisation en cours…' : 'Synchronisation OK', textAlign: TextAlign.center, style: TextStyle(fontSize: 25, fontWeight: FontWeight.w900, height: 1.25, color: ok ? const Color(0xFF38E08C) : null)),
          ),
          const SizedBox(height: 8),
          Text(
            x == null
                ? 'Lecture de $hub. Ça peut prendre quelques secondes.'
                : '${x.replaceAll(' ✅', '')}.\nDernière course trouvée : ${d == null ? '—' : '${km1(d.$2)} km, ${quandLu(d.$1)}'}.${noteTraces().isEmpty ? '' : '\n\n${noteTraces()}'}',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 16, height: 1.35),
          ),
          const SizedBox(height: 18),
          if (x != null)
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                style: FilledButton.styleFrom(backgroundColor: kYellow, foregroundColor: Colors.white, minimumSize: const Size(0, 54)),
                onPressed: () => Navigator.pop(context),
                child: const Text('OK', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
              ),
            ),
          if (x != null)
            TextButton(
              onPressed: () => Navigator.pop(context, 'manque'),
              child: const Text('Il manque une course', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            ),
          if (x != null) TextButton(onPressed: lance, child: const Text('Recommencer', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
        ]),
      ),
    );
  }
}

class _Seance {
  _Seance(this.id, this.type, this.de, this.a, this.source, this.sourceId, {this.m, this.kcal, this.pas, this.bpm, this.bpmMax});
  final String id, type, source, sourceId;
  final DateTime de, a;
  double? m;
  double? kcal;
  int? pas, bpm, bpmMax;
  bool get course => type.toUpperCase().contains('RUNNING');
  int get sec => a.difference(de).inSeconds;
}

const _rch = MethodChannel('porcerun/route');

/// Séances lues sur iPhone. La distance manque parfois sur la séance elle-même (Garmin…) : on la retrouve dans les mesures
Future<List<_Seance>> _seancesIos(Health h, DateTime start, DateTime end) async {
  final ws = await h.getHealthDataFromTypes(types: [HealthDataType.WORKOUT], startTime: start, endTime: end);
  final l = <_Seance>[
    for (final w in ws)
      if (w.value is WorkoutHealthValue)
        _Seance(w.uuid, (w.value as WorkoutHealthValue).workoutActivityType.name, w.dateFrom, w.dateTo, w.sourceName, w.sourceId,
            m: (w.value as WorkoutHealthValue).totalDistance?.toDouble(), kcal: (w.value as WorkoutHealthValue).totalEnergyBurned?.toDouble()),
  ];
  double val(HealthDataPoint p) => p.value is NumericHealthValue ? (p.value as NumericHealthValue).numericValue.toDouble() : 0;
  for (final s in l.where((s) => s.course && s.sec >= 60)) {
    if ((s.m ?? 0) < 500) {
      try {
        final d = await h.getHealthDataFromTypes(types: [HealthDataType.DISTANCE_WALKING_RUNNING], startTime: s.de, endTime: s.a);
        final par = <String, double>{};
        for (final p in d) {
          par[p.sourceId] = (par[p.sourceId] ?? 0) + val(p);
        }
        // même appli que la séance d'abord, sinon la source la plus complète (jamais la somme : elle compterait double)
        final v = par[s.sourceId] ?? 0;
        if (v >= 500) {
          s.m = v;
        } else if (par.isNotEmpty) {
          s.m = par.values.reduce((a, b) => a > b ? a : b);
        }
      } catch (_) {}
    }
    try {
      final b = (await h.getHealthDataFromTypes(types: [HealthDataType.HEART_RATE], startTime: s.de, endTime: s.a)).map(val).where((x) => x > 0).toList();
      // Garmin n'envoie parfois que le plus haut et le plus bas : ce n'est pas une moyenne
      if (b.length >= 5) s.bpm = (b.reduce((a, c) => a + c) / b.length).round();
    } catch (_) {}
    try {
      s.pas = await h.getTotalStepsInInterval(s.de, s.a);
    } catch (_) {}
  }
  return l;
}

/// [auto] : lecture discrète, n'ouvre jamais de fenêtre d'autorisation sur Android
Future<String> importSante({int days = 60, bool auto = false}) async {
  final prefs = await SharedPreferences.getInstance();
  final h = Health();
  await h.configure();
  final end = DateTime.now(), start = end.subtract(Duration(days: days));
  var l = <_Seance>[];
  var droits = '';
  santeSouci = Souci.lecture;
  santeDiag = '';
  if (Platform.isAndroid) {
    final st = await h.getHealthConnectSdkStatus();
    if (st != HealthConnectSdkStatus.sdkAvailable) {
      santeSouci = Souci.pasInstalle;
      if (!auto) await h.installHealthConnect();
      return 'Installe Health Connect puis réessaie';
    }
    final g = (await _rch.invokeMethod<List>(auto ? 'droits' : 'ask') ?? const []).map((e) => '$e').toSet();
    bool a(String n) => g.contains('android.permission.health.READ_$n');
    droits = 'Autorisations : exercice ${a('EXERCISE') ? 'oui' : 'NON'}, distance ${a('DISTANCE') ? 'oui' : 'NON'}, cardio ${a('HEART_RATE') ? 'oui' : 'non'}, tous les tracés ${a('EXERCISE_ROUTES') ? 'oui' : 'non'}';
    if (!a('EXERCISE') || !a('DISTANCE')) {
      santeSouci = Souci.droits;
      santeDiag = 'Plateforme : Android\n$droits';
      return 'Autorise au moins « Exercice » et « Distance » pour Porce\u2019run dans Health Connect';
    }
    try {
      final r = await _rch.invokeMethod<List>('seances', {'start': start.millisecondsSinceEpoch, 'end': end.millisecondsSinceEpoch}) ?? const [];
      l = [
        for (final x in r.cast<Map>())
          _Seance('${x['id']}', '${x['type']}', DateTime.fromMillisecondsSinceEpoch((x['de'] as num).toInt()), DateTime.fromMillisecondsSinceEpoch((x['a'] as num).toInt()), '${x['source']}', '${x['source']}',
              m: (x['m'] as num?)?.toDouble(), kcal: (x['kcal'] as num?)?.toDouble(), pas: (x['pas'] as num?)?.toInt(), bpm: (x['bpm'] as num?)?.toInt(), bpmMax: (x['bpmMax'] as num?)?.toInt()),
      ];
      await _compteTraces(start, end, !auto);
      droits = '$droits\nTracés GPS : $tracesOui lisibles, $tracesBloques bloqués, $tracesSans non envoyés';
    } on PlatformException catch (e) {
      santeDiag = 'Plateforme : Android\n$droits\nLecture impossible : ${e.message}';
      return 'Health Connect ne répond pas, réessaie dans un moment';
    }
  } else {
    final types = [HealthDataType.WORKOUT, HealthDataType.HEART_RATE, HealthDataType.DISTANCE_WALKING_RUNNING, HealthDataType.STEPS];
    final ok = await h.requestAuthorization(types, permissions: types.map((_) => HealthDataAccess.READ).toList());
    if (!ok) {
      santeSouci = Souci.droits;
      return 'Autorise Porce\u2019run dans Santé : ton profil › Apps › Porce\u2019run';
    }
    l = await _seancesIos(h, start, end);
  }
  // l'autorisation est donnée : la synchro automatique tourne désormais, même si aucune course n'est encore arrivée
  await prefs.setBool('santeActif', true);
  final rows = <Map<String, dynamic>>[];
  var sansDistance = 0;
  for (final s in l) {
    if (!s.course || s.sec < 60) continue;
    final tr = await workoutTrace(s.de, s.a);
    if ((s.m ?? 0) < 500 && tr.$1.length > 1) s.m = _longueur(tr.$1);
    final m = s.m ?? 0;
    if (m < 500) {
      sansDistance++;
      continue;
    }
    rows.add({
      if ((s.kcal ?? 0) >= 1) 'kcal': s.kcal!.round(),
      if ((s.pas ?? 0) > 0) 'steps': s.pas,
      if (tr.$1.isNotEmpty) 'trace': tr.$1,
      if (tr.$2 > 0) 'elev': tr.$2,
      'km': double.parse((m / 1000).toStringAsFixed(2)),
      'seconds': s.sec,
      'created_at': s.a.toUtc().toIso8601String(),
      'ext_id': s.id,
      'source': Platform.isIOS ? 'sante' : 'healthconnect',
      if ((s.bpm ?? 0) > 0) 'bpm': s.bpm,
      if ((s.bpmMax ?? 0) > 0) 'bpm_max': s.bpmMax,
    });
  }
  final types = <String, int>{};
  for (final s in l) {
    types[s.type] = (types[s.type] ?? 0) + 1;
  }
  final sources = l.map((s) => s.source).toSet();
  final trouvees = rows.length;
  _nbSeances = l.length;
  _nbSansDistance = sansDistance;
  _sources = sources;
  santeSouci = trouvees > 0
      ? Souci.envoi
      : l.isEmpty
          ? Souci.vide
          : sansDistance > 0
              ? Souci.sansDistance
              : Souci.pasCourse;
  // pour montrer que la lecture a bien eu lieu, même sans rien de nouveau
  santeLu.value = DateTime.now();
  await prefs.setString('santeLu', santeLu.value!.toIso8601String());
  if (rows.isNotEmpty) {
    final d = rows.reduce((a, b) => '${a['created_at']}'.compareTo('${b['created_at']}') >= 0 ? a : b);
    santeDerniere = (DateTime.parse('${d['created_at']}').toLocal(), (d['km'] as num).toDouble());
  }
  santeDiag = 'Plateforme : ${Platform.isIOS ? 'iPhone' : 'Android'}, version ${const int.fromEnvironment('BUILD', defaultValue: 0)}\n'
      '${droits.isEmpty ? '' : '$droits\n'}'
      'Séances lues sur $days jours : ${l.length}\n'
      'Types : ${types.isEmpty ? 'aucun' : types.entries.map((e) => '${e.key} x${e.value}').join(', ')}\n'
      'Sources : ${sources.isEmpty ? 'aucune' : sources.join(', ')}\n'
      'Courses valables : $trouvees\n'
      'Courses sans distance ou trop courtes : $sansDistance';
  if (trouvees == 0) return 'Aucune séance trouvée sur $days jours';
  await enregistrerSeances(rows, start); // retire de la liste celles déjà présentes
  await backfillRoutes();
  santeSouci = Souci.aucun;
  await prefs.setString('santeSync', end.toIso8601String());
  return rows.isEmpty ? 'Tout est à jour : $trouvees sorties retrouvées ✅' : '${rows.length} sorties importées ✅';
}

double _longueur(List<List<double>> t) {
  var d = 0.0;
  for (var i = 1; i < t.length; i++) {
    d += metersBetween(Pt(t[i - 1][0], t[i - 1][1]), Pt(t[i][0], t[i][1]));
  }
  return d;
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
    // autorisé une fois = synchro automatique, même si aucune course n'était encore arrivée ce jour-là
    if (p.getString('santeSync') == null && p.getBool('santeActif') != true) return false;
    await importSante(days: 14, auto: true);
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
  bool done = true;
  @override
  void initState() {
    super.initState();
    chargeSanteLu();
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => done = p.getString('santeSync') != null || p.getBool('santeActif') == true);
    });
  }

  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.only(bottom: 10), child: Glass(
          padding: EdgeInsets.zero,
          child: Column(children: [
            tile(),
            ListTile(
              tileColor: Colors.transparent,
              leading: const Icon(Icons.watch, color: Color(0xFF2F7DD1)),
              title: const Text('Ma montre ne remonte pas ?', style: TextStyle(fontWeight: FontWeight.w700)),
              subtitle: const Text('Garmin, Apple Watch ou autre : on règle ça étape par étape.'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => aideMontre(context),
            ),
          ])));

  Widget tile() => ValueListenableBuilder<DateTime?>(
        valueListenable: santeLu,
        builder: (_, lu, __) => ListTile(
          tileColor: Colors.transparent,
          leading: const Icon(Icons.favorite, color: Color(0xFFE24B4A)),
          title: Text(done ? 'Synchroniser mes sorties' : Platform.isIOS ? 'Importer depuis Apple Santé' : 'Importer depuis Health Connect', style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(lu != null ? 'Dernière synchro ${quandLu(lu)}' : done ? 'Il manque une course ? Touche ici.' : 'Tes sorties des 2 derniers mois (Apple Watch, Garmin…) avec la fréquence cardiaque'),
          trailing: const Icon(Icons.sync),
          onTap: () async {
            await synchroniserVisible(context);
            final p = await SharedPreferences.getInstance();
            if (mounted) setState(() => done = p.getString('santeSync') != null || p.getBool('santeActif') == true);
          },
        ),
      );
}

/// Ouvre directement l'écran d'autorisation (app Santé / Health Connect)
Future<void> openSanteSettings() async {
  try {
    if (Platform.isIOS) {
      await launchUrl(Uri.parse('x-apple-health://'));
    } else {
      if (await _rch.invokeMethod('reglages') != true) await launchUrl(Uri.parse('market://details?id=com.google.android.apps.healthdata'));
    }
  } catch (_) {}
}

/// Affiche le résultat d'un import ; si rien n'arrive, ouvre l'aide pas à pas
Future<void> showSanteResult(BuildContext context, String r) async {
  if (!context.mounted) return;
  if (r.contains('✅')) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(r)));
    return;
  }
  await aideMontre(context, resultat: r);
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
