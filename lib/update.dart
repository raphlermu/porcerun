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
  'Synchroniser : une fenêtre montre le résultat, et si rien n\u2019arrive de ta montre, une page te dit pourquoi et quoi faire',
  'Proposer une sortie ou créer un événement : en haut de Courir, ou dans Actus › Publier',
  'Nouvelle présentation : accueil avec ta semaine et le podium, onglet Courir avec la carte. Tu préfères l\u2019ancienne ? Préférences › Présentation',
  'Partager ma sortie : ajoute une photo ou une vidéo, et l\u2019erreur « Publication impossible » est réparée',
  'Ton coach gratuit est là (bouton Courir) : il te prépare à une course ou te fait progresser, avec un calendrier qui s\u2019adapte à tes vraies sorties',
  'Pendant une séance, le coach te parle dans les écouteurs : ralentir, accélérer, temps de repos',
  'Badges « Rues de Porcelette » : les rues que tu as courues sont enfin comptées, avec des paliers adaptés au village',
  'Badges : une animation pour chaque badge gagné, même avec ta montre ; touche un badge gagné pour la revoir',
  'Créer ma boucle : « Rues du village » propose plus de boucles, au moins 5 quand le village le permet',
  'Créer ma boucle : « Mes rues manquantes » te trace un parcours par les rues de Porcelette que tu n\u2019as pas encore courues',
  'Sorties précédentes : bouton « J\u2019y étais aussi » si tu as oublié de t\u2019inscrire ou de dire « Je suis là »',
  'Badges : une sortie du village où tu es inscrit compte aussi quand tu l\u2019enregistres avec ta montre',
  'Créer ma boucle : un seul tour par défaut, ou choisis 2, 3 ou 4 tours',
  'Montres Garmin et autres : la remontée des courses est réparée, avec une aide pas à pas (Profil › Ma montre ne remonte pas ?)',
  'Météo toute neuve : ciel animé, heure par heure, 10 jours (appuie sur un jour), et le meilleur moment pour courir',
  'Icône de l\u2019appli : une pastille compte ce que tu as manqué, elle s\u2019efface à l\u2019ouverture',
  'Accueil plus simple : courir seul, boucle, parcours, radio et proposer une sortie sont dans le bouton Courir ; les membres sont dans Messages',
  'Vie privée : ton départ et ton arrivée sont aussi cachés sur les parcours que tu partages et sur ta position en direct',
  'Départ de course : la carte s\u2019affiche en grand dès le compte à rebours, centrée sur toi',
  'Créer ma boucle : le parcours évite de longer les routes, sauf s\u2019il n\u2019y a pas d\u2019autre passage',
  'Un appui sur l\u2019écran ferme l\u2019animation de démarrage',
  'Fin de course sans réseau : ta course est gardée sur ton téléphone et s\u2019envoie toute seule',
  'Les courses de ta montre arrivent dès que tu reviens dans l\u2019appli ; bouton « Synchroniser mes sorties » dans Profil',
  'Encouragements : un bandeau sur l\u2019accueil montre qui court ; écris un mot ou envoie un vocal, il l\u2019entend en courant',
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
// version publique du 28/12/2026 (après-midi)
