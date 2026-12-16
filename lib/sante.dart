import 'dart:io';
import 'package:flutter/material.dart';
import 'package:health/health.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'data.dart';

/// Import des séances de course depuis Apple Santé / Health Connect (60 jours)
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
  if (!ok) return 'Accès refusé (Réglages > Santé)';
  if (Platform.isAndroid) {
    try {
      if (!await h.isHealthDataHistoryAuthorized()) await h.requestHealthDataHistoryAuthorization();
    } catch (_) {}
  }
  final end = DateTime.now(), start = end.subtract(Duration(days: days));
  final ws = await h.getHealthDataFromTypes(types: [HealthDataType.WORKOUT], startTime: start, endTime: end);
  List<HealthDataPoint> hr = [];
  try {
    hr = await h.getHealthDataFromTypes(types: [HealthDataType.HEART_RATE], startTime: start, endTime: end);
  } catch (_) {}
  final rows = <Map<String, dynamic>>[];
  for (final w in ws) {
    final v = w.value;
    if (v is! WorkoutHealthValue) continue;
    final t = v.workoutActivityType.name.toUpperCase();
    if (!t.contains('RUNNING') && !t.contains('WALKING') && !t.contains('HIKING')) continue;
    final m = (v.totalDistance ?? 0).toDouble();
    final sec = w.dateTo.difference(w.dateFrom).inSeconds;
    if (m < 500 || sec < 60) continue;
    final b = hr.where((p) => !p.dateFrom.isBefore(w.dateFrom) && !p.dateFrom.isAfter(w.dateTo)).map((p) => (p.value as NumericHealthValue).numericValue.toDouble()).toList();
    rows.add({
      'km': double.parse((m / 1000).toStringAsFixed(2)),
      'seconds': sec,
      'created_at': w.dateTo.toUtc().toIso8601String(),
      'ext_id': w.uuid,
      'source': Platform.isIOS ? 'sante' : 'healthconnect',
      if (t.contains('WALK') || t.contains('HIK')) 'sport': 'marche',
      if (b.isNotEmpty) 'bpm': (b.reduce((a, c) => a + c) / b.length).round(),
    });
  }
  if (rows.isNotEmpty) await sb.from('activities').upsert(rows, onConflict: 'ext_id', ignoreDuplicates: true);
  (await SharedPreferences.getInstance()).setString('santeSync', end.toIso8601String());
  return rows.isEmpty ? 'Aucune séance de course trouvée sur $days jours' : '${rows.length} séances importées ✅';
}

/// Synchro discrète au démarrage (si déjà autorisé), au plus 1 fois / 6 h
Future<void> autoSante() async {
  try {
    final p = await SharedPreferences.getInstance();
    final last = DateTime.tryParse(p.getString('santeSync') ?? '');
    if (last == null || DateTime.now().difference(last).inHours < 6) return;
    await importSante(days: 14);
  } catch (_) {}
}

class SanteTile extends StatefulWidget {
  const SanteTile({super.key});
  @override
  State<SanteTile> createState() => _SanteTileState();
}

class _SanteTileState extends State<SanteTile> {
  String? msg;
  bool busy = false;
  @override
  Widget build(BuildContext context) => ListTile(
        tileColor: Colors.transparent,
        leading: const Icon(Icons.favorite, color: Color(0xFFE24B4A)),
        title: Text(Platform.isIOS ? 'Importer depuis Apple Santé' : 'Importer depuis Health Connect', style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(msg ?? 'Tes courses des 2 derniers mois (Apple Watch, Garmin…) avec la fréquence cardiaque'),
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
                if (mounted) setState(() {
                  busy = false;
                  msg = r;
                });
              },
      );
}
