import 'dart:convert';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:fit_tool/fit_tool.dart' hide FileType;
import 'package:flutter/material.dart';
import 'data.dart';
import 'gpx.dart';
import 'main.dart' show Glass;
import 'sante.dart' show enregistrerSeances;

/// Un point d'une sortie, quel que soit le format du fichier
class _P {
  _P(this.t, this.lat, this.lon, this.alt, this.hr);
  final DateTime t;
  final double? lat, lon, alt;
  final int? hr;
}

/// Construit une sortie à partir des points d'un fichier. Les totaux du fichier (s'il en donne) priment sur le calcul.
Map<String, dynamic>? _construire(List<_P> all, {double? km, int? sec, int? kcal, int? elev, bool marche = false}) {
  if (all.length < 2) return null;
  all.sort((a, b) => a.t.compareTo(b.t));
  final start = all.first.t, end = all.last.t;
  final geo = all.where((p) => p.lat != null && p.lon != null).toList();
  var m = 0.0;
  for (var i = 1; i < geo.length; i++) {
    final d = metersBetween(Pt(geo[i - 1].lat!, geo[i - 1].lon!), Pt(geo[i].lat!, geo[i].lon!));
    if (d < 100) m += d; // ignore les sauts de signal
  }
  final distKm = km ?? m / 1000;
  final secs = sec ?? end.difference(start).inSeconds;
  if (distKm < 0.5 || secs < 60) return null;

  var gain = 0.0;
  double? last;
  for (final p in geo) {
    final a = p.alt;
    if (a == null) continue;
    last ??= a;
    if ((a - last).abs() >= 2) {
      if (a > last) gain += a - last;
      last = a;
    }
  }
  final hrs = [for (final p in all) if (p.hr != null && p.hr! > 30) p.hr!];
  final row = <String, dynamic>{
    'km': double.parse(distKm.toStringAsFixed(2)),
    'seconds': secs,
    'created_at': end.toUtc().toIso8601String(),
    'ext_id': 'fichier:${start.toUtc().millisecondsSinceEpoch}:${(distKm * 100).round()}',
    'source': 'fichier',
    if (marche) 'sport': 'marche',
  };
  final e = elev ?? (gain > 0 ? gain.round() : 0);
  if (e > 0) row['elev'] = e;
  if (kcal != null && kcal > 0) row['kcal'] = kcal;
  if (hrs.isNotEmpty) {
    row['bpm'] = (hrs.reduce((a, b) => a + b) / hrs.length).round();
    row['bpm_max'] = hrs.reduce((a, b) => a > b ? a : b);
  }
  if (geo.length > 1) {
    final step = (geo.length / 600).ceil().clamp(1, 1000);
    row['trace'] = [
      for (var i = 0; i < geo.length; i += step)
        [
          double.parse(geo[i].lat!.toStringAsFixed(5)),
          double.parse(geo[i].lon!.toStringAsFixed(5)),
          (geo[i].alt ?? 0).roundToDouble(),
          geo[i].t.difference(start).inSeconds.toDouble(),
        ]
    ];
  }
  return row;
}

Map<String, dynamic>? _lireGpx(String xml) {
  final type = RegExp(r'<type>([^<]*)</type>', caseSensitive: false).firstMatch(xml)?.group(1)?.toLowerCase() ?? '';
  if (type.contains('cycl') || type.contains('bik') || type.contains('ride') || type.contains('swim')) return null;
  final pts = <_P>[];
  final blocks = RegExp(r'<trkpt\b([^>]*)>(.*?)</trkpt>', dotAll: true);
  for (final b in blocks.allMatches(xml)) {
    final a = b.group(1) ?? '', body = b.group(2) ?? '';
    final lat = double.tryParse(RegExp(r'lat="([^"]+)"').firstMatch(a)?.group(1) ?? '');
    final lon = double.tryParse(RegExp(r'lon="([^"]+)"').firstMatch(a)?.group(1) ?? '');
    final t = DateTime.tryParse(RegExp(r'<time>([^<]+)</time>').firstMatch(body)?.group(1) ?? '');
    if (lat == null || lon == null || t == null) continue;
    final ele = double.tryParse(RegExp(r'<ele>([^<]+)</ele>').firstMatch(body)?.group(1) ?? '');
    final hr = int.tryParse(RegExp(r'<(?:\w+:)?hr>(\d+)</').firstMatch(body)?.group(1) ?? '');
    pts.add(_P(t, lat, lon, ele, hr));
  }
  return _construire(pts, marche: type.contains('walk') || type.contains('hik'));
}

