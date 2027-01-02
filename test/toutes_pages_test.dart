// Parcourt toutes les pages, appuie sur chaque élément touchable et liste ceux qui n'ont aucun effet.
// Aucun accès au vrai serveur : tout le réseau est coupé pendant les essais.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:runapp/account.dart';
import 'package:runapp/alerts.dart';
import 'package:runapp/boucles.dart';
import 'package:runapp/coach.dart';
import 'package:runapp/cockpit.dart';
import 'package:runapp/draw.dart';
import 'package:runapp/extras.dart';
import 'package:runapp/home_address.dart';
import 'package:runapp/meteo.dart';
import 'package:runapp/parcours.dart';
import 'package:runapp/past_runs.dart';
import 'package:runapp/posts.dart';
import 'package:runapp/shoes.dart';
import 'package:runapp/village.dart';
import 'package:runapp/data.dart';
import 'package:runapp/main.dart';
import 'package:runapp/montre.dart';
import 'package:runapp/social.dart';

class Pages extends NavigatorObserver {
  int n = 0;
  @override
  void didPush(Route route, Route? previousRoute) => n++;
}

final pages = Pages();
final ennuis = <String>[];
int rappels = 0;

Profile moi() => Profile(id: 'moi', prenom: 'Essai', nom: 'Test', age: 36, niveau: 'Débutant');
Run sortie({bool inscrit = false}) => Run(id: 'r1', organizer: 'autre', date: DateTime.now().add(const Duration(days: 2)), slot: '10 h', km: 6, level: 'Tous niveaux', ids: {if (inscrit) 'moi', 'autre'}, joined: inscrit);

