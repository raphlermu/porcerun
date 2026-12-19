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
  'Carte façon Plans : tracé orange fluide, zoom, recentrage et suivi automatique',
  'Apple Watch refaite : carte claire, flèche de virage, zoom à la couronne, stats jour/nuit, glycémie en g/L',
  'Mes chaussures : les kilomètres de chaque paire',
  'Photo de groupe après une sortie à plusieurs',
  'Nouvelle barre du bas et accueil allégé',
  'Pop-up animée quand tu débloques un badge',
  'Nouvel écran Préférences (voix, carte, badges, thème)',
  'Départ et arrivée de tes sorties masqués aux autres coureurs',
  'Radio pendant la sortie : Fun Radio, Skyrock, Chérie FM, Mouv\u2019 ou n\u2019importe quelle autre (bouton radio en haut de l\u2019écran de sortie)',
  'Tracer ton parcours au doigt ou aimanté aux chemins, avec distance, dénivelé et surfaces en direct',
  'Nouvelles préférences : confettis, retour tactile, son, économie de batterie, position en direct, flou du départ',
  'Une cinquantaine de badges, rangés par packs, avec description au toucher',
  'Badges « Rues de Porcelette » : combien de rues du village tu as déjà parcourues (ex. 100 sur 380)',
  'Tu peux supprimer une de tes sorties (corbeille en haut de sa page)',
  'Signalements du village (boue, verglas, arbre tombé, chasse) visibles 48 h',
  'Première ouverture : on te demande ta montre (Apple Watch, Garmin…) et si tu veux remonter tes données de santé (2 derniers mois)',
  'Sortie en direct sur l\u2019écran verrouillé et dans la Dynamic Island, avec cœur, glycémie et flèche de virage (iPhone)',
  'Âge et téléphone désormais privés',
  'Suppression de ton compte possible dans les Préférences',
];

Future<void> showWhatsNew(BuildContext context) async {
  if (kBuild == 0) return;
  try {
    final p = await SharedPreferences.getInstance();
    final seen = p.getInt('seenBuild') ?? 0;
    await p.setInt('seenBuild', kBuild);
    if (seen == 0 || seen >= kBuild || !context.mounted) return;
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
