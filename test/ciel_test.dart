// Dessine le fond « Météo en live » pour chaque météo, jour et nuit, et garde les images pour contrôle.
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:runapp/ciel.dart';
import 'package:runapp/fete.dart';
import 'package:runapp/look.dart';
import 'package:runapp/main.dart';

void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();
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
