import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Préférences de l'appli, gardées sur l'appareil
class Prefs {
  /// Guidage vocal activé au départ d'une course
  static final voice = ValueNotifier<bool>(true);

  /// Carte satellite (sinon plan clair façon Plans)
  static final satellite = ValueNotifier<bool>(false);

  /// Pop-up animée quand un badge se débloque
  static final badgePopup = ValueNotifier<bool>(true);

  /// Proposer la photo de groupe après une course de groupe
  static final groupPhoto = ValueNotifier<bool>(true);

  /// Relancer la dernière radio au départ d'une sortie
  static final radioAuto = ValueNotifier<bool>(true);

  /// Pause automatique quand on s'arrête
  static final autoPause = ValueNotifier<bool>(true);

  /// Apparence : 0 auto (nuit le soir), 1 comme le téléphone, 2 clair, 3 sombre
  static final darkMode = ValueNotifier<int>(0);

  /// Nouvelle présentation (cockpit, onglet Courir, fond nuit) ; coupée : l'ancienne
  static final nouvelleVue = ValueNotifier<bool>(true);

  /// Retour tactile (badge débloqué, fin de sortie)
  static final haptics = ValueNotifier<bool>(true);

  /// Petit son à l'arrivée d'un badge (coupé par défaut)
  static final sound = ValueNotifier<bool>(false);

  /// Étincelles / confettis dans la pop-up de badge
  static final confetti = ValueNotifier<bool>(true);

  /// Badges humoristiques (Boulangerie ouverte, Messe du dimanche…)
  static final humorBadges = ValueNotifier<bool>(true);

  /// Partager ma position en direct pendant une sortie (sinon : mode fantôme)
  static final liveShare = ValueNotifier<bool>(true);

  /// Économie de batterie : GPS moins précis et moins fréquent
  static final batterySaver = ValueNotifier<bool>(false);

  /// Flouter le départ et l'arrivée de mes sorties pour les autres (actif par défaut)
  static final blurEnds = ValueNotifier<bool>(true);

  /// La lampe du robot éclaire ce qu'on touche et ouvre les pages
  static final lampe = ValueNotifier<bool>(true);

  /// Le robot reste en haut à droite quand on descend sur l'accueil
  static final robotFixe = ValueNotifier<bool>(true);

  static Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      nouvelleVue.value = p.getBool('pf_vue2') ?? true;
      voice.value = p.getBool('pf_voice') ?? true;
      satellite.value = p.getBool('pf_sat') ?? false;
      badgePopup.value = p.getBool('pf_badges') ?? true;
      groupPhoto.value = p.getBool('pf_group') ?? true;
      haptics.value = p.getBool('pf_haptics') ?? true;
      sound.value = p.getBool('pf_sound') ?? false;
      confetti.value = p.getBool('pf_confetti') ?? true;
      humorBadges.value = p.getBool('pf_humor') ?? true;
      liveShare.value = p.getBool('pf_live') ?? true;
      batterySaver.value = p.getBool('pf_saver') ?? false;
      lampe.value = p.getBool('pf_lampe') ?? true;
      robotFixe.value = p.getBool('pf_robot_fixe') ?? true;
      blurEnds.value = p.getBool('pf_blur') ?? true;
      radioAuto.value = p.getBool('pf_radio_auto') ?? true;
      autoPause.value = p.getBool('pf_autopause') ?? true;
      darkMode.value = p.getInt('pf_dark') ?? 0;
    } catch (_) {}
  }

  static Future<void> set(String key, ValueNotifier<bool> n, bool v) async {
    n.value = v;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool(key, v);
    } catch (_) {}
  }
}
