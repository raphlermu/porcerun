import 'dart:io';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'data.dart';
import 'fichiers.dart';
import 'look.dart';
import 'main.dart' show Glass, kMuted;
import 'sante.dart';
import 'social.dart' show me;

/// « Quelle montre as-tu ? » puis les réglages à faire pour cette montre
Future<String?> choisirMontre(BuildContext context) => showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(
        title: const Text('Quelle montre as-tu ?'),
        children: [
          for (final (nom, ic) in const [('Garmin', Icons.watch), ('Apple Watch', Icons.watch_outlined), ('Une autre montre', Icons.watch_later_outlined)])
            if (nom != 'Apple Watch' || Platform.isIOS)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(c, nom),
                child: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Row(children: [Icon(ic, color: kYellow), const SizedBox(width: 12), Text(nom, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700))])),
              ),
          SimpleDialogOption(onPressed: () => Navigator.pop(c, 'aucune'), child: const Padding(padding: EdgeInsets.symmetric(vertical: 6), child: Text('Je n\u2019ai pas de montre', style: TextStyle(fontSize: 16)))),
        ],
      ),
    );

/// À l'ouverture : une seule question tant qu'aucune course n'est arrivée d'une montre
Future<void> askSanteOnce(BuildContext context) async {
  final p = await SharedPreferences.getInstance();
  if (p.getString('santeSync') != null || p.getBool('aideMontreVue') == true || p.getString('watchKind') == 'aucune') return;
  if (!context.mounted) return;
  final w = await choisirMontre(context);
  await p.setBool('aideMontreVue', true);
  if (w == null) return;
  await p.setString('watchKind', w);
  if (w == 'aucune' || !context.mounted) return;
  await Navigator.push(context, MaterialPageRoute(builder: (_) => MontrePage(montre: w)));
}

/// Ouvre l'aide ; redemande la montre si on ne la connaît pas
Future<void> aideMontre(BuildContext context, {String? resultat}) async {
  final p = await SharedPreferences.getInstance();
  var w = p.getString('watchKind');
  if (!context.mounted) return;
  if (w == null || w == 'aucune' || resultat == null) {
    w = await choisirMontre(context);
    if (w == null) return;
    await p.setString('watchKind', w);
  }
  if (w == 'aucune' || !context.mounted) return;
  await Navigator.push(context, MaterialPageRoute(builder: (_) => MontrePage(montre: w!, resultat: resultat)));
}

class MontrePage extends StatefulWidget {
  const MontrePage({super.key, required this.montre, this.resultat});
  final String montre;
  final String? resultat;
  @override
  State<MontrePage> createState() => _MontrePageState();
}

class _MontrePageState extends State<MontrePage> {
  late String? res = widget.resultat;
  bool busy = false, envoye = false;
  bool get ios => Platform.isIOS;
  String get hub => ios ? 'Santé' : 'Health Connect';

  List<(String, String)> get etapes => switch (widget.montre) {
        'Garmin' => [
            ios
                ? ('Dans Garmin Connect', 'Plus (en bas à droite) › Paramètres › Applications connectées › Apple Santé (ou Apple Health). Connecte, active TOUT, puis Autoriser.')
                : ('Dans Garmin Connect', 'Plus › Paramètres › Health Connect (parfois dans Applications connectées). Autorise TOUT. Il faut Android 14 ou plus et Garmin Connect à jour.'),
            ('Synchronise ta montre', 'Toujours dans Garmin Connect, attends que ta dernière course apparaisse.'),
          ],
        'Apple Watch' => [('Cours avec l\u2019app Exercice', 'Ou avec Porce\u2019run sur la montre. La course arrive toute seule dans Santé.')],
        _ => [
            ('Dans l\u2019appli de ta montre', 'Ouvre ses réglages et active le partage vers ${ios ? 'Apple Santé' : 'Health Connect'} : autorise tout, surtout les exercices et la distance.'),
            ('Synchronise ta montre', 'Attends que ta dernière course apparaisse dans son appli.'),
          ],
      };

  Future<void> verifier() async {
    setState(() {
      busy = true;
      envoye = false;
    });
    var r = '';
    try {
      r = await importSante();
    } catch (e) {
      r = 'Erreur : $e';
    }
    if (mounted) setState(() {
      busy = false;
      res = r;
    });
  }

