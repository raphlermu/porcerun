import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'data.dart';
import 'main.dart' show Glass;
import 'sante.dart' show enregistrerSeances;

String _erreur(Object e) {
  if (e is FunctionException) {
    final d = e.details;
    if (d is Map && d['error'] != null) return '${d['error']}';
    if (e.status == 404) return 'Strava n\u2019est pas encore activé';
  }
  return 'Erreur : $e';
}

/// Importe les sorties Strava (60 jours par défaut), sans doublon avec Santé / Health Connect
Future<String> importStrava({int days = 60}) async {
  try {
    final r = await sb.functions.invoke('strava', body: {'action': 'sync', 'days': days});
    final d = r.data as Map;
    final rows = [for (final x in (d['rows'] as List)) Map<String, dynamic>.from(x as Map)];
    await enregistrerSeances(rows, DateTime.now().subtract(Duration(days: days)));
    return rows.isEmpty ? 'Aucune nouvelle sortie sur Strava' : '${rows.length} sorties importées ✅';
  } catch (e) {
    return _erreur(e);
  }
}

/// Carte « Strava » du profil : invisible tant que Strava n'est pas configuré côté serveur
class StravaTile extends StatefulWidget {
  const StravaTile({super.key});
  @override
  State<StravaTile> createState() => _StravaTileState();
}

class _StravaTileState extends State<StravaTile> with WidgetsBindingObserver {
  bool configured = false, connected = false, busy = false, waiting = false;
  String? msg;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed && waiting) refresh();
  }

  Future<void> refresh() async {
    try {
      final r = await sb.functions.invoke('strava', body: {'action': 'status'});
      final d = r.data as Map;
      final was = connected;
      if (!mounted) return;
      setState(() {
        configured = d['configured'] == true;
        connected = d['connected'] == true;
      });
      if (waiting && connected && !was) {
        waiting = false;
        await importer();
      }
    } catch (_) {
      if (mounted) setState(() => configured = false);
    }
  }

  Future<void> importer() async {
    setState(() {
      busy = true;
      msg = 'Import en cours…';
    });
    final r = await importStrava();
    if (!mounted) return;
    setState(() {
      busy = false;
      msg = r;
    });
    if (r.contains('✅')) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(r)));
  }

  Future<void> connecter() async {
    try {
      final r = await sb.functions.invoke('strava', body: {'action': 'start'});
      final url = (r.data as Map)['url'] as String;
      waiting = true;
      setState(() => msg = 'Autorise Strava, puis reviens dans Porce\u2019run');
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (e) {
      if (mounted) setState(() => msg = _erreur(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!configured) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Glass(
        padding: EdgeInsets.zero,
        child: ListTile(
          tileColor: Colors.transparent,
          leading: const Icon(Icons.directions_run, color: Color(0xFFFC4C02)),
          title: Text(connected ? 'Importer depuis Strava' : 'Connecter Strava', style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(msg ?? (connected ? 'Tes sorties des 2 derniers mois (Garmin, Coros, Polar…)' : 'Pour récupérer tes sorties si ta montre passe par Strava')),
          trailing: busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : Icon(connected ? Icons.download : Icons.link),
          onTap: busy ? null : (connected ? importer : connecter),
        ),
      ),
    );
  }
}
