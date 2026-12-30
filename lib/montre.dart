import 'dart:io';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'data.dart';
import 'fichiers.dart';
import 'look.dart';
import 'main.dart' show Glass, km1, kMuted;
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

/// Ouvre l'aide. Après un échec, la page s'ouvre tout de suite et dit pourquoi ; la montre se choisit dessus si on ne la connaît pas
Future<void> aideMontre(BuildContext context, {String? resultat}) async {
  final p = await SharedPreferences.getInstance();
  var w = p.getString('watchKind');
  if (w == 'aucune') w = null;
  if (!context.mounted) return;
  if (w == null && resultat == null) {
    w = await choisirMontre(context);
    if (w == null) return;
    await p.setString('watchKind', w);
    if (w == 'aucune') return;
  }
  if (!context.mounted) return;
  await Navigator.push(context, MaterialPageRoute(builder: (_) => MontrePage(montre: w, resultat: resultat)));
}

class MontrePage extends StatefulWidget {
  const MontrePage({super.key, required this.montre, this.resultat});
  final String? montre;

  /// Résultat de la dernière lecture ; 'manque' : lecture réussie, mais il manque une course
  final String? resultat;
  @override
  State<MontrePage> createState() => _MontrePageState();
}

class _MontrePageState extends State<MontrePage> {
  late String? res = widget.resultat;
  late String? montre = widget.montre;
  bool busy = false, envoye = false;
  bool get ios => Platform.isIOS;
  String get hub => ios ? 'Santé' : 'Health Connect';

  List<(String, String)> get etapes => switch (montre) {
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
    if (!mounted) return;
    setState(() {
      busy = false;
      res = r;
    });
    // la raison est tout en haut : on y remonte
    if (defile.hasClients) defile.animateTo(0, duration: const Duration(milliseconds: 350), curve: Curves.easeOut);
  }

  final defile = ScrollController();

  @override
  void dispose() {
    defile.dispose();
    super.dispose();
  }

  Future<void> changer() async {
    final w = await choisirMontre(context);
    if (w == null || w == 'aucune') return;
    await (await SharedPreferences.getInstance()).setString('watchKind', w);
    if (mounted) setState(() => montre = w);
  }

  /// En haut de la page : ce qui bloque, puis quoi faire
  Widget pourquoi(bool organisateur) {
    final ok = res!.contains('✅'), manque = res == 'manque';
    final d = santeDerniere;
    final (titre, faire) = ok
        ? (res!.replaceAll(' ✅', ''), 'C\u2019est bon ! Les prochaines arriveront toutes seules.')
        : manque
            ? (
                garminAbsent(montre) ? 'Rien ne vient de Garmin dans ${ios ? 'Apple Santé' : 'Health Connect'}.' : 'La course qui manque n\u2019est pas arrivée dans ${ios ? 'Apple Santé' : 'Health Connect'}.',
                '${d == null ? '' : 'La plus récente que je vois : ${km1(d.$2)} km, ${quandLu(d.$1)}. '}Fais les étapes ci-dessous dans l\u2019ordre, puis vérifie.',
              )
            : raisonSante(montre);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Glass(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(ok ? Icons.check_circle : Icons.error_outline, color: ok ? const Color(0xFF2E9E5B) : const Color(0xFFFFB020), size: 26),
            const SizedBox(width: 8),
            Expanded(child: Text(ok ? 'Ça marche' : 'Pourquoi ça ne marche pas', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15))),
          ]),
          const SizedBox(height: 10),
          Text(titre, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 19, height: 1.25)),
          const SizedBox(height: 6),
          Text(faire, style: const TextStyle(fontSize: 16, height: 1.35)),
          if (!ok) ...[
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 4, children: [
              OutlinedButton(onPressed: openSanteSettings, child: Text('Ouvrir $hub')),
              if (organisateur) OutlinedButton(onPressed: envoye ? null : envoyer, child: Text(envoye ? 'Envoyé, merci !' : 'Envoyer à l\u2019organisateur')),
            ]),
            if (santeDiag.isNotEmpty)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                shape: const Border(),
                title: const Text('Voir le détail', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                children: [Align(alignment: Alignment.centerLeft, child: Text(santeDiag, style: const TextStyle(fontSize: 14, height: 1.35)))],
              ),
          ],
        ]),
      ),
    );
  }

  Future<void> envoyer() async {
    final a = people.values.where((x) => x.admin && x.id != me?.id).toList();
    if (a.isEmpty) return;
    try {
      await sb.from('messages').insert({'from_id': me!.id, 'to_id': a.first.id, 'body': '⌚ Ma montre (${montre ?? 'inconnue'}) ne remonte pas.\n${res == 'manque' ? 'Il manque une course' : raisonSante(montre).$1}\n$santeDiag'});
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
    final garmin = montre == 'Garmin';
    final organisateur = people.values.any((x) => x.admin && x.id != me?.id);
    return Scaffold(
      appBar: AppBar(title: Text('Relier ma montre${garmin ? ' Garmin' : ''}')),
      body: ListView(controller: defile, padding: EdgeInsets.fromLTRB(16, 8, 16, 24 + MediaQuery.paddingOf(context).bottom), children: [
        if (res != null) pourquoi(organisateur),
        Row(children: [
          Expanded(child: Text(montre == null ? 'Quelle montre as-tu ?' : 'Ma montre : $montre', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17))),
          TextButton(onPressed: changer, child: Text(montre == null ? 'Choisir' : 'Changer', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
        ]),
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
