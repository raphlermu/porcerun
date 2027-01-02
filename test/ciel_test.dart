// Dessine le fond « Météo en live » pour chaque météo, jour et nuit, et garde les images pour contrôle.
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart' show timeDilation;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;
import 'package:runapp/bilan.dart';
import 'package:runapp/ciel.dart';
import 'package:runapp/defi.dart';
import 'package:runapp/data.dart';
import 'package:runapp/social.dart';
import 'package:runapp/fete.dart';
import 'package:runapp/look.dart';
import 'package:runapp/main.dart';
import 'package:runapp/securite.dart';
import 'package:runapp/prefs.dart';
import 'package:runapp/robot.dart';

void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();
  // une vraie police, pour lire les photos de contrôle
  setUpAll(() async {
    final f = File('/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf');
    if (f.existsSync()) await (FontLoader('Roboto')..addFont(f.readAsBytes().then((b) => ByteData.sublistView(b)))).load();
  });
  SharedPreferences.setMockInitialValues({});

  Future<void> photo(WidgetTester t, GlobalKey k, String nom) async {
    final b = k.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final i = await b.toImage(pixelRatio: 1.5);
    final d = await i.toByteData(format: ui.ImageByteFormat.png);
    Directory('captures').createSync();
    File('captures/$nom.png').writeAsBytesSync(d!.buffer.asUint8List());
  }

  Future<void> attend(WidgetTester t, int ms) async {
    for (var i = 0; i < ms ~/ 50; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  testWidgets('Fond météo : toutes les météos se dessinent', (t) async {
    await t.binding.setSurfaceSize(const Size(390, 844));
    themeIdx.value = 1;
    final k = GlobalKey();
    for (final te in Temps.values) {
      for (final jour in [true, false]) {
        cielEssai = (te, jour);
        majCiel();
        await t.pumpWidget(MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildTheme(jour ? Brightness.light : Brightness.dark),
          home: RepaintBoundary(
            key: k,
            child: Stack(children: [
              const Positioned.fill(child: CielFond()),
              Positioned.fill(
                child: Scaffold(
                  body: ListView(padding: const EdgeInsets.fromLTRB(20, 150, 20, 20), children: [
                    for (var i = 0; i < 2; i++) const Padding(padding: EdgeInsets.only(bottom: 26), child: Glass(child: SizedBox(height: 70, width: 300))),
                  ]),
                ),
              ),
            ]),
          ),
        ));
        await attend(t, te == Temps.neige ? 4000 : 2600);
        expect(t.takeException(), isNull);
        await photo(t, k, '${te.name}-${jour ? 'jour' : 'nuit'}');
      }
    }
    cielEssai = null;
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('Page d\'une sortie, de nuit sous la pluie', (t) async {
    final b = t.binding;
    b.defaultBinaryMessenger.allMessagesHandler = (canal, h, m) {
      if (h != null) return h(m);
      if (canal.startsWith('flutter/')) return b.defaultBinaryMessenger.delegate.send(canal, m);
      return Future.value(const StandardMethodCodec().encodeSuccessEnvelope(null));
    };
    await Supabase.initialize(url: 'http://localhost:1', anonKey: 'essai');
    me = Profile(id: 'moi', prenom: 'Essai', nom: 'Test', age: 36, niveau: 'Débutant');
    people = {'moi': me!, 'a': Profile(id: 'a', prenom: 'Un', nom: 'Autre', age: 40, niveau: 'Rapide'), 'b': Profile(id: 'b', prenom: 'Une', nom: 'Troisième', age: 40, niveau: 'Régulier')};
    await b.setSurfaceSize(const Size(390, 1500));
    await setTheme(1);
    cielEssai = (Temps.nuages, true);
    cielVoile.value = true;
    majCiel();
    final k = GlobalKey(), avant = FlutterError.onError;
    FlutterError.onError = (d) => debugPrint('NOTE ${d.exceptionAsString().split('\n').first}');
    await t.pumpWidget(RepaintBoundary(
      key: k,
      child: MaterialApp(
        theme: buildTheme(Brightness.light),
        builder: (c, w) => Stack(children: [const Positioned.fill(child: StripesBackdrop()), Positioned.fill(child: w!)]),
        home: RunDetail(run: Run(id: 'r1', organizer: 'moi', date: DateTime.now().add(const Duration(days: 2)), slot: '9h30 – 11h', km: 7, kmMax: 9, level: 'Tous niveaux', description: 'Je vous propose une sortie tranquille, entre 7 et 9 km.\nOn fera peut-être pas mal de chemins de forêt : prévoyez des baskets qui accrochent.\nÀ dimanche !', ids: {'moi', 'a', 'b'}, joined: true)),
      ),
    ));
    await attend(t, 2500);
    expect(find.textContaining('(toi)'), findsOneWidget);
    await photo(t, k, 'sortie');
    await t.pumpWidget(const SizedBox());
    await attend(t, 300);
    FlutterError.onError = avant;
    t.takeException();
    cielEssai = null;
    cielVoile.value = false;
  });

  test('Défi du village : où on en est', () {
    expect(Defi(0).avancee, 0);
    expect(Defi(0).prochaine!.nom, 'Metz');
    final d = Defi(150);
    expect((d.but.nom, d.passees, d.prochaine!.nom), ('Paris', 2, 'Reims'));
    expect(d.avancee, inInclusiveRange(.3, .6));
    // après Paris, le Tour continue sans remise à zéro
    expect((Defi(370).but.nom, Defi(370).numero, Defi(370).prochaine!.nom), ('Nantes', 2, 'Lille'));
    expect(Defi(370).etapes.map((e) => e.nom), ['Lille', 'Rouen', 'Rennes', 'Nantes']);
    expect((Defi(9999).part, Defi(9999).fini, Defi(9999).prochaine), (1, true, null));
    expect(Defi(1800).avance(DateTime(2027, 7, 2, 12)).abs(), lessThan(15));
    for (var i = 1; i < kTour.length; i++) {
      expect(kTour[i].km, greaterThan(kTour[i - 1].km));
    }
    expect({for (final e in kTour) e.emoji}.length, kTour.length);
    for (final e in kTour) {
      expect(arriveeBadgeDefi(badgeVille(e)), isNot((Offset.zero, 0.0, 1.0)), reason: 'animation de ${e.nom}');
    }
    expect({for (final e in kTour) arriveeBadgeDefi(badgeVille(e))}.length, kTour.length);
  });

  test('Trophées : qui a couru l\u2019étape, avec les coureurs sans l\u2019appli', () {
    people = {'moi': Profile(id: 'moi', prenom: 'Essai', nom: 'Test', age: 36, niveau: 'Débutant'), 'a': Profile(id: 'a', prenom: 'Un', nom: 'Autre', age: 40, niveau: 'Rapide')};
    final rows = [
      {'user_id': 'moi', 'km': 20, 'created_at': '2027-01-02T09:00:00Z'},
      {'user_id': 'a', 'km': 30, 'created_at': '2027-01-04T09:00:00Z'},
      {'user_id': 'moi', 'km': 50, 'created_at': '2026-12-30T09:00:00Z'}, // avant le départ
      {'user_id': 'moi', 'km': 9, 'sport': 'marche', 'created_at': '2027-01-02T15:00:00Z'},
      {'user_id': 'parti', 'km': 9, 'created_at': '2027-01-02T15:00:00Z'},
      {'user_id': 'a', 'km': 9, 'private': true, 'created_at': '2027-01-02T15:00:00Z'},
    ];
    final j = DateTime(2027, 1, 3, 12);
    final i = DefiInfo.de(rows, [Ajout(id: '1', prenom: 'Julie ', km: 10, le: j), Ajout(id: '2', prenom: 'julie', km: 5, le: j), Ajout(id: '3', prenom: 'Moi aussi', km: 2, le: j, userId: 'moi')]);
    expect(i.total, 67);
    expect(i.coureurs.length, 3);
    final t = i.trophees.single;
    expect(t.etape.nom, 'Metz');
    expect({for (final c in t.coureurs) c.nom: c.km}, {'Essai': 22, 'Julie': 15, 'Un': 5});
    expect(t.coureurs.fold(0.0, (s, c) => s + c.km), 42);
    expect(t.ouvreur.nom, 'Un');
    final b = {for (final x in defiBadges(i, 'a', rows)) x.$2.split('\n').first: x.$3};
    expect((b['Étape Metz'], b['Ouvreur de ville'], b['Étape Verdun'], b['Grand voyageur']), (true, true, false, false));
    // une seule sortie peut ouvrir deux villes
    expect(DefiInfo.de([{'user_id': 'moi', 'km': 110, 'created_at': '2027-02-01T09:00:00Z'}], const []).trophees.length, 2);
    expect(DefiInfo.de([for (var k = 0; k < 40; k++) {'user_id': 'moi', 'km': 100, 'created_at': DateTime.utc(2027, 2, 1 + k).toIso8601String()}], const []).trophees.length, kTour.length);
    expect((litKm('10,5'), litKm('10.5'), litKm('0'), litKm('-3'), litKm('abc'), litKm('NaN')), (10.5, 10.5, null, null, null, null));
  });

  testWidgets('Bilan du mois et défi du village', (t) async {
    await t.binding.setSurfaceSize(const Size(390, 1100));
    await setTheme(0);
    me = Profile(id: 'moi', prenom: 'Essai', nom: 'Test', age: 36, niveau: 'Débutant', admin: true);
    people = {'moi': me!};
    final trace = [for (var i = 0; i < 200; i++) [49.157 + .012 * math.sin(i / 32) + .003 * math.sin(i / 9), 6.657 + .02 * math.cos(i / 32)]];
    final b = Bilan.de([
      {'user_id': 'moi', 'km': 9.4, 'seconds': 3600, 'elev': 80, 'created_at': '2026-12-05T10:00:00Z', 'trace': trace},
      {'user_id': 'moi', 'km': 6.1, 'seconds': 2400, 'elev': 45, 'created_at': '2026-12-12T10:00:00Z'},
      {'user_id': 'moi', 'km': 4.0, 'seconds': 2400, 'sport': 'marche', 'created_at': '2026-12-20T10:00:00Z'},
    ]);
    expect((b.sorties, b.km, b.deniv), (2, 15.5, 125));
    expect(b.trace.length, lessThan(200)); // départ et arrivée retirés
    final k = GlobalKey();
    Widget appli(Widget w) => RepaintBoundary(key: k, child: MaterialApp(theme: buildTheme(Brightness.light), builder: (c, x) => Stack(children: [const Positioned.fill(child: StripesBackdrop()), Positioned.fill(child: x!)]), home: w));
    await t.pumpWidget(appli(BilanPage(mois: DateTime(2026, 12), charge: (_) async => b)));
    await attend(t, 800);
    expect(t.takeException(), isNull);
    expect(find.text('15,5 km'), findsOneWidget);
    await photo(t, k, 'bilan');
    await t.tap(find.text('Montrer mon tracé'));
    await attend(t, 300);
    await t.tap(find.byTooltip('Mois précédent'));
    await attend(t, 300);
    expect(find.text('Novembre 2026'), findsWidgets);
    final avant = FlutterError.onError;
    FlutterError.onError = (d) => debugPrint('NOTE ${d.exceptionAsString().split('\n').first}');
    await t.pumpWidget(appli(Scaffold(body: Padding(padding: const EdgeInsets.all(16), child: DefiCarte(DefiInfo.de([{'user_id': 'moi', 'km': 60, 'created_at': '2027-01-02T09:00:00Z'}], const []))))));
    await attend(t, 1300);
    expect(find.textContaining('jusqu'), findsWidgets);
    await t.tap(find.byType(DefiCarte));
    await attend(t, 3500);
    expect(find.text('Metz est à nous !'), findsOneWidget);
    await photo(t, k, 'trophee');
    await t.tap(find.text('Bravo à tous !'));
    await attend(t, 2500);
    expect(find.text('Défi du village'), findsOneWidget);
    await photo(t, k, 'defi');
    await t.pumpWidget(const SizedBox());
    await attend(t, 300);
    FlutterError.onError = avant;
    t.takeException();
  });

  testWidgets('Règlement, signaler et bloquer', (t) async {
    await t.binding.setSurfaceSize(const Size(390, 2300));
    me = Profile(id: 'moi', prenom: 'Essai', nom: 'Test', age: 36, niveau: 'Débutant');
    people = {'moi': me!, 'a': Profile(id: 'a', prenom: 'Un', nom: 'Autre', age: 40, niveau: 'Rapide')};
    final k = GlobalKey();
    Widget appli(Widget w) => RepaintBoundary(key: k, child: MaterialApp(theme: buildTheme(Brightness.light), home: w));
    await t.pumpWidget(appli(const ReglementPage()));
    await attend(t, 500);
    expect(t.takeException(), isNull);
    await photo(t, k, 'reglement');
    await t.pumpWidget(appli(Scaffold(appBar: AppBar(actions: const [MenuMembre(userId: 'moi', genre: 'membre')]))));
    await attend(t, 300);
    expect(find.byIcon(Icons.more_vert), findsNothing); // rien sur soi-même
    await t.pumpWidget(appli(Scaffold(appBar: AppBar(actions: const [MenuMembre(userId: 'a', genre: 'membre')]))));
    await attend(t, 300);
    await t.tap(find.byIcon(Icons.more_vert));
    await attend(t, 600);
    expect(find.text('Bloquer Un'), findsOneWidget);
    await t.tap(find.text('Signaler'));
    await attend(t, 600);
    expect(find.text('Insultes ou harcèlement'), findsOneWidget);
    expect(alea(), isNot(alea()));
    await t.pumpWidget(const SizedBox());
    await attend(t, 300);
  });

  testWidgets('Choix du thème : essayer, puis garder', (t) async {
    await t.binding.setSurfaceSize(const Size(390, 844));
    final k = GlobalKey();
    await setTheme(0);
    await t.pumpWidget(RepaintBoundary(
      key: k,
      child: MaterialApp(
        theme: buildTheme(Brightness.light),
        builder: (c, w) => Stack(children: [const Positioned.fill(child: StripesBackdrop()), Positioned.fill(child: w!)]),
        home: Builder(builder: (c) => Scaffold(body: Center(child: TextButton(onPressed: () => ouvreChoixTheme(c, propose: true), child: const Text('ouvre'))))),
      ),
    ));
    await t.tap(find.text('ouvre'));
    await attend(t, 1500);
    expect(themeIdx.value, 1);
    await t.tap(find.text('Pluie'));
    await attend(t, 200);
    await t.tap(find.text('Nuit'));
    await attend(t, 200);
    expect(ciel.value, (Temps.pluie, false));
    await t.tap(find.text('Jour'));
    await attend(t, 1500);
    await photo(t, k, 'choix');
    await t.tap(find.text('Standard'));
    await attend(t, 500);
    expect(themeIdx.value, 0);
    await t.tap(find.text('Météo en live'));
    await attend(t, 500);
    await t.tap(find.text('Garder Météo en live'));
    await attend(t, 800);
    expect(themeIdx.value, 1);
    expect(cielEssai, isNull);
    // fermé sans choisir : on retrouve le thème d'avant
    await setTheme(0);
    await t.tap(find.text('ouvre'));
    await attend(t, 1200);
    await t.pageBack();
    await attend(t, 800);
    expect(themeIdx.value, 0);
    // l'explosion des boutons
    dernierAppui = const Offset(290, 420);
    explose(t.element(find.text('ouvre')));
    await attend(t, 400);
    await photo(t, k, 'explosion');
    await attend(t, 2600);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
  });

  test('Robot : maillots et accessoires', () {
    expect([for (final k in [0.0, 24.9, 25.0, 99.0, 500.0, 900.0]) niveauMaillot(k)], [0, 0, 1, 2, 6, 6]);
    Map<String, dynamic> s(DateTime fin, double km, {int min = 40, String? source, String? sport}) => {'created_at': fin.toUtc().toIso8601String(), 'km': km, 'seconds': min * 60, 'source': source, 'sport': sport};
    expect(accessoiresGagnes([s(DateTime(2026, 12, 20, 12, 30), 12)]), isEmpty); // avant 2027
    expect(accessoiresGagnes([s(DateTime(2027, 1, 2, 10, 30), 5)]), {'chaussures'});
    expect(accessoiresGagnes([s(DateTime(2027, 1, 2, 19), 10.2)]), {'chaussures', 'lampe', 'medaille'});
    expect(accessoiresGagnes([s(DateTime(2027, 1, 2, 12, 20), 4, source: 'sante')]), {'chaussures', 'lunettes', 'montre'});
    expect(accessoiresGagnes([for (final j in [5, 12, 19, 26]) s(DateTime(2027, 1, j, 10, 30), 4)]), {'chaussures', 'bandeau', 'cape'});
    expect(accessoiresGagnes([for (final j in [5, 12, 26, 30]) s(DateTime(2027, 1, j, 10, 30), 4)]), {'chaussures', 'bandeau'});
    expect(accessoiresGagnes([s(DateTime(2027, 1, 2, 10, 30), 5, sport: 'marche')]), isEmpty);
    expect(kmAnnee([s(DateTime(2027, 1, 2), 5), s(DateTime(2026, 5, 2), 50), s(DateTime(2027, 2, 2), 7, sport: 'marche')], DateTime(2027, 3)), 5);
  });

  testWidgets('Robot : il éclaire, ouvre la page, revient, et se coupe', (t) async {
    await t.binding.setSurfaceSize(const Size(390, 844));
    SharedPreferences.setMockInitialValues({'robotKm': 210.0, 'robotGagnes': ['chaussures', 'bandeau', 'lampe', 'montre'], 'robotGenre': 'H', 'robotConnu': true});
    await setTheme(1);
    cielEssai = (Temps.nuages, false);
    nuitEssai = true;
    majCiel();
    final k = GlobalKey(), erreurs = <String>[], avant = FlutterError.onError;
    FlutterError.onError = (d) => erreurs.add(d.exceptionAsString().split('\n').first);
    Widget carte(String n) => Builder(
          builder: (c) => Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Bounce(onTap: () => Navigator.push(c, MaterialPageRoute(builder: (_) => Scaffold(appBar: AppBar(title: Text('Page $n')), body: ListView(padding: const EdgeInsets.all(16), children: [for (var i = 0; i < 4; i++) const Padding(padding: EdgeInsets.only(bottom: 14), child: Glass(child: SizedBox(height: 70, width: 300)))])))), child: Glass(child: SizedBox(height: 90, width: 340, child: Text(n, style: const TextStyle(fontSize: 20))))),
          ),
        );
    await t.pumpWidget(RepaintBoundary(
      key: k,
      child: MaterialApp(
        theme: buildTheme(Brightness.dark),
        navigatorObservers: [cielPages],
        builder: (c, w) => Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (e) {
            dernierAppui = e.position;
            noteAppui(c, e.position);
          },
          child: Stack(children: [const Positioned.fill(child: StripesBackdrop()), Positioned.fill(child: w!)]),
        ),
        home: Scaffold(
          body: Stack(children: [
            SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 70, 16, 20),
                child: Column(children: [
                  const Glass(child: Stack(clipBehavior: Clip.none, children: [SizedBox(height: 130, width: 340, child: Text('MA SEMAINE')), Positioned(top: -26, right: -10, child: AncreRobot())])),
                  const SizedBox(height: 14),
                  for (final n in ['Défi', 'Podium', 'Sortie', 'Radio', 'Outils', 'Météo', 'Fin', 'Encore']) carte(n),
                ]),
              ),
            ),
            const Positioned.fill(child: RobotFlottant()),
          ]),
        ),
      ),
    ));
    for (var i = 0; i < 200 && plancheRobot.value == null; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(plancheRobot.value, isNotNull);
    await attend(t, 1500);
    await photo(t, k, 'robot-1-accueil');
    // au ralenti, pour photographier la lumière
    Future<void> jusqua(bool Function(double) ok) async {
      for (var i = 0; i < 600 && !(avanceLampe != null && ok(avanceLampe!)); i++) {
        await t.pump(const Duration(milliseconds: 16));
      }
      expect(avanceLampe, isNotNull, reason: 'la transition de la lampe ne joue pas');
    }

    timeDilation = 12;
    await t.tap(find.text('Podium'));
    await jusqua((v) => v > .46);
    await photo(t, k, 'robot-2-eclaire');
    await jusqua((v) => v > .78);
    await photo(t, k, 'robot-3-ouvre');
    timeDilation = 1;
    await attend(t, 2500);
    expect(find.text('Page Podium'), findsOneWidget);
    timeDilation = 12;
    await t.pageBack();
    await jusqua((v) => v < .55);
    await photo(t, k, 'robot-4-retour');
    await jusqua((v) => v < .38);
    await photo(t, k, 'robot-5-retour');
    timeDilation = 1;
    await attend(t, 2500);
    expect(find.text('Page Podium'), findsNothing);
    await t.drag(find.text('Radio'), const Offset(0, -260));
    await attend(t, 900);
    await photo(t, k, 'robot-6-descend');
    // coupé dans les réglages : la page s'ouvre quand même
    Prefs.lampe.value = false;
    await t.tap(find.text('Radio'));
    await attend(t, 800);
    expect(find.text('Page Radio'), findsOneWidget);
    await t.pageBack();
    await attend(t, 800);
    Prefs.lampe.value = true;
    await t.pumpWidget(RepaintBoundary(
      key: k,
      child: MaterialApp(theme: buildTheme(Brightness.dark), builder: (c, w) => Stack(children: [const Positioned.fill(child: StripesBackdrop()), Positioned.fill(child: w!)]), home: const RobotPage()),
    ));
    await attend(t, 2500);
    await photo(t, k, 'robot-7-page');
    await t.pumpWidget(const SizedBox());
    await attend(t, 300);
    FlutterError.onError = avant;
    debugPrint('NOTE robot : $erreurs');
    expect(erreurs, isEmpty);
    nuitEssai = null;
    cielEssai = null;
  });

  test('Jour, nuit et saisons', () {
    expect(ilFaitJour(DateTime(2027, 1, 1, 15)), isTrue);
    expect(ilFaitJour(DateTime(2027, 1, 1, 17, 30)), isFalse);
    expect(ilFaitJour(DateTime(2027, 7, 1, 21)), isTrue);
    expect([for (final m in [1, 4, 7, 10, 12]) saisonDe(DateTime(2027, m, 5))], [0, 1, 2, 3, 0]);
  });
}