  Future<void> envoyer() async {
    final a = people.values.where((x) => x.admin && x.id != me?.id).toList();
    if (a.isEmpty) return;
    try {
      await sb.from('messages').insert({'from_id': me!.id, 'to_id': a.first.id, 'body': '⌚ Ma montre (${widget.montre}) ne remonte pas.\n$res\n$santeDiag'});
      if (mounted) setState(() => envoye = true);
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Envoi impossible, réessaie.')));
    }
  }

  Widget etape(int n, String t, String s, [Widget? bas]) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Glass(
          padding: const EdgeInsets.all(14),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            CircleAvatar(radius: 16, backgroundColor: kYellow, child: Text('$n', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800))),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(t, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
                const SizedBox(height: 4),
                Text(s, style: const TextStyle(fontSize: 15, height: 1.35)),
                if (bas != null) ...[const SizedBox(height: 10), bas],
              ]),
            ),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final e = etapes;
    final garmin = widget.montre == 'Garmin';
    final ok = res?.contains('✅') ?? false;
    final organisateur = people.values.any((x) => x.admin && x.id != me?.id);
    return Scaffold(
      appBar: AppBar(title: Text('Relier ma montre${garmin ? ' Garmin' : ''}')),
      body: ListView(padding: EdgeInsets.fromLTRB(16, 8, 16, 24 + MediaQuery.paddingOf(context).bottom), children: [
        Text('À faire une seule fois : ensuite tes courses arrivent toutes seules quand tu ouvres Porce\u2019run.', style: TextStyle(color: kMuted, fontSize: 15)),
        const SizedBox(height: 14),
        for (var i = 0; i < e.length; i++)
          etape(
            i + 1,
            e[i].$1,
            e[i].$2,
            garmin && i == 0
                ? OutlinedButton.icon(
                    onPressed: () async {
                      try {
                        await launchUrl(Uri.parse(ios ? 'itms-apps://apps.apple.com/app/id583446403' : 'market://details?id=com.garmin.android.apps.connectmobile'), mode: LaunchMode.externalApplication);
                      } catch (_) {}
                    },
                    icon: const Icon(Icons.open_in_new, size: 18),
                    label: const Text('Ouvrir Garmin Connect'),
                  )
                : null,
          ),
        etape(
          e.length + 1,
          'Autorise Porce\u2019run et vérifie',
          ios ? 'Active TOUT dans la fenêtre qui s\u2019ouvre. Si elle ne s\u2019ouvre pas : app Santé › ta photo › Apps › Porce\u2019run.' : 'Active TOUT dans la fenêtre qui s\u2019ouvre, surtout « Exercice » et « Distance ».',
          FilledButton.icon(
            onPressed: busy ? null : verifier,
            icon: busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.check),
            label: Text(busy ? 'Je cherche tes courses…' : 'Autoriser et vérifier'),
          ),
        ),
        if (res != null)
          Glass(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(res!, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17, color: ok ? const Color(0xFF2E9E5B) : null)),
              const SizedBox(height: 6),
              if (ok)
                const Text('C\u2019est bon ! Les prochaines arriveront toutes seules.')
              else ...[
                Text(garmin
                    ? 'Garmin n\u2019envoie pas toujours les anciennes courses. Fais les étapes ci-dessus, puis reviens après ta prochaine course : Porce\u2019run la cherchera tout seul.'
                    : 'Fais les étapes ci-dessus, puis reviens après ta prochaine course : Porce\u2019run la cherchera tout seul.'),
                if (santeDiag.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 10), child: Text(santeDiag, style: TextStyle(color: kMuted, fontSize: 13, height: 1.35))),
                const SizedBox(height: 10),
                Wrap(spacing: 8, runSpacing: 4, children: [
                  OutlinedButton(onPressed: openSanteSettings, child: Text('Ouvrir $hub')),
                  if (organisateur) OutlinedButton(onPressed: envoye ? null : envoyer, child: Text(envoye ? 'Envoyé, merci !' : 'Envoyer ce détail à l\u2019organisateur')),
                ]),
              ],
            ]),
          ),
        const SizedBox(height: 14),
        if (garmin && ios)
          const Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: Text('Garmin n\u2019envoie pas la carte du parcours à l\u2019iPhone, seulement la distance et le temps. Pour avoir la carte, importe le fichier de ta course ci-dessous.', style: TextStyle(height: 1.35)),
          ),
        const Text('Ça ne marche toujours pas ?', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
        const SizedBox(height: 8),
        const FichiersTile(),
      ]),
    );
  }
}
