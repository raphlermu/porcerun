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

  /// Flouter le départ et l'arrivée de mes sorties pour les autres (actif par défaut)
  static final blurEnds = ValueNotifier<bool>(true);

  static Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      voice.value = p.getBool('pf_voice') ?? true;
      satellite.value = p.getBool('pf_sat') ?? false;
      badgePopup.value = p.getBool('pf_badges') ?? true;
      groupPhoto.value = p.getBool('pf_group') ?? true;
      blurEnds.value = p.getBool('pf_blur') ?? true;
      radioAuto.value = p.getBool('pf_radio_auto') ?? true;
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