Future<void> attend(WidgetTester t, [int ms = 900]) async {
  for (var i = 0; i < ms ~/ 100; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> ecran(WidgetTester t, Widget w) async {
  t.view.physicalSize = const Size(390 * 2, 2600 * 2);
  t.view.devicePixelRatio = 2;
  addTearDown(t.view.reset);
  final avant = FlutterError.onError;
  FlutterError.onError = (d) {
    final s = d.exceptionAsString();
    if (s.contains('overflowed')) ennuis.add(s.split('\n').first);
    debugPrint('NOTE ${s.split('\n').first}');
  };
  addTearDown(() => FlutterError.onError = avant);
  await t.pumpWidget(MaterialApp(theme: ThemeData.dark(), navigatorObservers: [pages], home: w));
  await attend(t);
  FlutterError.onError = avant;
}

int appels = 0;

/// Ce que l'on voit à l'écran, en texte
String vue(WidgetTester t) {
  final o = StringBuffer();
  void v(Element e) {
    final w = e.widget;
    if (w is RichText) o.write('${w.text.toPlainText()}/${w.text.style?.color}|');
    if (w is Icon) o.write('${w.icon?.codePoint}/${w.color}|');
    if (w is Switch) o.write('sw${w.value}|');
    if (w is Checkbox) o.write('cb${w.value}|');
    if (w is Slider) o.write('sl${w.value}|');
    if (w is RawChip) o.write('ch${w.selected}|');
    if (w is EditableText) o.write('ed${w.focusNode.hasFocus}${w.controller.text}|');
    if (w is DecoratedBox) o.write('${w.decoration.hashCode}|');
    e.visitChildren(v);
  }

  WidgetsBinding.instance.rootElement!.visitChildren(v);
  return o.toString();
}

String nomDe(Element e) {
  final l = <String>[];
  void v(Element x) {
    final w = x.widget;
    if (w is RichText && l.length < 3) l.add(w.text.toPlainText());
    if (w is Icon && l.isEmpty) l.add('icône ${w.icon?.codePoint.toRadixString(16)}');
    x.visitChildren(v);
  }

  v(e);
  return l.where((x) => x.trim().isNotEmpty && x.runes.first < 0xE000).take(2).join(' / ').replaceAll('\n', ' ') + (l.any((x) => x.startsWith('icône')) ? ' [${l.firstWhere((x) => x.startsWith('icône'))}]' : '');
}

/// Tout ce qui se touche, sans doublon, visible à l'écran
List<(Offset, String)> cibles(WidgetTester t) {
  final o = <(Offset, String)>[];
  final vus = <String>{};
  void v(Element e) {
    final w = e.widget;
    if ((w is GestureDetector && w.onTap != null) || (w is InkResponse && w.onTap != null) || (w is Switch && w.onChanged != null)) {
      final r = e.renderObject;
      if (r is RenderBox && r.hasSize && r.size.width > 4 && r.size.height > 4) {
        final c = r.localToGlobal(r.size.center(Offset.zero));
        if (t.hitTestOnBinding(c).path.any((x) => x.target == r) && vus.add('${c.dx.round()},${c.dy.round()}')) o.add((c, nomDe(e)));
      }
    }
    e.visitChildren(v);
  }

  WidgetsBinding.instance.rootElement!.visitChildren(v);
  return o;
}

/// L'appli oublie le profil quand le serveur ne répond pas : on le remet avant chaque page
void remet() {
  me = moi();
    people = {'moi': me!, 'autre': Profile(id: 'autre', prenom: 'Un', nom: 'Autre', age: 40, niveau: 'Débutant', admin: true)};
    runs
      ..clear()
      ..add(sortie());
}

void main() {
  final b = LiveTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({'intro_seen': 'v2', 'reglement': 1, 'aideMontreVue': true, 'watchKind': 'aucune'});
    b.defaultBinaryMessenger.allMessagesHandler = (canal, h, m) {
      if (!canal.startsWith('flutter/') && !canal.contains('path_provider')) appels++;
      if (canal == 'flutter/platform' && m != null) {
        final c = const JSONMethodCodec().decodeMethodCall(m).method;
        if (c.startsWith('Clipboard')) appels++;
      }
      if (h != null) return h(m);
      if (canal.startsWith('flutter/')) return b.defaultBinaryMessenger.delegate.send(canal, m);
      return Future.value(const StandardMethodCodec().encodeSuccessEnvelope(null));
    };
    await Supabase.initialize(url: 'http://localhost:1', anonKey: 'essai');
    remet();
  });


  final ancienne = sortie(inscrit: true);
  final tout = <String, Widget Function()>{
    'Accueil complet': () => HomeShell(onReset: () {}),
    'Courir': () => Scaffold(body: SafeArea(child: CourirPage(onProposer: (_) => appels++))),
    'Actus': () => const FeedPage(),
    'Messages': () => Scaffold(body: MessagesPage(onReset: () {})),
    'Membres': () => Scaffold(body: MessagesPage(onReset: () {}, members: true)),
    'Conversation': () => ChatScreen(who: people['autre']!),
    'Discussion de sortie': () => RunChatScreen(run: ancienne),
    'Profil': () => Scaffold(body: ProfilePage(onReset: () {})),
    'Préférences': () => SettingsPage(onReset: () {}),
    'Notifications': () => const AlertsPage(),
    'Coach': () => const CoachPage(),
    'Boucles': () => const BouclesPage(),
    'Parcours': () => const ParcoursPage(),
    'Dessiner': () => const DrawRoutePage(),
    'Chaussures': () => const ShoesPage(),
    'Météo': () => const WeekWeatherPage(),
    'Adresse': () => const HomeAddressPage(),
    'Publier': () => const NewPostPage(),
    'Programmer une sortie': () => Scaffold(body: SchedulePage(onPublished: () => appels++)),
    'Créer un événement': () => Scaffold(body: SchedulePage(asEvent: true, onPublished: () => appels++)),
    'Détail sortie': () => RunDetail(run: sortie()),
    'Détail sortie, inscrit': () => RunDetail(run: ancienne),
    'Sorties passées': () => const PastRunsPage(),
    'Sortie passée': () => PastRunPage(run: ancienne),
    'Course en direct': () => LiveScreen(run: sortie(inscrit: true)),
    'Résultat': () => const ResultScreen(km: 6, seconds: 2400),
    'Membre': () => MemberPage(p: people['autre']!),
    'Ajouter une course officielle': () => const AddOfficialPage(),
    'Montre': () => const MontrePage(montre: 'Garmin', resultat: 'x'),
  };

  tout.forEach((page, fait) {
    testWidgets(page, (t) async {
      t.view.physicalSize = const Size(390 * 2, 2600 * 2);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await t.binding.setSurfaceSize(const Size(390, 2600));
      var ou = 'ouverture';
      final avant = FlutterError.onError;
      FlutterError.onError = (d) {
        final s = d.exceptionAsString().split('\n').first;
        if (!s.contains('HTTP') && !s.contains('statusCode')) debugPrint('ERREUR $page > $ou : $s');
      };
      try {
        Future<void> ouvre() async {
          remet();
          await t.pumpWidget(MaterialApp(key: UniqueKey(), theme: ThemeData.dark(), navigatorObservers: [pages], home: fait()));
          await attend(t, 700);
        }

        await ouvre();
        final n = cibles(t).length;
        debugPrint('PAGE $page : $n boutons');
        for (var i = 0; i < n; i++) {
          if (i > 0) {
            ou = 'ouverture';
            await ouvre();
          }
          final l = cibles(t);
          if (i >= l.length) break;
          ou = l[i].$2;
          final v = vue(t), p = pages.n, a = appels;
          await t.tapAt(l[i].$1);
          var ok = false;
          for (var k = 0; k < 9 && !ok; k++) {
            await t.pump(const Duration(milliseconds: 100));
            ok = pages.n > p || appels > a || vue(t) != v;
          }
          await attend(t, 300);
          debugPrint('${ok ? 'OK' : 'SANS EFFET'} $page > $ou');
        }
      } finally {
        await t.pumpWidget(const SizedBox());
        await attend(t, 300);
        FlutterError.onError = avant;
      }
    }, timeout: const Timeout(Duration(minutes: 12)));
  });
}
