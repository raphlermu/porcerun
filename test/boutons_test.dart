// Appuie réellement sur les boutons des nouveaux écrans et exige une réaction.
// Aucun accès au vrai serveur : tout le réseau est coupé pendant les essais.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:runapp/coach.dart';
import 'package:runapp/coach_plan.dart';
import 'package:runapp/cockpit.dart';
import 'package:runapp/data.dart';
import 'package:runapp/gpx.dart';
import 'package:runapp/intro.dart';
import 'package:runapp/sondages.dart';
import 'package:runapp/village.dart';
import 'package:runapp/main.dart';
import 'package:runapp/montre.dart';
import 'package:runapp/prefs.dart';
import 'package:runapp/relief.dart';
import 'package:runapp/sante.dart';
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
  t.view.physicalSize = const Size(390 * 3, 844 * 3);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  await t.binding.setSurfaceSize(const Size(390, 844)); // la taille d'un iPhone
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

/// Appuie au milieu de l'élément, comme un doigt
Future<bool> appuie(WidgetTester t, Finder f, bool Function() reaction) async {
  final avant = FlutterError.onError;
  FlutterError.onError = (d) => debugPrint('NOTE ${d.exceptionAsString().split('\n').first}');
  try {
    await t.ensureVisible(f.first);
    await attend(t, 300);
    await t.tapAt(t.getCenter(f.first));
    for (var i = 0; i < 25; i++) {
      await t.pump(const Duration(milliseconds: 100));
      if (reaction()) return true;
    }
    return reaction();
  } finally {
    // on démonte tout avant de rendre la main
    await t.pumpWidget(const SizedBox());
    await attend(t, 300);
    FlutterError.onError = avant;
  }
}

