import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'store.dart';
import 'package:http/http.dart' as http;

/// Glycémie Dexcom (Dexcom Share, comme LoopFollow). Identifiants gardés uniquement sur le téléphone.
const _store = FlutterSecureStorage();
const _app = 'd89443d2-327c-4a6f-89e5-496bbb0317db';
const _base = 'https://shareous1.dexcom.com/ShareWebServices/Services';

class Glucose {
  Glucose(this.value, this.trend, this.at);
  final int value;
  final String trend;
  final DateTime at;
  String get arrow => const {
        'DoubleUp': '⇈', 'SingleUp': '↑', 'FortyFiveUp': '↗', 'Flat': '→', 'FortyFiveDown': '↘', 'SingleDown': '↓', 'DoubleDown': '⇊',
        '1': '⇈', '2': '↑', '3': '↗', '4': '→', '5': '↘', '6': '↓', '7': '⇊',
      }[trend] ??
      '';
  int get minutes => DateTime.now().difference(at).inMinutes;
  String get label => '$value $arrow';
}

final glucoseNow = ValueNotifier<Glucose?>(null);
String? _session;

Future<bool> glucoseEnabled() async => !kStore && (await _store.read(key: 'dex_on')) == '1';
/// Option : alerte si la glycémie chute de 0,20 g/L (20 mg/dL) d'un coup
Future<bool> glucoseDropOn() async => await _store.read(key: 'dex_drop') == '1';
void Function(int drop)? onGlucoseDrop;
Future<int> glucoseLow() async => int.tryParse(await _store.read(key: 'dex_low') ?? '') ?? 80;

Future<String?> _login() async {
  final u = await _store.read(key: 'dex_user'), p = await _store.read(key: 'dex_pass');
  if (u == null || p == null) return null;
  final h = {'Content-Type': 'application/json', 'Accept': 'application/json'};
  final r1 = await http.post(Uri.parse('$_base/General/AuthenticatePublisherAccount'), headers: h, body: jsonEncode({'accountName': u, 'password': p, 'applicationId': _app}));
  if (r1.statusCode != 200) return null;
  final id = jsonDecode(r1.body) as String;
  final r2 = await http.post(Uri.parse('$_base/General/LoginPublisherAccountById'), headers: h, body: jsonEncode({'accountId': id, 'password': p, 'applicationId': _app}));
  if (r2.statusCode != 200) return null;
  return jsonDecode(r2.body) as String;
}

/// Dernière valeur (null si indisponible)
Future<Glucose?> readGlucose() async {
  if (!await glucoseEnabled()) return null;
  try {
    _session ??= await _login();
    if (_session == null) return null;
    var r = await http.post(Uri.parse('$_base/Publisher/ReadPublisherLatestGlucoseValues?sessionId=$_session&minutes=30&maxCount=1'), headers: {'Accept': 'application/json'});
    if (r.statusCode != 200) {
      _session = await _login();
      if (_session == null) return null;
      r = await http.post(Uri.parse('$_base/Publisher/ReadPublisherLatestGlucoseValues?sessionId=$_session&minutes=30&maxCount=1'), headers: {'Accept': 'application/json'});
    }
    final l = jsonDecode(r.body) as List;
    if (l.isEmpty) return null;
    final m = l.first as Map;
    final ms = int.tryParse(RegExp(r'\d+').firstMatch('${m['WT']}')?.group(0) ?? '') ?? 0;
    final g = Glucose((m['Value'] as num).toInt(), '${m['Trend']}', DateTime.fromMillisecondsSinceEpoch(ms));
    final prev = glucoseNow.value;
    glucoseNow.value = g;
    if (prev != null && g.at.isAfter(prev.at) && g.at.difference(prev.at).inMinutes <= 15 && prev.value - g.value >= 20 && await glucoseDropOn()) {
      onGlucoseDrop?.call(prev.value - g.value);
    }
    return g;
  } catch (_) {
    return null;
  }
}

/// Réglage dans le Profil
class GlucoseTile extends StatefulWidget {
  const GlucoseTile({super.key});
  @override
  State<GlucoseTile> createState() => _GlucoseTileState();
}

class _GlucoseTileState extends State<GlucoseTile> {
  bool on = false;
  String? msg;
  @override
  void initState() {
    super.initState();
    glucoseEnabled().then((v) {
      if (mounted) setState(() => on = v);
    });
  }

  Future<void> setup() async {
    final u = TextEditingController(text: await _store.read(key: 'dex_user') ?? '');
    final p = TextEditingController();
    final low = TextEditingController(text: '${await glucoseLow()}');
    var drop = await glucoseDropOn();
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(builder: (c, setD) => AlertDialog(
        title: const Text('Glycémie Dexcom'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('Tes identifiants Dexcom restent uniquement sur ce téléphone. Le Partage (Share) doit être activé dans l\u2019appli Dexcom.', style: TextStyle(fontSize: 13)),
            TextField(controller: u, decoration: const InputDecoration(labelText: 'Identifiant Dexcom'), autocorrect: false),
            TextField(controller: p, decoration: const InputDecoration(labelText: 'Mot de passe Dexcom'), obscureText: true),
            TextField(controller: low, decoration: const InputDecoration(labelText: 'Alerte basse (mg/dL)'), keyboardType: TextInputType.number),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: drop,
              onChanged: (v) => setD(() => drop = v ?? false),
              title: const Text('Alerte chute rapide', style: TextStyle(fontSize: 14)),
              subtitle: const Text('Baisse de 0,20 g/L (20 mg/dL) ou plus d\u2019un coup', style: TextStyle(fontSize: 12)),
            ),
            const SizedBox(height: 8),
            const Text('Affichage indicatif pendant la sortie : pour décider d\u2019une correction, garde ton appli habituelle.', style: TextStyle(fontSize: 12)),
          ]),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Enregistrer'))],
      )),
    );
    if (ok != true) return;
    await _store.write(key: 'dex_user', value: u.text.trim());
    if (p.text.isNotEmpty) await _store.write(key: 'dex_pass', value: p.text);
    await _store.write(key: 'dex_low', value: low.text.trim());
    await _store.write(key: 'dex_drop', value: drop ? '1' : '0');
    await _store.write(key: 'dex_on', value: '1');
    _session = null;
    final g = await readGlucose();
    if (mounted) {
      setState(() {
        on = true;
        msg = g == null ? 'Connexion impossible : vérifie identifiant, mot de passe et Partage Dexcom' : 'Connecté ✅ ${g.label} (il y a ${g.minutes} min)';
      });
    }
  }

  @override
  Widget build(BuildContext context) => ListTile(
        tileColor: Colors.transparent,
        leading: const Icon(Icons.water_drop, color: Color(0xFFD42F2F)),
        title: const Text('Glycémie pendant la sortie', style: TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(msg ?? (on ? 'Dexcom connecté · sur l\u2019écran de sortie et la montre' : 'Relier ton Dexcom (facultatif)')),
        trailing: on
            ? Switch(value: on, onChanged: (v) async {
                await _store.write(key: 'dex_on', value: v ? '1' : '0');
                setState(() => on = v);
              })
            : const Icon(Icons.chevron_right),
        onTap: setup,
      );
}
