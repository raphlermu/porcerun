import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'data.dart';

// Configuration Firebase (fichiers GoogleService-Info.plist / google-services.json, non secrets)
FirebaseOptions get _options => defaultTargetPlatform == TargetPlatform.iOS
    ? const FirebaseOptions(
        apiKey: 'AIzaSyDzQNiE5yxwmwssywRqAW8I3BPafjvy4-Y',
        appId: '1:495650612910:ios:bc511b8f43dad10a86ef3f',
        messagingSenderId: '495650612910',
        projectId: 'porcerun',
        storageBucket: 'porcerun.firebasestorage.app',
        iosBundleId: 'fr.raphael.runapp',
      )
    : const FirebaseOptions(
        apiKey: 'AIzaSyAthPSwwTNG_5nFS73MF17bBLEbdvqyAVw',
        appId: '1:495650612910:android:11eb66af0be2cfdc86ef3f',
        messagingSenderId: '495650612910',
        projectId: 'porcerun',
        storageBucket: 'porcerun.firebasestorage.app',
      );

bool _ready = false;

// Notification touchée : l'accueil ouvre la course ou la discussion correspondante
final ValueNotifier<Map<String, dynamic>?> pushOpen = ValueNotifier(null);

Future<void> initPush() async {
  try {
    await Firebase.initializeApp(options: _options);
    _ready = true;
  } catch (_) {}
}

// Demande l'autorisation et enregistre le jeton de l'appareil pour l'utilisateur connecté
Future<void> registerPush() async {
  if (!_ready) return;
  final uid = sb.auth.currentUser?.id;
  if (uid == null) return;
  try {
    final m = FirebaseMessaging.instance;
    final st = await m.requestPermission(alert: true, badge: true, sound: true);
    if (st.authorizationStatus == AuthorizationStatus.denied) return;
    await m.setForegroundNotificationPresentationOptions(alert: false, badge: true, sound: false);
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      for (var i = 0; i < 10 && await m.getAPNSToken() == null; i++) {
        await Future.delayed(const Duration(seconds: 1));
      }
    }
    final t = await m.getToken();
    if (t != null) await _save(t);
    m.onTokenRefresh.listen(_save);
    FirebaseMessaging.onMessageOpenedApp.listen((msg) => pushOpen.value = Map<String, dynamic>.from(msg.data));
    final first = await m.getInitialMessage();
    if (first != null) pushOpen.value = Map<String, dynamic>.from(first.data);
  } catch (_) {}
}

Future<void> _save(String t) async {
  final uid = sb.auth.currentUser?.id;
  if (uid == null) return;
  try {
    await sb.from('push_tokens').upsert({'token': t, 'user_id': uid, 'platform': defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android', 'updated_at': DateTime.now().toUtc().toIso8601String()});
  } catch (_) {}
}

Future<void> unregisterPush() async {
  if (!_ready) return;
  try {
    final t = await FirebaseMessaging.instance.getToken();
    if (t != null) await sb.from('push_tokens').delete().eq('token', t);
  } catch (_) {}
}
