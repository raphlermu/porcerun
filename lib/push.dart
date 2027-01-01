import 'package:flutter/services.dart';
import 'package:app_badge_plus/app_badge_plus.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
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
// État lisible des notifications, affiché dans le profil
final ValueNotifier<String> pushStatus = ValueNotifier('Notifications : vérification…');
bool _saved = false;
bool _listening = false;
DateTime? _lastTry;

// Réessaie l'inscription (au plus une fois par minute) tant que le téléphone n'est pas enregistré
Future<void> retryPush() async {
  if (_saved) return;
  if (_lastTry != null && DateTime.now().difference(_lastTry!).inSeconds < 60) return;
  await registerPush();
}

/// Appli ouverte : la pastille de l'icône repart de zéro.
/// Sur Android, le chiffre vient des notifications encore affichées : on les retire.
Future<void> effacePastille() async {
  try {
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      await AppBadgePlus.updateBadge(0);
    } else {
      await FlutterLocalNotificationsPlugin().cancelAll();
    }
  } catch (_) {}
}

Future<void> initPush() async {
  try {
    await Firebase.initializeApp(options: _options);
    _ready = true;
  } catch (_) {}
}

// Demande l'autorisation et enregistre le jeton de l'appareil pour l'utilisateur connecté
Future<void> registerPush() async {
  _lastTry = DateTime.now();
  if (!_ready) {
    pushStatus.value = 'Notifications : service indisponible';
    return;
  }
  final uid = sb.auth.currentUser?.id;
  if (uid == null) return;
  try {
    final m = FirebaseMessaging.instance;
    final st = await m.requestPermission(alert: true, badge: true, sound: true);
    if (st.authorizationStatus == AuthorizationStatus.denied) {
      pushStatus.value = 'Notifications refusées (à activer dans Réglages)';
      return;
    }
    await m.setForegroundNotificationPresentationOptions(alert: true, badge: true, sound: true);
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      String? apns;
      for (var i = 0; i < 15 && (apns = await m.getAPNSToken()) == null; i++) {
        await Future.delayed(const Duration(seconds: 1));
      }
      if (apns == null) {
        pushStatus.value = 'Notifications : en attente d’Apple (réessai auto)';
        return;
      }
    }
    final t = await m.getToken();
    if (t == null) {
      pushStatus.value = 'Notifications : pas de jeton (réessai auto)';
      return;
    }
    final err = await _save(t);
    if (err != null) {
      pushStatus.value = 'Notifications : enregistrement refusé ($err)';
      return;
    }
    _saved = true;
    pushStatus.value = 'Notifications activées ✅';
    if (!_listening) {
      _listening = true;
      m.onTokenRefresh.listen(_save);
      FirebaseMessaging.onMessageOpenedApp.listen((msg) => pushOpen.value = {...msg.data, 'titre': msg.notification?.title ?? ''});
      // appli ouverte : on fait vibrer à chaque message reçu
      FirebaseMessaging.onMessage.listen((msg) {
        HapticFeedback.heavyImpact();
        Future.delayed(const Duration(milliseconds: 180), HapticFeedback.heavyImpact);
        HapticFeedback.vibrate();
      });
      final first = await m.getInitialMessage();
      if (first != null) pushOpen.value = {...first.data, 'titre': first.notification?.title ?? ''};
    }
  } catch (e) {
    final x = '$e';
    pushStatus.value = 'Notifications : erreur (${x.length > 80 ? x.substring(0, 80) : x})';
  }
}

Future<String?> _save(String t) async {
  final uid = sb.auth.currentUser?.id;
  if (uid == null) return 'pas connecté';
  try {
    await sb.from('push_tokens').upsert({'token': t, 'user_id': uid, 'platform': defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android', 'updated_at': DateTime.now().toUtc().toIso8601String()});
    return null;
  } catch (e) {
    final x = '$e';
    return x.length > 60 ? x.substring(0, 60) : x;
  }
}

Future<void> unregisterPush() async {
  if (!_ready) return;
  try {
    final t = await FirebaseMessaging.instance.getToken();
    if (t != null) await sb.from('push_tokens').delete().eq('token', t);
  } catch (_) {}
}