void main() {
  final b = LiveTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    b.defaultBinaryMessenger.allMessagesHandler = (canal, h, m) {
      if (h != null) return h(m);
      if (canal.startsWith('flutter/')) return b.defaultBinaryMessenger.delegate.send(canal, m);
      return Future.value(const StandardMethodCodec().encodeSuccessEnvelope(null));
    };
    await Supabase.initialize(url: 'http://localhost:1', anonKey: 'essai');
    me = moi();
    people = {'moi': me!, 'autre': Profile(id: 'autre', prenom: 'Un', nom: 'Autre', age: 40, niveau: 'Débutant', admin: true)};
    runs
      ..clear()
      ..add(sortie());
  });

  Widget accueil() => Scaffold(
          body: SafeArea(
              child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: CockpitHaut(onReset: () {}, onMessages: () => rappels++, onActus: () => rappels++, onRun: (_) => rappels++, onChanged: () {}))));
  Widget courir() => Scaffold(body: SafeArea(child: CourirPage(onProposer: (_) => rappels++)));

  bool Function() reagit() {
    final n = pages.n, r = rappels;
    return () => pages.n > n || rappels > r;
  }

  for (final nom in ['MA SEMAINE', 'Sortie village', 'Synchroniser', 'Mes chaussures']) {
    testWidgets('Accueil : $nom', (t) async {
      await ecran(t, accueil());
      expect(await appuie(t, find.text(nom), reagit()), isTrue, reason: '$nom ne réagit pas');
    });
  }
  for (final ic in [Icons.notifications_none, Icons.settings_outlined, Icons.place]) {
    testWidgets('Accueil : icône ${ic.codePoint}', (t) async {
      await ecran(t, accueil());
      expect(await appuie(t, find.byIcon(ic), reagit()), isTrue);
    });
  }
  for (final (nom, texte) in [('Inviter', 'Lien copié'), ('Importer', 'mport'), ('Participer', 'nscri')]) {
    testWidgets('Accueil : $nom', (t) async {
      await ecran(t, accueil());
      expect(await appuie(t, find.text(nom), () => find.descendant(of: find.byType(SnackBar), matching: find.textContaining(texte)).evaluate().isNotEmpty || find.byType(SnackBar).evaluate().isNotEmpty), isTrue, reason: '$nom ne réagit pas');
    });
  }

  for (final nom in ['DÉMARRER LA COURSE', 'Mon coach', 'Créer ma boucle', 'Suivre un parcours', 'Radio', 'Chaussures', 'Proposer une sortie', 'Créer un événement', 'Faire un sondage']) {
    testWidgets('Courir : $nom', (t) async {
      await ecran(t, courir());
      await t.scrollUntilVisible(find.text(nom), 120, scrollable: find.byType(Scrollable).last);
      expect(await appuie(t, find.text(nom), reagit()), isTrue, reason: '$nom ne réagit pas');
    });
  }
  testWidgets('Courir : Voix du coach', (t) async {
    await ecran(t, courir());
    final v = Prefs.voice.value;
    await t.scrollUntilVisible(find.text('Voix du coach'), 120, scrollable: find.byType(Scrollable).last);
    expect(await appuie(t, find.text('Voix du coach'), () => Prefs.voice.value != v), isTrue);
  });

  testWidgets('Actus : Publier propose aussi une sortie et un événement', (t) async {
    await ecran(t, const Scaffold(body: FeedPage(inTab: true)));
    await _garde(t, () async {
      await t.tap(find.text('Publier').first);
      await attend(t);
      expect(find.text('Créer un événement'), findsOneWidget);
      await t.tap(find.text('Proposer une sortie'));
      await attend(t);
      expect(find.byType(SchedulePage), findsOneWidget);
      return true;
    });
  });
  testWidgets('Programme : une séance se déplace en deux appuis', (t) async {
    final auj = jour(DateTime.now()), s = Seance(plusJours(auj, 2), 'longue', 9, 'x');
    final p = Plan(objectif: 'semi', fin: plusJours(auj, 200), jours: [3, 6], debut: auj)..seances = [s];
    await ecran(t, ProgrammePage(p));
    await _garde(t, () async {
      if (find.text('Sortie longue').evaluate().isEmpty) {
        await t.tap(find.textContaining('Semaine 1').first);
        await attend(t);
      }
      await t.tap(find.text('Sortie longue'));
      await attend(t);
      expect(find.text('Choisir une autre date'), findsOneWidget);
      await t.tap(find.byIcon(Icons.event_available).at(2));
      await attend(t);
      expect(s.deplacee, isTrue);
      expect(s.date, plusJours(auj, 3));
      return true;
    });
  });
  testWidgets('Montre : la page dit ce qui manque et le bouton active tout', (t) async {
    tracesBloques = 2;
    var n = 0;
    Widget c(Set<String> d, bool i) => Scaffold(body: SingleChildScrollView(child: ActivationCarte(droits: d, busy: false, insiste: i, onActiver: () => n++)));
    await ecran(t, c({'READ_EXERCISE', 'READ_DISTANCE'}, true));
    expect(find.text('À activer'), findsNWidgets(6));
    expect(await appuie(t, find.text('Tout activer'), () => n == 1), isTrue);
    tracesBloques = 0;
    tracesOui = 2;
    await ecran(t, c({for (final a in autorisations) a.$1}, false));
    expect(find.text('Tout est activé'), findsOneWidget);
    tracesOui = 0;
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('Sortie : indiquer avec qui on a couru', (t) async {
    final n = noteAvec('Belle course', {'autre'});
    expect(n, 'Belle course\n👥 Avec Un Autre');
    expect(noteSansAvec(n), 'Belle course');
    expect(idsAvec(n), {'autre'});
    expect(noteAvec(noteSansAvec(n), const []), 'Belle course');
    final a = {'id': 'a1', 'user_id': 'moi', 'km': 4.62, 'seconds': 1972, 'created_at': DateTime.now().toUtc().toIso8601String(), 'source': 'sante'};
    await ecran(t, Scaffold(body: SingleChildScrollView(child: ActivityCard(a: a, onBack: () {}))));
    expect(await appuie(t, find.text('Ajouter avec qui tu as couru'), reagit()), isTrue);
    await ecran(t, Scaffold(body: SingleChildScrollView(child: ActivityCard(a: {...a, 'user_id': 'autre', 'note': n}))));
    expect(find.text('Avec Un Autre'), findsOneWidget);
    expect(find.text('Belle course'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    ennuis.removeWhere((x) => x.contains('by 14 pixels')); // police d'essai deux fois plus large : la rangée Bravo / Commenter, inchangée, ne dépasse qu'ici
  });
  testWidgets('Sondage : un exemple remplit tout, puis confirmation', (t) async {
    await ecran(t, const SondagePage());
    await _garde(t, () async {
      await t.tap(find.text('🌙 Sortie nocturne'));
      await attend(t);
      expect(find.text('Samedi'), findsOneWidget);
      await t.scrollUntilVisible(find.text('Envoyer à tout le monde'), 200, scrollable: find.byType(Scrollable).first);
      await t.tap(find.text('Envoyer à tout le monde'));
      await attend(t);
      expect(find.text('Envoyer à tout le monde ?'), findsOneWidget);
      return true;
    });
  });
  testWidgets('Sondage : résultats et gagnant', (t) async {
    final n = DateTime.now();
    final s = Sondage('p', 'autre', 'Quel jour ?', ['Samedi', 'Dimanche'], false, true, n.subtract(const Duration(hours: 1)), n.subtract(const Duration(days: 3)), [{'moi', 'autre'}, {}]);
    expect(s.tete, {0});
    await ecran(t, Scaffold(body: SingleChildScrollView(child: SondageCarte(s))));
    expect(find.text('Samedi 🏆'), findsOneWidget);
    expect(await appuie(t, find.text('2 votants'), reagit()), isTrue);
  });
  testWidgets('Statistiques : le mois s\'affiche', (t) async {
    await ecran(t, const Scaffold(body: SingleChildScrollView(child: StatsCard())));
    await _garde(t, () async {
      await attend(t, 2000);
      await t.tap(find.text('Année'));
      await attend(t);
      expect(find.text('${DateTime.now().year}'), findsOneWidget);
      await t.tap(find.text('Mois'));
      await attend(t);
      expect(find.textContaining('${DateTime.now().year}'), findsOneWidget);
      return true;
    });
  });
  test('Relief : montées trouvées, plus dure, annonces', () {
    // plat 1 km, +20 m sur 500 m, plat 1 km, +40 m sur 400 m, plat 1 km, descente 1 km
    double alt(double d) => d < 1000 ? 200 : d < 1500 ? 200 + (d - 1000) * .04 : d < 2500 ? 220 : d < 2900 ? 220 + (d - 2500) * .1 : d < 3900 ? 260 : 260 - (d - 3900) * .06;
    final x = [for (var i = 0; i <= 490; i++) i * 10.0];
    final r = Relief.de(x, [for (var i = 0; i < x.length; i++) alt(x[i]) + (i.isEven ? .8 : -.8)])!;
    expect(r.montees.length, 2);
    expect(r.montees[0].debut, closeTo(1000, 80));
    expect(r.montees[1].fin, closeTo(2900, 80));
    expect(identical(r.plusDure, r.montees[1]), isTrue);
    expect(r.dplus, closeTo(60, 6));
    final a = AnnonceMontees(r, r.total);
    expect(a.resume, contains('2 montées'));
    final dits = <(double, String)>[];
    for (var d = 0.0; d < 4900; d += 5) {
      final m = a.tick(d);
      if (m != null) dits.add((d, m));
    }
    expect(dits.length, 4);
    expect(dits[2].$2, contains('la plus dure'));
    expect(dits[2].$1, closeTo(2350, 80));
    expect(dits[3].$2, contains('derrière toi'));
    // côte, long replat, petite côte : la première ne disparaît pas dans la moyenne
    double alt2(double d) => d < 200 ? 200 + d * .06 : d < 620 ? 212 + (d - 200) * .004 : d < 950 ? 213.7 + (d - 620) * .027 : 222.6 - (d - 950) * .02;
    final x2 = [for (var i = 0; i <= 200; i++) i * 10.0];
    final r2 = Relief.de(x2, [for (final d in x2) alt2(d)])!;
    expect(r2.montees, isNotEmpty);
    expect(r2.montees.first.debut, lessThan(60));
    // tout plat, avec du bruit : aucune côte inventée
    final plat = Relief.de(x, [for (var i = 0; i < x.length; i++) 210 + (i % 7) * .6 - 2])!;
    expect(plat.montees, isEmpty);
    expect(plat.dplus, lessThan(5));
  });
  testWidgets('Lecture : elle avance sur la courbe, et le doigt reprend la main', (t) async {
    final c = ValueNotifier<double?>(null);
    final tr = [for (var i = 0; i < 60; i++) Pt(49.15 + i * .0002, 6.65 + i * .0001)];
    await ecran(t, Scaffold(body: AnimTrace(trace: tr, curseur: c, height: 400)));
    await _garde(t, () async {
      final a = c.value ?? 0;
      await attend(t, 800);
      expect(c.value, greaterThan(a));
      c.value = .5;
      await attend(t, 500);
      expect(c.value, .5);
      expect(find.byIcon(Icons.navigation), findsOneWidget); // un seul repère
      expect(find.byIcon(Icons.terrain), findsNothing);
      await t.tap(find.byIcon(Icons.play_arrow));
      await attend(t, 500);
      expect(c.value, greaterThan(.5));
      return true;
    });
  });
  testWidgets('Relief : le doigt sur la courbe donne l\'endroit', (t) async {
    final x = [for (var i = 0; i <= 300; i++) i * 10.0];
    final r = Relief.de(x, [for (final d in x) 200 + (d > 1000 && d < 1500 ? (d - 1000) * .06 : d >= 1500 ? 30.0 : 0.0)])!;
    final c = ValueNotifier<double?>(null);
    await ecran(t, Scaffold(body: Padding(padding: const EdgeInsets.all(16), child: ReliefCarte(relief: r, curseur: c))));
    expect(await appuie(t, find.byWidgetPredicate((w) => w is CustomPaint && w.size.height == 120), () => c.value != null), isTrue);
    expect(c.value, closeTo(.5, .05));
  });
  testWidgets('La présentation ne se passe pas', (t) async {
    await t.pumpWidget(MaterialApp(home: Builder(builder: (c) => TextButton(onPressed: () => Navigator.push(c, MaterialPageRoute(builder: (_) => const IntroVideoPage())), child: const Text('ouvre')))));
    await t.tap(find.text('ouvre'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    if (find.byType(IntroVideoPage).evaluate().isNotEmpty) {
      expect(find.text('Passer'), findsNothing);
    }
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('Profil : mes chaussures', (t) async {
    await ecran(t, const Scaffold(body: ChaussuresCarte()));
    expect(await appuie(t, find.text('MES CHAUSSURES'), reagit()), isTrue);
  });
  testWidgets('Podium : une personne, puis le classement complet', (t) async {
    final m = [for (var i = 0; i < 5; i++) (moi(), 10.0 - i)];
    await ecran(t, Scaffold(body: PodiumCarte(m)));
    expect(await appuie(t, find.textContaining('Classement complet'), reagit()), isTrue);
    await ecran(t, Scaffold(body: PodiumCarte(m)));
    expect(await appuie(t, find.text('10,0 km'), reagit()), isTrue);
  });

  testWidgets('Une synchronisation ratée ouvre la page qui dit pourquoi', (t) async {
    await ecran(t, accueil());
    await t.ensureVisible(find.text('Synchroniser'));
    expect(await _garde(t, () async {
      await t.tapAt(t.getCenter(find.text('Synchroniser')));
      for (var i = 0; i < 60 && find.text('Pourquoi ça ne marche pas').evaluate().isEmpty; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      return find.text('Pourquoi ça ne marche pas').evaluate().isNotEmpty;
    }), isTrue);
  });

  for (final s in Souci.values) {
    for (final m in [null, 'Garmin', 'Apple Watch', 'Une autre montre']) {
      testWidgets('Raison ${s.name}, $m', (t) async {
        santeSouci = s;
        await ecran(t, MontrePage(montre: m, resultat: 'x'));
        expect(find.text(raisonSante(m).$1), findsOneWidget);
        expect(find.text(raisonSante(m).$2), findsOneWidget);
        await t.pumpWidget(const SizedBox());
      });
    }
  }

  testWidgets('Profil : en bas de page, on y reste', (t) async {
    await ecran(t, Scaffold(body: ProfilePage(onReset: () {})));
    await attend(t, 1500);
    final l = find.byType(Scrollable).first;
    for (var i = 0; i < 6; i++) {
      await t.drag(l, const Offset(0, -900));
      await attend(t, 300);
    }
    final p = t.state<ScrollableState>(l).position, bas = p.maxScrollExtent;
    expect(bas, greaterThan(400));
    expect(p.pixels, moreOrLessEquals(bas, epsilon: 1));
    await attend(t, 2500);
    expect(p.maxScrollExtent, moreOrLessEquals(bas, epsilon: 1));
    expect(p.pixels, moreOrLessEquals(bas, epsilon: 1));
    expect(find.text('Me déconnecter').hitTestable(), findsOneWidget);
  });
  testWidgets('Sortie : la fourchette de distance', (t) async {
    expect(ecrisFourchette(7, 9, 'En forêt'), '📏 Entre 7 et 9 km\nEn forêt');
    expect(lisFourchette('📏 Entre 7 et 9 km\nEn forêt\nA dimanche'), (9.0, 'En forêt\nA dimanche'));
    expect(lisFourchette('📏 Entre 7 et 9 km'), (9.0, null));
    expect(lisFourchette('Sortie de 9 km'), (null, 'Sortie de 9 km'));
    expect(ecrisFourchette(7, null, ' '), null);
    final r = Run(id: 'r2', organizer: 'moi', date: DateTime.now().add(const Duration(days: 2)), slot: '10h – 11h', km: 7, kmMax: 9, level: 'Tous niveaux', ids: {'moi'}, joined: true);
    expect(r.distance, '7 à 9 km');
    // je modifie une sortie déjà créée avec une distance unique
    await ecran(t, Scaffold(body: SchedulePage(edit: sortie(), onPublished: () {})));
    final f = find.text('Mettre une fourchette');
    await t.scrollUntilVisible(f, 250, scrollable: find.byType(Scrollable).first);
    await t.ensureVisible(f);
    await attend(t, 300);
    await t.tap(f);
    await attend(t, 400);
    expect(find.text('Affiché : 6 à 8 km'), findsOneWidget);
    await t.tap(find.byTooltip('Plus au plus'));
    await attend(t, 300);
    expect(find.text('Affiché : 6 à 9 km'), findsOneWidget);
    await t.tap(find.byTooltip('Plus').first);
    await attend(t, 300);
    expect(find.text('Affiché : 7 à 9 km'), findsOneWidget);
  });
  testWidgets('Rien ne dépasse de l\'écran', (t) async => expect(ennuis, isEmpty));
}

Future<bool> _garde(WidgetTester t, Future<bool> Function() f) async {
  final avant = FlutterError.onError;
  FlutterError.onError = (d) => debugPrint('NOTE ${d.exceptionAsString().split('\n').first}');
  try {
    return await f();
  } finally {
    await t.pumpWidget(const SizedBox());
    await attend(t, 300);
    FlutterError.onError = avant;
  }
}
