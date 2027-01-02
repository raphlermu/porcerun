import 'dart:io';

/// Version destinée à l'App Store ou à Google Play (fabriquée avec --dart-define=STORE=true).
/// Sans la lecture Dexcom (accès non officiel, refusé par les stores) ni les liens TestFlight et APK.
const kStore = bool.fromEnvironment('STORE');

const kAppStore = 'https://apps.apple.com/app/id6847645824';
const kPlayStore = 'https://play.google.com/store/apps/details?id=fr.raphael.runapp';
String get lienStore => Platform.isIOS ? kAppStore : kPlayStore;

const kConfidentialite = 'https://github.com/raphlermu/porcerun/blob/main/CONFIDENTIALITE.md';
const kAssistance = 'https://github.com/raphlermu/porcerun/blob/main/ASSISTANCE.md';
