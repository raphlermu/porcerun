import 'dart:io';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'main.dart' show kOrange;

const _tourKey = 'tour_seen';
const _tourVersion = 'v1';

// image, ratio largeur/hauteur, titre, texte, iPhone seulement ?
const _slides = <(String, double, String, String, bool)>[
  ('assets/tour/badges.jpg', 720 / 1470, 'Plus de 50 badges \u{1F3C5}', 'Tous tes badges sont rangés par packs. Touche un badge pour voir comment le débloquer et où tu en es. Il y a même les rues de Porcelette que tu as déjà parcourues.', false),
  ('assets/tour/accueil.jpg', 720 / 1472, 'La radio sur l\u2019accueil \u{1F4FB}', 'Le bouton radio, à côté de « Parcours », te laisse choisir Fun Radio, Skyrock, Chérie FM, Mouv\u2019 ou n\u2019importe quelle autre station.', false),
  ('assets/tour/radio.jpg', 720 / 1473, 'Radio ou ta musique ?', 'Au départ d\u2019une sortie, on te demande si tu veux lancer une radio. Tu peux aussi garder ta propre musique.', false),
  ('assets/tour/parcours.jpg', 720 / 1474, 'Trace ton parcours \u270D\uFE0F', 'Dessine ton parcours au doigt ou aimanté aux chemins, avec la distance, le dénivelé et les surfaces en direct. Le bouton est en haut, à droite de « Parcours du village ».', false),
  ('assets/tour/ecran_verrouille.jpg', 720 / 1564, 'Sortie en direct sur l\u2019écran verrouillé', 'Distance, temps et allure restent visibles téléphone verrouillé, avec ta fréquence cardiaque, ta glycémie et la flèche du prochain virage si tu suis un parcours.', true),
  ('assets/tour/montre.jpg', 520 / 633, 'Apple Watch \u231A', 'La carte est plus lisible, avec la flèche du prochain virage tout en haut. Quand tu lances la sortie depuis le téléphone, la montre s\u2019ouvre aussi et tu peux la terminer depuis le poignet. Le GPS est plus fluide.', true),
  ('assets/tour/prefs.jpg', 720 / 1459, 'Tes préférences', 'Thème, carte, voix, badges, confettis, radio, économie de batterie, floutage du départ… tout se règle ici, dans ton profil.', false),
];

List<(String, double, String, String, bool)> get _list => [for (final s in _slides) if (!s.$5 || Platform.isIOS) s];

/// Diaporama des nouveautés : une seule fois après la mise à jour
Future<void> showTourOnce(BuildContext context) async {
  final p = await SharedPreferences.getInstance();
  if (p.getString(_tourKey) == _tourVersion) return;
  await p.setString(_tourKey, _tourVersion);
  if (!context.mounted) return;
  await showTour(context);
}

Future<void> showTour(BuildContext context) {
  return Navigator.of(context).push(MaterialPageRoute(fullscreenDialog: true, builder: (_) => const _TourPage()));
}

class _TourPage extends StatefulWidget {
  const _TourPage();
  @override
  State<_TourPage> createState() => _TourPageState();
}

class _TourPageState extends State<_TourPage> {
  final ctl = PageController();
  int i = 0;

  @override
  void dispose() {
    ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final last = i == _list.length - 1;
    return Scaffold(
      backgroundColor: const Color(0xFFFDF1EC),
      body: SafeArea(
        child: Column(children: [
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(onPressed: () => Navigator.pop(context), child: const Text('Passer')),
          ),
          Expanded(
            child: PageView(
              controller: ctl,
              onPageChanged: (v) => setState(() => i = v),
              children: [
                for (final s in _list)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Column(children: [
                      Expanded(
                        child: Center(
                          child: FittedBox(
                            fit: BoxFit.contain,
                            child: SizedBox(
                              width: 300,
                              height: 300 / s.$2,
                              child: Container(
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(24),
                                  border: Border.all(color: const Color(0xFF2B2B2B), width: 4),
                                  boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 14, offset: Offset(0, 6))],
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: Image.asset(s.$1, fit: BoxFit.fill),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(s.$3, textAlign: TextAlign.center, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 6),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 120),
                        child: SingleChildScrollView(child: Text(s.$4, textAlign: TextAlign.center, style: const TextStyle(fontSize: 15, height: 1.35))),
                      ),
                    ]),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (var k = 0; k < _list.length; k++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                margin: const EdgeInsets.symmetric(horizontal: 3),
                width: k == i ? 22 : 8,
                height: 8,
                decoration: BoxDecoration(color: k == i ? kOrange : const Color(0xFFD9C9C2), borderRadius: BorderRadius.circular(4)),
              ),
          ]),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 14, 24, 18),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => last ? Navigator.pop(context) : ctl.nextPage(duration: const Duration(milliseconds: 300), curve: Curves.easeOut),
                child: Text(last ? 'C\u2019est parti !' : 'Suivant'),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
