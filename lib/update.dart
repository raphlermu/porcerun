import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Numéro de build injecté à la compilation (--dart-define=BUILD=...)
const kBuild = int.fromEnvironment('BUILD', defaultValue: 0);
const kApkUrl = 'https://github.com/raphlermu/porcerun/releases/download/android-latest/porcerun.apk';

bool _shown = false;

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
const kWhatsNew = <String>[
  'Parcours du village : enregistre et partage tes parcours',
  'Cours un parcours en partant de chez toi : l\u2019appli calcule l\u2019aller et le retour',
  'GPS plus fluide et carte de secours si le satellite ne charge pas',
  'Bouton « Y aller à pied » vers le lieu de départ',
  'Onglet Membres, compteur d\u2019inscrits et lieu de départ sur la prochaine course',
  'Messages : on voit quand l\u2019autre est en train d\u2019écrire',
  'Importe tes courses depuis Apple Santé / Health Connect (montre comprise) – dans le Profil',
  'Appli Apple Watch : carte, chemins de champ et forêt, flèche « dans 50 m », cœur',
  'Virages annoncés sur toutes les montres (Garmin…) par notification',
  'Stats par semaine, mois, année',
  'Bouton « Inviter des amis » dans le Profil',
  'Choisis ton thème : Original ou 5 thèmes de Noël 🎄 (dans le Profil)',
  'Notifications corrigées',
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
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 18, 22, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Center(child: Container(width: 40, height: 5, decoration: BoxDecoration(color: const Color(0x558E9197), borderRadius: BorderRadius.circular(3)))),
            const SizedBox(height: 14),
            Row(children: [
              const Icon(Icons.auto_awesome, color: Color(0xFFF5C518), size: 26),
              const SizedBox(width: 10),
              const Text('Nouveau', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
            ]),
            const SizedBox(height: 14),
            for (final n in kWhatsNew)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Padding(padding: EdgeInsets.only(top: 2), child: Icon(Icons.check_circle, color: Color(0xFFF5C518), size: 20)),
                  const SizedBox(width: 10),
                  Expanded(child: Text(n, style: const TextStyle(fontSize: 15.5, height: 1.3))),
                ]),
              ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                style: FilledButton.styleFrom(backgroundColor: const Color(0xFFF5C518), foregroundColor: const Color(0xFF1B1B1B), padding: const EdgeInsets.symmetric(vertical: 14)),
                onPressed: () => Navigator.pop(c),
                child: const Text('C\u2019est parti !', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              ),
            ),
          ]),
        ),
      ),
    );
  } catch (_) {}
}
