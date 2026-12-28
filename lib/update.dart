import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'look.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Numéro de build injecté à la compilation (--dart-define=BUILD=...)
const kBuild = int.fromEnvironment('BUILD', defaultValue: 0);
const kApkUrl = 'https://github.com/raphlermu/porcerun/releases/download/android-latest/porcerun.apk';

bool _shown = false;

/// Dernières versions publiées (pour savoir qui est à jour)
Future<Map<String, int>> latestBuilds() async {
  final out = <String, int>{};
  for (final e in {'ios': 'ios-build.txt', 'android': 'android-build.txt'}.entries) {
    try {
      final c = HttpClient()..connectionTimeout = const Duration(seconds: 8);
      final r = await (await c.getUrl(Uri.parse('https://github.com/raphlermu/porcerun/releases/download/android-latest/${e.value}'))).close();
      if (r.statusCode == 200) out[e.key] = int.tryParse((await r.transform(utf8.decoder).join()).trim()) ?? 0;
      c.close();
    } catch (_) {}
  }
  return out;
}

Future<void> checkUpdate(BuildContext context) async {
  if (_shown || kBuild == 0) return;
  try {
    final file = Platform.isIOS ? 'ios-build.txt' : 'android-build.txt';
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    final req = await client.getUrl(Uri.parse('https://github.com/raphlermu/porcerun/releases/download/android-latest/$file'));
    final res = await req.close().timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) return;
    final latest = int.tryParse((await res.transform(utf8.decoder).join()).trim()) ?? 0;
    client.close();
    if (latest <= kBuild || !context.mounted) return;
    _shown = true;
    showDialog(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Nouvelle version disponible'),
        content: Text(Platform.isIOS
            ? 'Une nouvelle version de Porce’run est prête. Ouvre TestFlight pour la mettre à jour.'
            : 'Une nouvelle version de Porce’run est prête. Télécharge-la et installe-la par-dessus : ton compte est conservé.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Plus tard')),
          FilledButton(
            onPressed: () {
              Navigator.pop(c);
              launchUrl(Uri.parse(Platform.isIOS ? 'itms-beta://' : kApkUrl), mode: LaunchMode.externalApplication);
            },
            child: const Text('Mettre à jour'),
          ),
        ],
      ),
    );
  } catch (_) {}
}


// Nouveautés affichées une fois, à la première ouverture après une mise à jour
// Uniquement les nouveautés de CETTE version (à remplacer à chaque build)
const kWhatsNew = <String>[
  'Fiche d\u2019une sortie : calories, foulées, nombre de montées et de descentes',
  'Une sortie que tu supprimes n\u2019est plus réimportée depuis Santé',
  'Import Santé : si aucune course n\u2019est trouvée, l\u2019appli t\u2019explique où autoriser ta montre Garmin',
  'Récupère les courses de ta montre en important tes fichiers GPX ou FIT, plusieurs à la fois',
  'La plus grande ascension ne dépasse plus le dénivelé total',
  'Pause automatique : le chrono s\u2019arrête tout seul quand tu t\u2019arrêtes (feu rouge, lacet) et repart quand tu reprends (désactivable dans Préférences)',
  'Boucles autour de chez moi : choisis une distance ou une durée, l\u2019appli propose des boucles avec leur trafic (très calme, plutôt calme, routes passantes) (bouton « Créer ma boucle » sur l\u2019accueil), avec les sentiers balisés et fréquentés mis en avant, à regarder en grand sur la carte avant de partir, avec des flèches pour le sens',
  'Boucles : choisis une fourchette (de 6 à 9 km par exemple) ; difficulté, dénivelé, durée et part de chemins et de routes affichés pour chaque boucle',
  'Boucles : les usines, parkings et voies privées connus sont évités',
  'Créer ma boucle : tape ton adresse pour partir de chez toi, ou pars de là où tu es ; une petite vidéo te montre comment faire (bouton ? en haut)',
  'Nouvelle mise en page : gros boutons sur l\u2019accueil, noms sous les icônes du bas, bouton Courir au centre, effet verre',
  'Mode nuit : automatique le soir, ou à ton choix dans Préférences',
  'Une courte vidéo de présentation de l\u2019appli au premier démarrage',
  'Vidéo de lancement de 6 secondes à l\u2019ouverture',
];

Future<void> showWhatsNew(BuildContext context, {bool silent = false}) async {
  if (kBuild == 0) return;
  try {
    final p = await SharedPreferences.getInstance();
    final seen = p.getInt('seenBuild') ?? 0;
    // les nouveautés ne s'affichent qu'une fois par contenu (et non à chaque numéro de build)
    final id = kWhatsNew.join('|').codeUnits.fold<int>(0, (a, c) => (a * 31 + c) & 0x7fffffff).toString();
    final lastId = p.getString('seenWhatsNew');
    await p.setInt('seenBuild', kBuild);
    await p.setString('seenWhatsNew', id);
    if (silent || seen == 0 || lastId == id || !context.mounted) return;
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (c) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * .8),
          child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 18, 22, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Center(child: Container(width: 40, height: 5, decoration: BoxDecoration(color: const Color(0x558E9197), borderRadius: BorderRadius.circular(3)))),
            const SizedBox(height: 14),
            Row(children: [
              Icon(Icons.auto_awesome, color: kYellow, size: 26),
              const SizedBox(width: 10),
              const Text('Nouveau', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
            ]),
            const SizedBox(height: 14),
            Flexible(
              child: SingleChildScrollView(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final n in kWhatsNew)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Padding(padding: const EdgeInsets.only(top: 2), child: Icon(Icons.check_circle, color: kYellow, size: 20)),
                  const SizedBox(width: 10),
                  Expanded(child: Text(n, style: const TextStyle(fontSize: 15.5, height: 1.3))),
                ]),
              ),
                ]),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                style: FilledButton.styleFrom(backgroundColor: kYellow, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 14)),
                onPressed: () => Navigator.pop(c),
                child: const Text('C\u2019est parti !', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              ),
            ),
          ]),
        ),
        ),
      ),
    );
  } catch (_) {}
}
// version publique du 19/12/2026