Map<String, dynamic>? _lireFit(Uint8List bytes) {
  final fit = FitFile.fromBytes(bytes);
  final pts = <_P>[];
  double? km;
  int? sec, kcal, elev;
  var marche = false;
  for (final r in fit.records) {
    final msg = r.message;
    if (msg is RecordMessage && msg.timestamp != null) {
      pts.add(_P(DateTime.fromMillisecondsSinceEpoch(msg.timestamp!, isUtc: true), msg.positionLat, msg.positionLong, msg.altitude, msg.heartRate));
    } else if (msg is SessionMessage) {
      final sport = '${msg.sport}'.toLowerCase();
      if (sport.contains('cycling') || sport.contains('swimming')) return null;
      marche = sport.contains('walking') || sport.contains('hiking');
      if (msg.totalDistance != null) km = msg.totalDistance! / 1000;
      if (msg.totalTimerTime != null) sec = msg.totalTimerTime!.round();
      if (msg.totalCalories != null) kcal = msg.totalCalories;
      if (msg.totalAscent != null) elev = msg.totalAscent;
    }
  }
  return _construire(pts, km: km, sec: sec, kcal: kcal, elev: elev, marche: marche);
}

/// Choisit un ou plusieurs fichiers .gpx / .fit et enregistre les sorties
Future<String> importerFichiers() async {
  final res = await FilePicker.platform.pickFiles(type: FileType.any, allowMultiple: true, withData: true);
  if (res == null || res.files.isEmpty) return 'Aucun fichier choisi';
  final rows = <Map<String, dynamic>>[];
  var ignores = 0;
  for (final f in res.files) {
    final bytes = f.bytes;
    final name = f.name.toLowerCase();
    if (bytes == null) {
      ignores++;
      continue;
    }
    try {
      Map<String, dynamic>? r;
      if (name.endsWith('.gpx')) {
        r = _lireGpx(utf8.decode(bytes, allowMalformed: true));
      } else if (name.endsWith('.fit')) {
        r = _lireFit(bytes);
      }
      if (r == null) {
        ignores++;
      } else {
        rows.add(r);
      }
    } catch (_) {
      ignores++;
    }
  }
  if (rows.isEmpty) return 'Aucune sortie lisible dans ${res.files.length > 1 ? 'ces fichiers' : 'ce fichier'} (il faut un .gpx ou .fit de course avec l\u2019heure)';
  final first = rows.map((r) => DateTime.parse(r['created_at'] as String)).reduce((a, b) => a.isBefore(b) ? a : b);
  final n = rows.length;
  await enregistrerSeances(rows, first.subtract(const Duration(days: 1)));
  final deja = n - rows.length;
  final extra = [if (deja > 0) '$deja déjà présente${deja > 1 ? 's' : ''}', if (ignores > 0) '$ignores fichier${ignores > 1 ? 's' : ''} ignoré${ignores > 1 ? 's' : ''}'];
  if (rows.isEmpty) return 'Déjà dans ton historique (${extra.join(', ')})';
  return '${rows.length} sortie${rows.length > 1 ? 's' : ''} importée${rows.length > 1 ? 's' : ''} ✅${extra.isEmpty ? '' : ' · ${extra.join(', ')}'}';
}

/// Carte du profil : importer des fichiers de montre (Garmin, Coros, Polar, Suunto…)
class FichiersTile extends StatefulWidget {
  const FichiersTile({super.key});
  @override
  State<FichiersTile> createState() => _FichiersTileState();
}

class _FichiersTileState extends State<FichiersTile> {
  bool busy = false;
  String? msg;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Glass(
          padding: EdgeInsets.zero,
          child: ListTile(
            tileColor: Colors.transparent,
            leading: const Icon(Icons.upload_file, color: Color(0xFF2F7DD1)),
            title: const Text('Importer des fichiers GPX / FIT', style: TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(msg ?? 'Pour récupérer tes courses depuis ta montre (tracé et dénivelé inclus). Tu peux en choisir plusieurs.'),
            trailing: busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.chevron_right),
            onTap: busy
                ? null
                : () async {
                    setState(() => busy = true);
                    String r;
                    try {
                      r = await importerFichiers();
                    } catch (e) {
                      r = 'Erreur : $e';
                    }
                    if (!mounted) return;
                    setState(() {
                      busy = false;
                      msg = r;
                    });
                    if (r.contains('✅')) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(r)));
                  },
          ),
        ),
      );
}
