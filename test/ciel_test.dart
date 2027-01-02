// Dessine le fond « Météo en live » pour chaque météo, jour et nuit, et garde les images pour contrôle.
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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
    final j = DateTime(2027, 1, 15);
    expect(Defi(0, j).avancee, 0);
    expect(Defi(0, j).prochaine!.$1, 'Metz');
    final d = Defi(150, j);
    expect((d.but.$1, d.passees, d.prochaine!.$1), ('Paris', 2, 'Reims'));
    expect(d.avancee, inInclusiveRange(.3, .6));
    expect(Defi(370, j).but.$1, 'la mer à Deauville');
    expect(Defi(9999, j).part, 1);
    expect(Defi(9999, j).prochaine, isNull);
    for (var m = 1; m <= 12; m++) {
      expect(Defi(100, DateTime(2027, m)).avancee, inInclusiveRange(0, 1));
    }
  });

  testWidgets('Bilan du mois et défi du village', (t) async {
    await t.binding.setSurfaceSize(const Size(390, 1100));
    await setTheme(0);
    me = Profile(id: 'moi', prenom: 'Essai', nom: 'Test', age: 36, niveau: 'Débutant');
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
    await t.pumpWidget(appli(Scaffold(body: Padding(padding: const EdgeInsets.all(16), child: DefiCarte([(me!, 150.0)])))));
    await attend(t, 1300);
    expect(find.textContaining('jusqu'), findsWidgets);
    await t.tap(find.byType(DefiCarte));
    await attend(t, 3500);
    expect(find.text('Défi du village'), findsOneWidget);
    await photo(t, k, 'defi');
    await t.pumpWidget(const SizedBox());
    await attend(t, 300);
    FlutterError.onError = avant;
    t.takeException();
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

  test('Jour, nuit et saisons', () {
    expect(ilFaitJour(DateTime(2027, 1, 1, 15)), isTrue);
    expect(ilFaitJour(DateTime(2027, 1, 1, 17, 30)), isFalse);
    expect(ilFaitJour(DateTime(2027, 7, 1, 21)), isTrue);
    expect([for (final m in [1, 4, 7, 10, 12]) saisonDe(DateTime(2027, m, 5))], [0, 1, 2, 3, 0]);
  });
}
