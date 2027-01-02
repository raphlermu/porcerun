import 'dart:async';
import 'dart:typed_data';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show FileOptions;
import 'dart:ui' as ui;
import 'dart:math' as math;
import 'package:flutter/foundation.dart' show defaultTargetPlatform, TargetPlatform;
import 'package:flutter/cupertino.dart' show CupertinoDatePicker, CupertinoDatePickerMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MethodChannel, SystemUiOverlayStyle;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'weather.dart';
import 'meteo.dart';
import 'social.dart';
import 'data.dart';
import 'update.dart';
import 'push.dart';
import 'map.dart';
import 'relief.dart';
import 'extras.dart';
import 'look.dart';
import 'sante.dart';
import 'montre.dart';
import 'watch.dart';
import 'tour.dart';
import 'intro.dart';
import 'posts.dart';
import 'vocal.dart';
import 'past_runs.dart';
import 'boucles.dart';
import 'splash.dart';
import 'village.dart';
import 'glucose.dart';
import 'places.dart';
import 'nav.dart';
import 'parcours.dart';
import 'prefs.dart';
import 'privacy.dart';
import 'securite.dart';
import 'radio.dart';
import 'alerts.dart';
import 'shoes.dart';
import 'badges.dart';
import 'coach.dart';
import 'cockpit.dart';
import 'coach_live.dart';
import 'coach_plan.dart' show Seance;
import 'guard.dart';
import 'ciel.dart';
import 'fete.dart';
import 'sondages.dart';
import 'package:url_launcher/url_launcher.dart';
import 'gpx.dart';
import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:geolocator/geolocator.dart';
import 'robot.dart';

const kAsphalt = Color(0xFF2A2D32);
const kCream = Color(0xFFF2F2F0);
const kLight = Color(0xFFFFF3C4);
const kMap = Color(0xFFEDE8D8);
const kMuted = Color(0xFF70777F);

bool isDark(BuildContext c) => Theme.of(c).brightness == Brightness.dark;
Color cardColor(BuildContext c) => isDark(c) ? (Prefs.nouvelleVue.value ? const Color(0xF01A202C) : const Color(0xE61E2126)) : const Color(0xF2FFFFFF);
Color cardBorder(BuildContext c) => isDark(c) ? const Color(0x22FFFFFF) : const Color(0xB3FFFFFF);

ThemeData buildTheme(Brightness b) {
  final dark = b == Brightness.dark;
  final ink = dark ? const Color(0xFFF2F2F4) : kAsphalt;
  final field = dark ? const Color(0xFF26292F) : const Color(0xF7FFFFFF);
  return ThemeData(
    useMaterial3: true,
    brightness: b,
    filledButtonTheme: FilledButtonThemeData(
      style: ButtonStyle(
        elevation: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.pressed) ? 1 : 8),
        shadowColor: const WidgetStatePropertyAll(Color(0x80C99A00)),
        overlayColor: const WidgetStatePropertyAll(Color(0x33FFFFFF)),
        animationDuration: const Duration(milliseconds: 160),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: field,
      labelStyle: TextStyle(color: dark ? const Color(0xFFB4B7BD) : const Color(0xFF55585E), fontSize: 15),
      floatingLabelStyle: TextStyle(color: dark ? kYellow : kOrange, fontWeight: FontWeight.w700),
      hintStyle: const TextStyle(color: kMuted),
    ),
    textTheme: TextTheme(bodyMedium: TextStyle(fontSize: 15, color: ink), bodySmall: TextStyle(fontSize: 13, color: ink), bodyLarge: TextStyle(color: ink), titleMedium: TextStyle(color: ink)),
    pageTransitionsTheme: const PageTransitionsTheme(builders: {TargetPlatform.android: LampeTransition(), TargetPlatform.iOS: LampeTransition()}),
    // jamais de bloc noir à angles droits : même verre arrondi que les cartes
    listTileTheme: ListTileThemeData(
      tileColor: dark ? (themeIdx.value == 1 ? const Color(0xC22A3646) : Prefs.nouvelleVue.value ? const Color(0xE6222A38) : const Color(0xE61E2126)) : const Color(0xF2FFFFFF),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      textColor: ink,
      iconColor: ink,
    ),
    // liens posés sur le décor « Météo en live » : un fond, pour toujours les lire
    textButtonTheme: TextButtonThemeData(
      style: themeIdx.value != 1
          ? null
          : TextButton.styleFrom(
              backgroundColor: dark ? const Color(0xD92A3444) : const Color(0xEBFFFFFF),
              foregroundColor: dark ? const Color(0xFFFF9A6E) : const Color(0xFFC23F0B),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
            ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        backgroundColor: dark ? const Color(0xD92A3444) : const Color(0xF2FFFFFF),
        foregroundColor: dark ? const Color(0xFFFF9A6E) : const Color(0xFFC23F0B),
        side: BorderSide(color: dark ? const Color(0x24FFFFFF) : const Color(0x14000000)),
      ),
    ),
    chipTheme: ChipThemeData(backgroundColor: dark ? const Color(0xD92A3444) : null, side: dark ? const BorderSide(color: Color(0x24FFFFFF)) : null, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)), elevation: 2, pressElevation: 6, shadowColor: Color(0x33000000), selectedColor: kYellow, checkmarkColor: kAsphalt, secondaryLabelStyle: const TextStyle(color: kAsphalt, fontWeight: FontWeight.w700), labelStyle: TextStyle(color: ink)),
    scaffoldBackgroundColor: Colors.transparent,
    colorScheme: ColorScheme.fromSeed(seedColor: kYellow, brightness: b, primary: kYellow, onPrimary: Colors.white, surface: dark ? (Prefs.nouvelleVue.value ? const Color(0xFF121722) : const Color(0xFF121418)) : const Color(0xFFF2F2F0), onSurface: ink),
    appBarTheme: AppBarTheme(backgroundColor: Colors.transparent, foregroundColor: ink, elevation: 0, scrolledUnderElevation: 0, systemOverlayStyle: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark), // heure et batterie lisibles en clair
    iconTheme: IconThemeData(color: ink),
    navigationBarTheme: NavigationBarThemeData(
      height: 78,
      iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(size: 28, color: s.contains(WidgetState.selected) ? Colors.white : (dark ? const Color(0xFFC6CBD1) : const Color(0xFF4A5057)))),
      labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: s.contains(WidgetState.selected) ? kYellow : (dark ? const Color(0xFFC6CBD1) : const Color(0xFF4A5057)))),
    ),
  );
}
const kOrange = Color(0xFFB8400F);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initBackend();
  await initPush();
  await loadTheme();
  await Prefs.load();
  await loadShoes();
  envoyerEnAttente().then((_) => autoSante());
  initWatch();
  // Android : l'heure de la lecture tombe alors que l'appli est encore en mémoire
  const MethodChannel('porcerun/fond').setMethodCallHandler((c) async {
    if (c.method == 'lire' && _LiveScreenState.ouverts == 0) await autoSante(minutes: 1);
  });
  runApp(const PorceRunApp());
}

/// Android, appli fermée : lit la montre et envoie les nouvelles courses, sans rien afficher
@pragma('vm:entry-point')
Future<void> santeFond() async {
  WidgetsFlutterBinding.ensureInitialized();
  ui.DartPluginRegistrant.ensureInitialized();
  try {
    await initBackend();
    if (sb.auth.currentSession != null) {
      if (sb.auth.currentSession!.isExpired) await sb.auth.refreshSession();
      await autoSante(minutes: 0);
    }
  } catch (_) {
  } finally {
    const MethodChannel('porcerun/fond').invokeMethod('fini');
  }
}

class PorceRunApp extends StatefulWidget {
  const PorceRunApp({super.key});
  @override
  State<PorceRunApp> createState() => _PorceRunAppState();
}

class _PorceRunAppState extends State<PorceRunApp> {
  Timer? _tick;
  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted && Prefs.darkMode.value == 0) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  ThemeMode _mode(int m) {
    // Météo en live : clair le jour, sombre la nuit, d'après le soleil
    if (themeIdx.value == 1) return ciel.value.$2 ? ThemeMode.light : ThemeMode.dark;
    if (m == 1) return ThemeMode.system;
    if (m == 2) return ThemeMode.light;
    if (m == 3 || Prefs.nouvelleVue.value) return ThemeMode.dark;
    final h = DateTime.now().hour;
    return (h >= 19 || h < 7) ? ThemeMode.dark : ThemeMode.light;
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(valueListenable: Prefs.nouvelleVue, builder: (_, nv, __) => ValueListenableBuilder<int>(valueListenable: Prefs.darkMode, builder: (_, dm, __) => ValueListenableBuilder<int>(valueListenable: themeIdx, builder: (_, ti, __) => ValueListenableBuilder<(Temps, bool)>(valueListenable: ciel, builder: (_, ce, __) => MaterialApp(
      title: "Porce'run",
      locale: const Locale('fr', 'FR'),
      supportedLocales: const [Locale('fr', 'FR')],
      localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
      debugShowCheckedModeBanner: false,
      themeMode: _mode(dm),
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      builder: (context, child) => Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (e) {
          dernierAppui = e.position;
          noteAppui(context, e.position);
        },
        child: Stack(children: [const Positioned.fill(child: StripesBackdrop()), if (child != null) Positioned.fill(child: child)]),
      ),
      navigatorObservers: [cielPages],
      home: const SplashGate(child: Root()),
    )))));
  }
}

class Root extends StatefulWidget {
  const Root({super.key});
  @override
  State<Root> createState() => _RootState();
}

class _RootState extends State<Root> {
  bool loading = true;

  @override
  void initState() {
    super.initState();
    boot();
  }

  Future<void> boot() async {
    try {
      if (sb.auth.currentSession != null) await loadAll();
    } catch (_) {}
    if (mounted) setState(() => loading = false);
    initLocation();
  }

  @override
  Widget build(BuildContext context) {
    if (loading) return Scaffold(body: Center(child: CircularProgressIndicator(color: kYellow)));
    if (me == null) return SignupScreen(onDone: () => setState(() {}));
    return HomeShell(onReset: () => setState(() => me = null));
  }
}

const kMonthsShort = ['JAN', 'FÉV', 'MAR', 'AVR', 'MAI', 'JUN', 'JUL', 'AOÛ', 'SEP', 'OCT', 'NOV', 'DÉC'];
const kMonthsLong = ['janvier', 'février', 'mars', 'avril', 'mai', 'juin', 'juillet', 'août', 'septembre', 'octobre', 'novembre', 'décembre'];
const kDaysLong = ['Lundi', 'Mardi', 'Mercredi', 'Jeudi', 'Vendredi', 'Samedi', 'Dimanche'];

/// La fourchette est gardée en tête de description : les anciennes versions de l'appli l'affichent aussi
final _fourchette = RegExp(r'^📏 Entre (\d+) et (\d+) km\s*');
(double?, String?) lisFourchette(String? d) {
  final m = d == null ? null : _fourchette.firstMatch(d);
  if (m == null) return (null, d);
  final reste = d!.substring(m.end).trim();
  return (double.parse(m.group(2)!), reste.isEmpty ? null : reste);
}

String? ecrisFourchette(double km, double? maxi, String texte) {
  final t = texte.trim();
  if (maxi == null || maxi <= km) return t.isEmpty ? null : t;
  return '📏 Entre ${km.round()} et ${maxi.round()} km${t.isEmpty ? '' : '\n$t'}';
}

class Run {
  Run({required this.id, required this.organizer, required this.date, required this.slot, required this.km, required this.level, required this.ids, required this.joined, this.startAt, this.lieu, this.description, this.kmMax, this.event, this.photo, this.status});
  String? status;
  final String id, organizer, slot, level;
  final String? lieu, description, event;
  String? photo;
  final DateTime date;
  final double km;

  /// Haut de la fourchette (« 7 à 9 km ») ; null : distance unique
  final double? kmMax;
  String get distance => kmMax == null ? '${km1(km)} km' : '${_rond(km)} à ${_rond(kmMax!)} km';
  static String _rond(double v) => v == v.roundToDouble() ? '${v.round()}' : km1(v);
  final Set<String> ids;
  final DateTime? startAt;
  bool joined;
  int get count => ids.length;
  String get day => date.day.toString().padLeft(2, '0');
  String get month => kMonthsShort[date.month - 1];
  String get long => '${kDaysLong[date.weekday - 1]} ${date.day} ${kMonthsLong[date.month - 1]}';

  factory Run.fromRow(Map<String, dynamic> r, Set<String> ids, String uid) {
    final st = r['start_at'];
    final (maxi, texte) = lisFourchette(r['description'] as String?);
    return Run(
      id: r['id'] as String,
      organizer: (r['organizer'] ?? '') as String,
      date: DateTime.parse(r['run_date'] as String),
      slot: (r['slot'] ?? '') as String,
      km: ((r['km'] ?? 10) as num).toDouble(),
      level: (r['level'] ?? 'Tous niveaux') as String,
      ids: ids,
      joined: ids.contains(uid),
      startAt: st == null ? null : DateTime.parse(st as String).toLocal(),
      lieu: r['lieu'] as String?,
      description: texte,
      kmMax: maxi,
      event: (r['event'] as String?)?.trim().isEmpty ?? true ? null : r['event'] as String?,
      photo: r['photo'] as String?,
      status: r['status'] as String?,
    );
  }
}

final List<Run> runs = [];

const hours = [
  ['9h', '5°', 'cloud'],
  ['10h', '6°', 'cloud'],
  ['11h', '7°', 'sun'],
  ['12h', '8°', 'sun'],
];

String fmtTime(int s) {
  final m = s ~/ 60;
  final r = s % 60;
  if (m >= 60) {
    return '${m ~/ 60}:${(m % 60).toString().padLeft(2, '0')}:${r.toString().padLeft(2, '0')}';
  }
  return '${m.toString().padLeft(2, '0')}:${r.toString().padLeft(2, '0')}';
}

String fmtPace(double secPerKm) {
  final m = secPerKm ~/ 60;
  final s = (secPerKm % 60).round();
  return "$m'${s.toString().padLeft(2, '0')}";
}

String levelFromPace(double secPerKm) {
  if (secPerKm < 330) return 'Rapide';
  if (secPerKm <= 390) return 'Régulier';
  return 'Tranquille';
}

String km2(double v) => v.toStringAsFixed(2).replaceAll('.', ',');
String km1(double v) => v.toStringAsFixed(1).replaceAll('.', ',');

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.onReset});
  final VoidCallback onReset;
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  /// Retour dans l'appli après une course à la montre : on relit Santé sans attendre un redémarrage
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed || state == AppLifecycleState.paused) {
      effacePastille();
      touchSeen(force: true);
    }
    if (state != AppLifecycleState.resumed || _LiveScreenState.ouverts > 0) return;
    envoyerEnAttente();
    autoSante().then((ok) {
      if (!ok || !mounted) return;
      setState(() {});
      if (_LiveScreenState.ouverts == 0) feterBadges(context);
    });
  }

  bool stepsFwd = true;
  int tab = 0;
  Timer? watch;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    splashDone.then((_) => Future.delayed(const Duration(milliseconds: 1500))).then((_) async {
      if (!mounted) return;
      await reglementOnce(context);
      if (!mounted) return;
      // une seule chose à la fois : vidéo de présentation, puis nouveautés (déjà dans la vidéo si elle vient de passer)
      final intro = await showIntroOnce(context);
      if (!mounted) return;
      final meteo = intro ? false : await showNouveautesOnce(context);
      if (!mounted) return;
      await showWhatsNew(context, silent: intro);
      if (!mounted) return;
      await checkUpdate(context);
      if (!mounted) return;
      if (!intro) await choixThemeOnce(context);
      if (!mounted) return;
      // jamais deux vidéos d'affilée : au lancement suivant pour les nouveaux
      if (!intro && !meteo) await showBoucleVideoOnce(context);
      if (!mounted) return;
      await askSanteOnce(context);
      if (!mounted) return;
      await toutActiverOnce(context);
      await Future.delayed(const Duration(seconds: 2));
      if (mounted) askInviteOnce(context);
    });
    registerPush();
    pushOpen.addListener(openFromPush);
    tick();
    watch = Timer.periodic(const Duration(seconds: 2), (_) => tick());
  }

  Future<void> openFromPush() async {
    final d = pushOpen.value;
    if (d == null || !mounted) return;
    pushOpen.value = null;
    await loadAll();
    if (!mounted) return;
    final type = '${d['type']}';
    if (type == 'dm') {
      final p = people['${d['sender'] ?? d['from']}'];
      setState(() => tab = 3);
      if (p != null) Navigator.push(context, MaterialPageRoute(builder: (_) => ChatScreen(who: p)));
    } else if (type == 'news') {
      // une annonce : si c'est un sondage, on l'ouvre directement
      setState(() => tab = 1);
      final titre = '${d['titre'] ?? ''}';
      if (titre.isNotEmpty && !titre.contains('Sondage')) return;
      final s = await sondageAOuvrir(titre).catchError((_) => null);
      if (s != null && mounted) Navigator.push(context, MaterialPageRoute(builder: (_) => SondageVuePage(s)));
    } else {
      Run? r;
      for (final x in [...runs, ...pastRuns]) {
        if (x.id == '${d['run']}') r = x;
      }
      if (r == null) return;
      final run = r;
      Navigator.push(context, MaterialPageRoute(builder: (_) => type == 'run' ? RunChatScreen(run: run) : RunDetail(run: run)));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    watch?.cancel();
    pushOpen.removeListener(openFromPush);
    super.dispose();
  }

  bool busyTick = false;
  int n = 0;

  Future<void> tick() async {
    if (busyTick) return;
    busyTick = true;
    try {
      await loadAll(light: n % 5 != 0);
      touchSeen();
      if (n <= 1) effacePastille();
      if (n % 5 == 0) loadEnCourse().catchError((_) => <Profile>[]);
      retryPush();
      if (n % 2 == 0) {
        final before = {for (final c in convs) c.key: c.at};
        await loadConvs();
        if (mounted && before.isNotEmpty) {
          for (final c in convs) {
            final old = before[c.key];
            if (c.unread && (old == null || c.at.isAfter(old))) {
              final from = c.runId != null ? '${people[c.lastSender]?.prenom ?? 'Quelqu\u2019un'} (${c.title})' : c.title;
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                behavior: SnackBarBehavior.floating,
                backgroundColor: kAsphalt,
                duration: const Duration(seconds: 4),
                content: Row(children: [
                  if (c.person != null) Padding(padding: const EdgeInsets.only(right: 10), child: Avatar(c.person!, size: 32)),
                  Expanded(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [Text(from, style: TextStyle(color: kYellow, fontWeight: FontWeight.w800)), Text(apercu(c.last), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white))])),
                ]),
                action: SnackBarAction(label: 'Voir', textColor: kYellow, onPressed: () => setState(() => tab = 3)),
              ));
              break;
            }
          }
        }
      }
      n++;
    } catch (_) {}
    busyTick = false;
    if (!mounted) return;
    // appli restée ouverte : la course de la montre arrive sans avoir à la fermer et la rouvrir
    if (_LiveScreenState.ouverts == 0 && WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) autoSante(minutes: 5);
    setState(() {});
    final now = DateTime.now();
    for (final r in runs) {
      final s = r.startAt;
      if (s == null || !r.joined) continue;
      final key = launchKey(r.id, s);
      if (launchedKeys.contains(key)) continue;
      if (_LiveScreenState.ouverts > 0) {
        // déjà en train de courir : on ne lance pas une deuxième course par-dessus
        if (s.isBefore(now.add(const Duration(minutes: 2)))) launchedKeys.add(key);
        continue;
      }
      if (s.isAfter(now.subtract(const Duration(seconds: 5))) && s.isBefore(now.add(const Duration(minutes: 2)))) {
        launchedKeys.add(key);
        Navigator.push(context, MaterialPageRoute(builder: (_) => LiveScreen(run: r, startAt: s)));
      } else if (s.isBefore(now) && s.isAfter(now.subtract(const Duration(minutes: 20)))) {
        // appli ouverte après le départ : on propose de rejoindre
        launchedKeys.add(key);
        final min = now.difference(s).inMinutes;
        showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('La sortie a démarré !'),
            content: Text(min < 1 ? 'Départ à l\u2019instant. Lance ta course.' : 'Départ il y a $min min. Lance ta course.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Pas maintenant')),
              FilledButton(style: FilledButton.styleFrom(backgroundColor: kYellow, foregroundColor: Colors.white), onPressed: () => Navigator.pop(c, true), child: const Text('Démarrer')),
            ],
          ),
        ).then((ok) {
          if (ok == true && mounted) Navigator.push(context, MaterialPageRoute(builder: (_) => LiveScreen(run: r, startAt: DateTime.now().add(const Duration(seconds: 5)))));
        });
        break;
      }
    }
  }

  bool onlyMine = false;

  bool openMembers = false;

  void goMembers() => setState(() {
        stepsFwd = true;
        openMembers = true;
        tab = 3;
      });

  /// Bouton central : tout ce qui sert à partir courir
  Future<void> runMenu() async {
    Widget line(BuildContext c, IconData i, String t, String s, int v) => ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
          tileColor: Colors.transparent,
          leading: Icon(i, color: kYellow, size: 30),
          title: Text(t, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
          subtitle: Text(s, style: const TextStyle(fontSize: 14.5)),
          onTap: () => Navigator.pop(c, v),
        );
    final c = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            line(c, Icons.directions_run, 'Sortie libre', 'Je pars maintenant, où je veux', 0),
            line(c, Icons.smart_toy, 'Mon coach', 'Mon programme, adapté à mes sorties', 6),
            line(c, Icons.auto_awesome, 'Créer ma boucle', 'L\u2019appli trace un parcours depuis chez moi', 1),
            line(c, Icons.map, 'Suivre un parcours', 'Ceux du village, ou les miens', 2),
            line(c, RadioPlayer.I.now.value == null ? Icons.radio_outlined : Icons.radio, 'Radio', RadioPlayer.I.now.value == null ? 'Choisir une radio pour courir' : 'En écoute : ${RadioPlayer.I.now.value}', 4),
            const Divider(height: 16),
            line(c, Icons.event_available, 'Proposer une sortie', 'Sortie de groupe, événement, ou partager une course déjà faite', 3),
            const SizedBox(height: 8),
          ]),
        ),
      ),
    );
    if (!mounted || c == null) return;
    if (c == 0) {
      startAlone(context);
    } else if (c == 1) {
      Navigator.push(context, MaterialPageRoute(builder: (_) => const BouclesPage()));
    } else if (c == 2) {
      Navigator.push(context, MaterialPageRoute(builder: (_) => const ParcoursPage()));
    } else if (c == 6) {
      Navigator.push(context, MaterialPageRoute(builder: (_) => const CoachPage()));
    } else if (c == 4) {
      showRadioSheet(context);
    } else {
      plusMenu();
    }
  }

  /// Formulaire de sortie ou d'événement ; une fois publié, retour à l'accueil où il s'affiche
  Future<void> proposer(bool evenement) async {
    if (await ouvreProposition(context, evenement) && mounted) setState(() => tab = 0);
  }

  Future<void> plusMenu() async {
    final c = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: Icon(Icons.add_a_photo, color: kYellow), title: const Text('Publier dans les Actus', style: TextStyle(fontWeight: FontWeight.w700)), subtitle: const Text('Photos, vidéos ou juste un mot'), onTap: () => Navigator.pop(c, 5)),
          ListTile(leading: Icon(Icons.ios_share, color: kYellow), title: const Text('Partager une sortie', style: TextStyle(fontWeight: FontWeight.w700)), subtitle: const Text('Tracé, temps, un petit texte et une photo'), onTap: () => Navigator.pop(c, 0)),
          ListTile(leading: Icon(Icons.event_available, color: kYellow), title: const Text('Programmer une sortie', style: TextStyle(fontWeight: FontWeight.w700)), subtitle: const Text('Propose une sortie de groupe'), onTap: () => Navigator.pop(c, 1)),
          ListTile(leading: Icon(Icons.celebration, color: kYellow), title: const Text('Créer un événement', style: TextStyle(fontWeight: FontWeight.w700)), subtitle: const Text('Nocturne, sortie de Noël… préparé à l\u2019avance'), onTap: () => Navigator.pop(c, 3)),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (!mounted || c == null) return;
    if (c == 5) {
      await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => const NewPostPage()));
      if (mounted) setState(() => tab = 1);
    } else if (c == 0) {
      await sharePost(context);
      if (mounted) setState(() => tab = 1);
    } else if (c == 1 || c == 3) {
      await proposer(c == 3);
    } else {
      await Navigator.push(context, MaterialPageRoute(builder: (_) => LiveScreen(run: Run(id: '', organizer: '', date: DateTime.now(), slot: '', km: 0, level: '', ids: <String>{}, joined: true), startAt: DateTime.now().add(const Duration(seconds: 5)))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final neuf = Prefs.nouvelleVue.value;
    final pages = [
      if (neuf) RunsList(
        onChanged: () => setState(() {}),
        onlyMine: false,
        onMembers: goMembers,
        haut: (ouvrir) => CockpitHaut(onReset: widget.onReset, onMessages: () => setState(() => tab = 3), onActus: () => setState(() => tab = 1), onRun: ouvrir, onChanged: () => setState(() {})),
      ) else Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: SegmentedButton<bool>(
            segments: const [ButtonSegment(value: false, label: Text('Groupe')), ButtonSegment(value: true, label: Text('Mes sorties'))],
            selected: {onlyMine},
            showSelectedIcon: false,
            onSelectionChanged: (v) => setState(() => onlyMine = v.first),
          ),
        ),
        const CoachTile(),
        Expanded(child: RunsList(key: ValueKey(onlyMine), onChanged: () => setState(() {}), onlyMine: onlyMine, onMembers: goMembers)),
      ]),
      const FeedPage(inTab: true),
      neuf ? CourirPage(onProposer: proposer) : const SizedBox(),
      MessagesPage(key: ValueKey('msg$openMembers'), onReset: widget.onReset, members: openMembers),
      ProfilePage(onReset: widget.onReset),
    ];
    if (tab >= pages.length) tab = 0;
    return Scaffold(
      body: Stack(children: [SafeArea(
        bottom: false,
        child: Stack(children: [
        Positioned.fill(child: Footsteps(trigger: tab, forward: stepsFwd)),
        Positioned.fill(child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 380),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, a) => FadeTransition(
            opacity: a,
            child: SlideTransition(position: Tween(begin: const Offset(0, .04), end: Offset.zero).animate(a), child: ScaleTransition(scale: Tween(begin: .97, end: 1.0).animate(a), child: child)),
          ),
          child: KeyedSubtree(key: ValueKey(tab), child: pages[tab]),
        )),
        ]),
      ), if (neuf && tab == 0) const Positioned.fill(child: RobotFlottant())]),
      extendBody: true,
      bottomNavigationBar: GlassBar(
            child: NavigationBar(
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        backgroundColor: Colors.transparent,
        elevation: 0,
        shadowColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        indicatorColor: neuf ? Colors.transparent : kYellow,
        selectedIndex: tab,
        onDestinationSelected: (i) async {
          if (i == 2 && !neuf) {
            runMenu();
            return;
          }
          if (tab == 4 && i != 4 && profileDirty.value && profileSaveHook != null) {
            final ok = await confirmLeave(context, onSave: profileSaveHook!);
            if (!ok || !mounted) return;
          }
          setState(() {
            stepsFwd = i >= tab;
            tab = i;
            openMembers = false;
          });
        },
        destinations: [
          NavigationDestination(icon: const Icon(Icons.home_rounded), selectedIcon: neuf ? iconeVive(Icons.home_rounded) : null, label: 'Accueil'),
          NavigationDestination(icon: const Icon(Icons.newspaper), selectedIcon: neuf ? iconeVive(Icons.newspaper) : null, label: 'Actus'),
          NavigationDestination(
            icon: neuf ? Container(width: 48, height: 48, decoration: BoxDecoration(gradient: glassTint(kYellow), shape: BoxShape.circle, boxShadow: [BoxShadow(color: kYellow.withValues(alpha: tab == 2 ? .75 : .4), blurRadius: tab == 2 ? 18 : 10)]), child: const Icon(Icons.directions_run, color: Colors.white, size: 30)) : Container(width: 62, height: 42, decoration: BoxDecoration(gradient: glassTint(kYellow), border: Border.all(color: const Color(0x88FFFFFF)), borderRadius: BorderRadius.circular(21), boxShadow: [BoxShadow(color: kYellow.withValues(alpha: .4), blurRadius: 10, offset: const Offset(0, 3))]), child: const Icon(Icons.directions_run, color: Colors.white, size: 32)),
            label: 'Courir',
          ),
          NavigationDestination(icon: Badge(isLabelVisible: unreadCount > 0, label: Text('$unreadCount'), child: const Icon(Icons.chat_bubble)), selectedIcon: neuf ? Badge(isLabelVisible: unreadCount > 0, label: Text('$unreadCount'), child: iconeVive(Icons.chat_bubble)) : null, label: 'Messages'),
          NavigationDestination(icon: const Icon(Icons.person), selectedIcon: neuf ? iconeVive(Icons.person) : null, label: 'Profil'),
        ],
            ),
      ),
    );
  }
}

/// Icône de l'onglet ouvert : orange et lumineuse
Widget iconeVive(IconData i) => Icon(i, color: kYellow, shadows: [Shadow(color: kYellow.withValues(alpha: .8), blurRadius: 16)]);

void startAlone(BuildContext context) => Navigator.push(context, MaterialPageRoute(builder: (_) => LiveScreen(run: Run(id: '', organizer: '', date: DateTime.now(), slot: '', km: 0, level: '', ids: <String>{}, joined: true), startAt: DateTime.now().add(const Duration(seconds: 5)))));

class RunsList extends StatefulWidget {
  const RunsList({super.key, required this.onChanged, required this.onlyMine, required this.onMembers, this.haut});

  /// Nouvelle présentation : remplace la météo et la carte « prochaine sortie »
  final Widget Function(void Function(Run) ouvrir)? haut;
  final VoidCallback onMembers;
  final VoidCallback onChanged;
  final bool onlyMine;
  @override
  State<RunsList> createState() => _RunsListState();
}

class _RunsListState extends State<RunsList> {
  Future<void> open(Run r) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => RunDetail(run: r)));
    setState(() {});
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final list = widget.onlyMine ? runs.where((r) => r.joined).toList() : runs;
    return ListView(
      cacheExtent: 3000, // les blocs restent ouverts : la page ne saute pas en défilant
      padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + MediaQuery.paddingOf(context).bottom),
      children: [
        if (!widget.onlyMine) ...[
          if (widget.haut != null) widget.haut!(open) else ...[
          Stack(clipBehavior: Clip.none, children: [
            GestureDetector(onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const WeekWeatherPage())), child: const WeatherHeader()),
          ]),
          const SizedBox(height: 14),
          const LiveBanner(),
          if (list.isNotEmpty) ...[FeaturedCard(run: list.first, onTap: () => open(list.first)), const SizedBox(height: 12)],
          ],
          if (me?.admin == true) ...[
            const SizedBox(height: 12),
            Glass(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Admin (visible par toi seul)', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                for (final (i, t, f) in <(IconData, String, VoidCallback)>[
                  (Icons.campaign, 'Message à tout le monde', () => broadcast(context)),
                  (Icons.manage_accounts, 'Gérer les membres', widget.onMembers),
                  (Icons.emoji_events, 'Ajouter une sortie officielle', () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AddOfficialPage()))),
                ])
                  ListTile(contentPadding: EdgeInsets.zero, tileColor: Colors.transparent, leading: Icon(i, color: kYellow), title: Text(t, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)), trailing: const Icon(Icons.chevron_right), onTap: f),
              ]),
            ),
          ],
        ] else ...[
          Container(width: 48, height: 6, decoration: BoxDecoration(color: kYellow, borderRadius: BorderRadius.circular(3))),
          const SizedBox(height: 12),
          const Text('Mes sorties', style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          const Text('Les sorties où tu es inscrit', style: TextStyle(color: kMuted)),
        ],
        SizedBox(height: widget.onlyMine ? 18 : 10),
        if (widget.onlyMine && list.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 40),
            child: Center(child: Text("Tu n'es inscrit à aucune sortie.", style: TextStyle(color: kMuted))),
          ),
        SizedBox(height: widget.onlyMine ? 18 : 12),
        if (!widget.onlyMine && list.length > 1) const SectionTitle('À venir', Icons.event),
        if (!widget.onlyMine && list.length <= 1 && widget.haut == null)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(list.isEmpty ? 'Aucune sortie du village prévue pour l\u2019instant. Appuie sur Courir, puis « Proposer une sortie » !' : 'Pas d\u2019autre sortie prévue pour l\u2019instant. Propose la tienne avec le bouton Courir !', style: TextStyle(color: kMuted)),
          ),
        const SizedBox(height: 8),
        for (final r in (widget.onlyMine ? list : list.skip(1)))
          RunTile(run: r, onTap: () => open(r)),
        if (!widget.onlyMine && pastRuns.isNotEmpty) ...[
          const SizedBox(height: 14),
          const SectionTitle('Sorties précédentes', Icons.history),
          const SizedBox(height: 10),
          for (final r in pastRuns.take(2)) PastRunTile(run: r, onBack: () => setState(() {})),
          if (pastRuns.length > 2)
            TextButton(
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PastRunsPage())).then((_) {
                if (mounted) setState(() {});
              }),
              child: Text('Voir les ${pastRuns.length} sorties précédentes', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            ),
        ],
        if (!widget.onlyMine) ...[
          const SizedBox(height: 10),
          Glass(
            padding: EdgeInsets.zero,
            child: Theme(
              data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                leading: const Icon(Icons.explore_outlined, color: kOrange),
                title: const Text('Autour du village', style: TextStyle(fontWeight: FontWeight.w800)),
                subtitle: const Text('Sorties officielles, calendrier, bons plans'),
                childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                children: [
                  const OfficialSection(),
                  const SizedBox(height: 4),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.add_alert_outlined, color: kOrange),
                    title: const Text('Signalements', style: TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: const Text('Boue, verglas, arbre tombé, chasse… pendant 48 h'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AlertsPage())),
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    tileColor: Colors.transparent,
                    leading: const Icon(Icons.emoji_events_outlined, color: kOrange),
                    title: const Text('Trails, 10 km, semi-marathons…', style: TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: const Text('Calendrier des sorties à moins de 50 km (Miles Republic)'),
                    trailing: const Icon(Icons.open_in_new),
                    onTap: () => launchUrl(Uri.parse('https://fr.milesrepublic.com/search?geoSearch=49.606230181862266%2C7.3426709892133015%2C48.70690981813773%2C5.967589010786698&geoLocation=Porcelette&radius=50&geoCenter=49.15657%2C6.65513'), mode: LaunchMode.externalApplication),
                  ),
                  const SizedBox(height: 10),
                  const DealsStrip(),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class FeaturedCard extends StatelessWidget {
  const FeaturedCard({super.key, required this.run, required this.onTap});
  final Run run;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    return Bounce(
      onTap: onTap,
      child: Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: run.photo != null ? null : const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Colors.white, Colors.white]),
        color: Colors.white,
        image: run.photo == null ? null : DecorationImage(image: NetworkImage(run.photo!), fit: BoxFit.cover, colorFilter: ColorFilter.mode(Colors.white.withValues(alpha: .62), BlendMode.lighten)),
        border: Border.all(color: const Color(0x66FF5A1F), width: 1.2),
        borderRadius: BorderRadius.circular(26),
        boxShadow: const [BoxShadow(color: Color(0x1A000000), blurRadius: 16, offset: Offset(0, 6))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('PROCHAINE SORTIE', style: TextStyle(color: kYellow, fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 1.2)),
        if ((run.lieu ?? '').trim().isNotEmpty) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(color: const Color(0xFFFFEDE5), borderRadius: BorderRadius.circular(999)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.place, size: 16, color: kYellow),
              const SizedBox(width: 4),
              Flexible(child: Text(run.lieu!.split(',').first, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFFB93C10), fontWeight: FontWeight.w800, fontSize: 13))),
            ]),
          ),
        ],
        const SizedBox(height: 8),
        Text(run.long, style: const TextStyle(color: Color(0xFF1B1B1B), fontSize: 24, fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        Text('${run.distance} · ${run.level} · ${run.count} inscrit${run.count > 1 ? 's' : ''}', style: const TextStyle(color: Color(0xFF6B6B66))),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            style: FilledButton.styleFrom(backgroundColor: kYellow, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 14), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
            onPressed: onTap,
            child: Text(run.joined ? 'Tu es inscrit' : "Voir et s'inscrire", style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
          ),
        ),
      ]),
    ),
    );
  }
}

class RunTile extends StatelessWidget {
  const RunTile({super.key, required this.run, required this.onTap});
  final Run run;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Bounce(
      onTap: onTap,
      child: Glass(
      padding: EdgeInsets.zero,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: run.photo == null ? null : BoxDecoration(borderRadius: BorderRadius.circular(18), image: DecorationImage(image: NetworkImage(run.photo!), fit: BoxFit.cover, colorFilter: ColorFilter.mode(Colors.black.withValues(alpha: .68), BlendMode.darken))),
          constraints: BoxConstraints(minHeight: run.photo == null ? 0 : 110),
          child: Row(children: [
            Container(
              width: 56,
              padding: const EdgeInsets.symmetric(vertical: 8),
              decoration: BoxDecoration(color: kLight, borderRadius: BorderRadius.circular(14)),
              child: Column(children: [
                Text(run.day, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Color(0xFF2A2D32))),
                Text(run.month, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: kOrange)),
              ]),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (run.status != null)
                  Container(
                    margin: const EdgeInsets.only(bottom: 4),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(color: const Color(0xFFD32F2F), borderRadius: BorderRadius.circular(8)),
                    child: Text(run.status == 'annulee' ? '❌ ANNULÉE' : '⏳ REPORTÉE', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13)),
                  ),
                if (run.event != null)
                  Container(
                    margin: const EdgeInsets.only(bottom: 4),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(color: kYellow, borderRadius: BorderRadius.circular(8)),
                    child: Text('🎉 ${run.event}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13)),
                  ),
                Text(run.distance, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 22, height: 1.1, color: run.photo == null ? null : Colors.white, shadows: run.photo == null ? null : const [Shadow(blurRadius: 6, color: Colors.black87)])),
                const SizedBox(height: 3),
                Text('${run.level} · ${run.slot}', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: run.photo == null ? null : Colors.white, shadows: run.photo == null ? null : const [Shadow(blurRadius: 6, color: Colors.black87)])),
                const SizedBox(height: 1),
                Text('${run.count} inscrit${run.count > 1 ? 's' : ''}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: run.photo == null ? kMuted : Colors.white, shadows: run.photo == null ? null : const [Shadow(blurRadius: 6, color: Colors.black87)])),
              ]),
            ),
            if (run.joined) Icon(Icons.check_circle, color: run.photo == null ? kOrange : Colors.white) else Icon(Icons.chevron_right, color: run.photo == null ? kMuted : Colors.white70),
          ]),
        ),
      ),
      ),
      ),
    );
  }
}

class RoutePainter extends CustomPainter {
  RoutePainter({this.points = const [], this.trail = const [], this.me, this.line = kAsphalt});
  final Color line;
  final List<Pt> points;
  final List<Pt> trail;
  final Pt? me;

  @override
  void paint(Canvas canvas, Size size) {
    final all = <Pt>[...points, ...trail, if (me != null) me!];
    if (all.length < 2) return;
    var minLat = all.first.lat, maxLat = all.first.lat, minLon = all.first.lon, maxLon = all.first.lon;
    for (final p in all) {
      minLat = math.min(minLat, p.lat);
      maxLat = math.max(maxLat, p.lat);
      minLon = math.min(minLon, p.lon);
      maxLon = math.max(maxLon, p.lon);
    }
    final kx = math.cos((minLat + maxLat) / 2 * math.pi / 180);
    final w = math.max((maxLon - minLon) * kx, 1e-6);
    final h = math.max(maxLat - minLat, 1e-6);
    final sc = math.min(size.width / w, size.height / h);
    final ox = (size.width - w * sc) / 2;
    final oy = (size.height - h * sc) / 2;
    Offset pt(Pt p) => Offset(ox + (p.lon - minLon) * kx * sc, oy + (maxLat - p.lat) * sc);
    if (points.length > 1) {
      final path = Path()..moveTo(pt(points.first).dx, pt(points.first).dy);
      for (final p in points.skip(1)) {
        final o = pt(p);
        path.lineTo(o.dx, o.dy);
      }
      canvas.drawPath(path, Paint()..color = line..style = PaintingStyle.stroke..strokeWidth = 4..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round);
      canvas.drawCircle(pt(points.first), 7, Paint()..color = kOrange);
    }
    if (trail.length > 1) {
      final path = Path()..moveTo(pt(trail.first).dx, pt(trail.first).dy);
      for (final p in trail.skip(1)) {
        final o = pt(p);
        path.lineTo(o.dx, o.dy);
      }
      canvas.drawPath(path, Paint()..color = kYellow..style = PaintingStyle.stroke..strokeWidth = 5..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round);
    }
    if (me != null) {
      final o = pt(me!);
      canvas.drawCircle(o, 9, Paint()..color = kYellow);
      canvas.drawCircle(o, 9, Paint()..color = kAsphalt..style = PaintingStyle.stroke..strokeWidth = 3);
    }
  }

  @override
  bool shouldRepaint(covariant RoutePainter old) => true;
}

class RouteMap extends StatelessWidget {
  const RouteMap({super.key, this.points = const [], this.trail = const [], this.me, this.height = 220, this.live = false, this.speedKmh = 0, this.others = const [], this.start, this.relief, this.curseur, this.haut = 0});
  final double haut;
  final Relief? relief;
  final ValueNotifier<double?>? curseur;
  final Pt? start;
  final List<Pt> points;
  final List<Pt> trail;
  final Pt? me;
  final double height;
  final bool live;
  final double speedKmh;
  final List<(Pt, String)> others;
  @override
  Widget build(BuildContext context) => SatMap(points: points, trail: trail, me: me, height: height, live: live, speedKmh: speedKmh, others: others, start: start, relief: relief, curseur: curseur, haut: haut);
}

class WeatherCard extends StatefulWidget {
  const WeatherCard({super.key, required this.date, required this.slot, this.title = 'Météo sur ton créneau'});
  final DateTime date;
  final String slot;
  final String title;
  @override
  State<WeatherCard> createState() => _WeatherCardState();
}

class _WeatherCardState extends State<WeatherCard> {
  List<HourW>? data;
  bool loading = true;

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void didUpdateWidget(covariant WeatherCard old) {
    super.didUpdateWidget(old);
    if (old.date != widget.date || old.slot != widget.slot) load();
  }

  Future<void> load() async {
    setState(() => loading = true);
    final d = await fetchSlotWeather(widget.date, widget.slot);
    if (!mounted) return;
    setState(() {
      data = d;
      loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final d = data;
    Sky main = Sky.partly;
    if (d != null && d.isNotEmpty) {
      final c = <Sky, int>{};
      for (final h in d) {
        c[h.sky] = (c[h.sky] ?? 0) + 1;
      }
      main = c.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
    }
    final cols = {
      Sky.clear: [const Color(0xFF2F7FD6), const Color(0xFF6DB3F2)],
      Sky.partly: [const Color(0xFF4F7DB3), const Color(0xFF8DB0D6)],
      Sky.cloudy: [const Color(0xFF5B6878), const Color(0xFF8A96A4)],
      Sky.fog: [const Color(0xFF7D8791), const Color(0xFFA9B1B8)],
      Sky.rain: [const Color(0xFF3E4C5E), const Color(0xFF66778A)],
      Sky.snow: [const Color(0xFF6F8BA8), const Color(0xFFAFC2D6)],
      Sky.storm: [const Color(0xFF262D38), const Color(0xFF4A5566)],
    }[main]!;
    Color ic(Sky s) => s == Sky.clear ? const Color(0xFFFFD43B) : (s == Sky.rain || s == Sky.storm ? const Color(0xFFBFE0FF) : Colors.white);
    double lo = 0, hi = 0;
    if (d != null && d.isNotEmpty) {
      lo = d.map((e) => e.t).reduce(math.min);
      hi = d.map((e) => e.t).reduce(math.max);
    }
    const w = TextStyle(color: Colors.white);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: cols),
        borderRadius: BorderRadius.circular(22),
        boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 18, offset: Offset(0, 8))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.schedule, size: 14, color: Colors.white70),
          const SizedBox(width: 6),
          Expanded(child: Text(widget.title.toUpperCase(), style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: .8))),
          if (d != null && d.isNotEmpty) Text('${skyLabel(main, true)} · ↓${lo.round()}° ↑${hi.round()}°', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
        ]),
        const Padding(padding: EdgeInsets.symmetric(vertical: 10), child: Divider(height: 1, color: Colors.white24)),
        if (loading)
          const Center(child: Padding(padding: EdgeInsets.all(8), child: CircularProgressIndicator(color: Colors.white)))
        else if (d == null)
          const Text('Prévision pas encore disponible (elle apparaît environ 15 jours avant la sortie).', style: TextStyle(color: Colors.white70))
        else
          Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
            for (final h in d)
              Column(children: [
                Text('${h.h}h', style: w.copyWith(fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                Icon(skyIcon(h.sky), color: ic(h.sky), size: 28, shadows: const [Shadow(color: Color(0x40000000), blurRadius: 6)]),
                SizedBox(height: 16, child: h.pop >= 10 ? Text('${h.pop} %', style: const TextStyle(color: Color(0xFFBFE0FF), fontSize: 11, fontWeight: FontWeight.w700)) : null),
                Text('${h.t.round()}°', style: w.copyWith(fontWeight: FontWeight.w700, fontSize: 20)),
              ]),
          ]),
      ]),
    );
  }
}

class Stat extends StatelessWidget {
  const Stat(this.value, this.label, {super.key});
  final String value, label;
  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
        decoration: BoxDecoration(color: cardColor(context), borderRadius: BorderRadius.circular(18), border: Border.all(color: cardBorder(context)), boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 14, offset: Offset(0, 6))]),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(value, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          Text(label, style: const TextStyle(fontSize: 12, color: kMuted)),
        ]),
      ),
    );
  }
}

class RunDetail extends StatefulWidget {
  const RunDetail({super.key, required this.run});
  final Run run;
  @override
  State<RunDetail> createState() => _RunDetailState();
}

class _RunDetailState extends State<RunDetail> {
  List<Pt> route = [];
  Pt? startPt;
  Timer? posTimer;
  bool sharing = false;
  Pt? myPos;
  List<LivePos> positions = [];

  bool get nearStart {
    final s = runStart(widget.run);
    if (s == null) return false;
    final now = DateTime.now();
    return now.isAfter(s.subtract(const Duration(hours: 2))) && now.isBefore(s.add(const Duration(minutes: 30)));
  }

  bool get today {
    final n = DateTime.now();
    return widget.run.date.year == n.year && widget.run.date.month == n.month && widget.run.date.day == n.day;
  }

  @override
  void initState() {
    super.initState();
    routeFor(widget.run.id).then((v) {
      if (mounted) setState(() => route = v);
    });
    geocodePlace(widget.run.lieu ?? '').then((c) {
      if (c != null && mounted) setState(() => startPt = Pt(c.$1, c.$2));
    });
    posTimer = Timer.periodic(const Duration(seconds: 10), (_) => tickPos());
    tickPos();
  }

  @override
  void dispose() {
    posTimer?.cancel();
    if (sharing) stopSharing().catchError((_) {});
    super.dispose();
  }

  Future<void> tickPos() async {
    if (!nearStart || !widget.run.joined) return;
    try {
      if (sharing) {
        final p = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 10)));
        myPos = Pt(p.latitude, p.longitude);
        // au moment de partir on est souvent chez soi : position approximative tant qu'on n'a pas bougé de 200 m
        premierePos ??= myPos;
        final but = startPt ?? (route.isNotEmpty ? route.first : null);
        final arrive = but != null && metersBetween(myPos!, but) < 300;
        final cache = !arrive && Prefs.blurEnds.value && (metersBetween(myPos!, premierePos!) < kHideMeters || await presDeChezMoi(myPos!));
        await sharePosition(widget.run.id, cache ? approx(myPos!) : myPos!, p.speed < 0 ? 0 : p.speed);
      }
      final l = await positionsFor(widget.run.id);
      if (mounted) setState(() => positions = l);
    } catch (_) {}
  }

  bool prevenu = false;
  Pt? premierePos; // où l'on était en appuyant sur « Je pars »

  /// Un seul message par départ : les inscrits reçoivent une notification
  Future<void> previens() async {
    final p = myPos;
    if (prevenu || p == null || !sharing) return;
    prevenu = true;
    final e = eta(LivePos(me!.id, p, 0, DateTime.now()));
    try {
      await sb.from('run_messages').insert({'run_id': widget.run.id, 'body': e.startsWith('arrive') ? '🚗 Je pars, j\u2019$e' : '🚗 Je pars, j\u2019arrive !'});
    } catch (_) {
      prevenu = false;
    }
  }

  Future<void> toggleShare(bool v) async {
    if (v) {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) return;
    }
    setState(() => sharing = v);
    if (!v) {
      try {
        await stopSharing();
      } catch (_) {}
    }
    await tickPos();
    if (v) previens();
  }

  String eta(LivePos p) {
    final target = startPt ?? (route.isNotEmpty ? route.first : null) ?? (positions.where((x) => checkedIn.contains('${widget.run.id}:${x.userId}')).map((x) => x.pt).firstOrNull ?? myPos);
    if (target == null) return 'en route';
    final d = metersBetween(p.pt, target);
    if (d < 80) return 'est sur place';
    final v = p.speed > 1.5 ? p.speed / 1.25 : (d > 3000 ? 11.0 : 1.4);
    final min = (d / v / 60).ceil();
    return 'arrive dans ~$min min (vers ${DateTime.now().add(Duration(minutes: min)).hour}h${DateTime.now().add(Duration(minutes: min)).minute.toString().padLeft(2, '0')})';
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.run;
    return Scaffold(
      appBar: AppBar(title: Text(r.long, style: const TextStyle(fontWeight: FontWeight.w700))),
      body: ListView(padding: EdgeInsets.zero, children: [
        Stack(children: [
          Container(
            height: 190,
            width: double.infinity,
            decoration: BoxDecoration(
              color: kYellow,
              image: r.photo == null ? null : DecorationImage(image: NetworkImage(r.photo!), fit: BoxFit.cover, colorFilter: ColorFilter.mode(Colors.black.withValues(alpha: .35), BlendMode.darken)),
            ),
          ),
          Positioned(
            left: 20,
            right: 20,
            bottom: 14,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(r.event != null ? '🎉 ÉVÉNEMENT' : 'SORTIE DE GROUPE', style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 1.2)),
              Text(r.event ?? (r.description?.split('\n').first.trim().isNotEmpty == true ? r.description!.split('\n').first.trim() : '${r.distance} à Porcelette'), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800)),
            ]),
          ),
          if (r.organizer == me?.id || me?.admin == true)
            Positioned(
              right: 12,
              top: 12,
              child: Material(
                color: Colors.black45,
                shape: const CircleBorder(),
                child: IconButton(
                  tooltip: r.photo == null ? 'Ajouter une photo de fond' : 'Changer la photo de fond',
                  icon: const Icon(Icons.add_photo_alternate_outlined, color: Colors.white),
                  onPressed: () async {
                final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 2000, maxHeight: 2000, imageQuality: 90);
                if (x == null) return;
                final raw = await x.readAsBytes();
                if (!context.mounted) return;
                final b = await Navigator.push<Uint8List>(context, MaterialPageRoute(builder: (_) => CropScreen(bytes: raw, aspect: 3)));
                if (b == null) return;
                try {
                  final path = '${me!.id}/run_${DateTime.now().millisecondsSinceEpoch}_${alea()}.png';
                  await sb.storage.from('chat').uploadBinary(path, b, fileOptions: const FileOptions(contentType: 'image/png'));
                  final url = sb.storage.from('chat').getPublicUrl(path);
                  final up = await sb.from('runs').update({'photo': url}).eq('id', r.id).select('id');
                  if (up.isEmpty) throw 'droits';
                  if (mounted) setState(() => r.photo = url);
                  loadAll().ignore();
                  if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Photo enregistrée ✅')));
                } catch (_) {
                  if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Photo non enregistrée : droits refusés par Supabase.')));
                }
},
                ),
              ),
            ),
        ]),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 14, 12, 0),
          // tout le détail dans un cadre : lisible quel que soit le fond
          child: Glass(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(color: kYellow.withValues(alpha: .15), borderRadius: BorderRadius.circular(14)),
                child: Column(children: [
                  Text('${r.date.day}', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: kYellow)),
                  Text(r.month.toUpperCase(), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: kYellow)),
                ]),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(r.slot.replaceAll(' – ', ' → '), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                  Text('${r.long} · ${(() { final d = DateTime(r.date.year, r.date.month, r.date.day).difference(DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day)).inDays; return d == 0 ? "aujourd\u2019hui" : d == 1 ? "demain" : d > 1 ? "dans $d jours" : "passée"; })()}', style: TextStyle(color: doux(context))),
                ]),
              ),
            ]),
            if (r.status != null)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(top: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: const Color(0xFFD32F2F), borderRadius: BorderRadius.circular(14)),
                child: Text(r.status == 'annulee' ? '❌ Sortie annulée' : '⏳ Sortie reportée, nouvelle date à venir', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16)),
              ),
            if (r.organizer == me?.id || me?.admin == true)
              Wrap(spacing: 8, children: [
                for (final st in [(null, '✅ Maintenue'), ('reportee', '⏳ Reporter'), ('annulee', '❌ Annuler')])
                  ChoiceChip(
                    label: Text(st.$2),
                    selected: r.status == st.$1,
                    onSelected: (_) async {
                      try {
                        await sb.from('runs').update({'status': st.$1}).eq('id', r.id).select('id');
                        if (mounted) setState(() => r.status = st.$1);
                      } catch (_) {}
                    },
                  ),
              ]),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              Chip(label: Text('📏 ${r.distance}')),
              Chip(label: Text('💪 ${r.level}')),
              Chip(label: Text('👥 ${r.count} inscrit${r.count > 1 ? 's' : ''}')),
            ]),
            if (r.organizer.isNotEmpty && people[r.organizer] != null) ...[
              const SizedBox(height: 12),
              Row(children: [
                Avatar(people[r.organizer]!, size: 38),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Proposée par ${people[r.organizer]!.full}', style: const TextStyle(fontWeight: FontWeight.w700)),
                    if (r.lieu != null && r.lieu!.isNotEmpty)
                      GestureDetector(
                        onTap: () => launchUrl(Uri.parse('https://maps.apple.com/?q=${Uri.encodeComponent(r.lieu!)}'), mode: LaunchMode.externalApplication),
                        child: Text('📍 ${r.lieu!} · Itinéraire', style: TextStyle(color: kYellow, fontWeight: FontWeight.w600)),
                      ),
                  ]),
                ),
              ]),
            ],
            if (r.description != null && r.description!.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(r.description!, style: const TextStyle(fontSize: 17, height: 1.4)),
            ],
            const SizedBox(height: 14),
            ClipRRect(borderRadius: BorderRadius.circular(16), child: RouteMap(key: ValueKey(startPt), points: route, start: startPt)),
          ])),
        ),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SizedBox(height: 14),
        WeatherCard(date: r.date, slot: r.slot),
        const SizedBox(height: 16),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: kYellow, foregroundColor: Colors.white, minimumSize: const Size(0, 52), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => NewPostPage(runLabel: runLabel(r), runId: r.id))),
          icon: const Icon(Icons.add_a_photo),
          label: const Text('Partager dans les Actus', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 50), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => PastRunPage(run: r))),
          icon: const Icon(Icons.photo_library_outlined),
          label: const Text('Photos et commentaires', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
        ),
        const SizedBox(height: 16),
        if (r.organizer.isNotEmpty && r.organizer == me?.id) ...[
          Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 12), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                onPressed: () async {
                  final ok = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => Scaffold(appBar: AppBar(), body: SafeArea(child: SchedulePage(edit: r, onPublished: () {})))));
                  if (ok == true && mounted) Navigator.pop(context);
                },
                icon: const Icon(Icons.edit_outlined),
                label: const Text('Modifier', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(foregroundColor: isDark(context) ? const Color(0xFFFF8A80) : const Color(0xFFC62828), padding: const EdgeInsets.symmetric(vertical: 12), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                onPressed: () async {
                  final yes = await showDialog<bool>(
                    context: context,
                    builder: (c) => AlertDialog(
                      title: const Text('Supprimer cette sortie ?'),
                      content: const Text('Les inscrits ne la verront plus et la discussion sera effacée.'),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')),
                        FilledButton(style: FilledButton.styleFrom(backgroundColor: kOrange), onPressed: () => Navigator.pop(c, true), child: const Text('Supprimer')),
                      ],
                    ),
                  );
                  if (yes != true) return;
                  try {
                    await sb.from('runs').delete().eq('id', r.id);
                    await loadAll();
                    if (mounted) Navigator.pop(context);
                  } catch (e) {
                    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Suppression impossible : $e')));
                  }
                },
                icon: const Icon(Icons.delete_outline),
                label: const Text('Supprimer', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
            ),
          ]),
          const SizedBox(height: 16),
        ],
        surDecor(context, const Text('Coureurs inscrits', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
        const SizedBox(height: 6),
        if (r.ids.any(people.containsKey))
          Glass(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(children: [
              for (final (n, c) in [if (r.joined && me != null) me!, ...r.ids.map((i) => people[i]).whereType<Profile>().where((p) => p.id != me?.id)].indexed) ...[
                if (n > 0) const Divider(height: 1, indent: 70, endIndent: 16),
                ListTile(
                  tileColor: Colors.transparent,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                  leading: Avatar(c, size: 40),
                  title: c.id == me?.id ? Text('${c.full} (toi)', style: const TextStyle(fontWeight: FontWeight.w700)) : PName(c, style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Builder(builder: (_) {
                    final lp = c.id == me?.id ? null : positions.where((x) => x.userId == c.id).firstOrNull;
                    if (checkedIn.contains('${r.id}:${c.id}')) return const Text('✅ est là', style: TextStyle(color: Colors.green, fontWeight: FontWeight.w700));
                    if (lp != null) return Text('📍 ${eta(lp)}', style: TextStyle(color: kYellow, fontWeight: FontWeight.w600));
                    return Text(c.niveau);
                  }),
                  trailing: c.id == me?.id ? const Icon(Icons.check_circle, color: Color(0xFF2BC77A), size: 24) : const Icon(Icons.chat_bubble_outline, size: 20),
                  onTap: c.id == me?.id ? null : () => Navigator.push(context, MaterialPageRoute(builder: (_) => PersonPage(p: c))),
                ),
              ],
            ]),
          ),
        if (startPt != null) ...[
          const SizedBox(height: 10),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
            onPressed: () {
              final p = startPt!;
              final ios = defaultTargetPlatform == TargetPlatform.iOS;
              launchUrl(Uri.parse(ios ? 'https://maps.apple.com/?daddr=${p.lat},${p.lon}&dirflg=w' : 'https://www.google.com/maps/dir/?api=1&destination=${p.lat},${p.lon}&travelmode=walking'), mode: LaunchMode.externalApplication);
            },
            icon: const Icon(Icons.directions_walk),
            label: Text(defaultTargetPlatform == TargetPlatform.iOS ? 'Y aller à pied avec Plans' : 'Y aller à pied avec Google Maps', style: const TextStyle(fontWeight: FontWeight.w800)),
          ),
        ],
        if (r.joined && today) ...[
          const SizedBox(height: 10),
          Builder(builder: (_) {
            final here = checkedIn.contains('${r.id}:${me?.id}');
            return FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: here ? Colors.green : kAsphalt, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 16), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
              onPressed: () async {
                try {
                  await checkIn(r.id, !here);
                } catch (_) {}
                if (mounted) setState(() {});
              },
              icon: Icon(here ? Icons.check_circle : Icons.front_hand),
              label: Text(here ? 'Je suis là ✓ (toucher pour annuler)' : 'Je suis là !', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            );
          }),
          if (nearStart) ...[
            const SizedBox(height: 8),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: sharing ? Colors.green : kYellow, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 16), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
              onPressed: () => toggleShare(!sharing),
              icon: Icon(sharing ? Icons.check_circle : Icons.directions_car),
              label: Text(sharing ? 'En route ✓ (toucher pour arrêter)' : 'Je pars : prévenir les inscrits', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(sharing ? 'Les inscrits voient dans combien de temps tu arrives. Garde cet écran ouvert.' : 'Ils reçoivent une notification avec ton heure d\u2019arrivée. Ta position n\u2019est pas affichée.', style: const TextStyle(color: kMuted, height: 1.3)),
            ),
            for (final p in positions)
              if (p.userId != me?.id && !checkedIn.contains('${widget.run.id}:${p.userId}'))
                Padding(padding: const EdgeInsets.only(top: 8), child: Text('🚗 ${people[p.userId]?.prenom ?? '?'} ${eta(p)}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: kOrange))),
          ],
        ],
        if (r.joined) ...[
          const SizedBox(height: 6),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => RunChatScreen(run: r))),
            icon: const Icon(Icons.forum_outlined),
            label: const Text('Discussion de la sortie', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
          const SizedBox(height: 6),
        ],
        const SizedBox(height: 14),
        if (!r.joined)
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: kYellow, foregroundColor: const Color(0xFF1B1B1B), padding: const EdgeInsets.symmetric(vertical: 16), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
            onPressed: () async {
              try {
                await joinRun(r);
                if (context.mounted) explose(context);
              } catch (_) {
                if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Inscription impossible : vérifie ta connexion et réessaie.')));
              }
              if (mounted) setState(() {});
            },
            child: const Text("Je m'inscris", style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          )
        else ...[
          const Glass(
            padding: EdgeInsets.all(14),
            child: Row(children: [Icon(Icons.check_circle, color: Color(0xFF2BC77A), size: 26), SizedBox(width: 10), Text('Tu es inscrit', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16))]),
          ),
          const SizedBox(height: 12),
          if (r.organizer == me?.id) ...[
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: kYellow, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 18), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (c) => AlertDialog(
                    title: const Text('Démarrer pour tout le monde ?'),
                    content: Text('La course démarre dans 12 secondes chez les inscrits (${r.count}) qui ont l\u2019appli ouverte. Les autres reçoivent une notification. Chacun arrête la sienne.'),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')),
                      FilledButton(style: FilledButton.styleFrom(backgroundColor: kYellow, foregroundColor: Colors.white), onPressed: () => Navigator.pop(c, true), child: const Text('Démarrer')),
                    ],
                  ),
                );
                if (ok != true || !mounted) return;
                try {
                  final st = await startForAll(r);
                  sb.from('run_messages').insert({'run_id': r.id, 'body': '▶️ C\u2019est parti ! Ouvre l\u2019appli pour lancer ta course.'}).then((_) {}, onError: (_) {});
                  if (!mounted) return;
                  Navigator.push(context, MaterialPageRoute(builder: (_) => LiveScreen(run: r, startAt: st)));
                } catch (_) {
                  if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Départ groupé impossible : vérifie ta connexion.')));
                }
              },
              icon: const Icon(Icons.groups),
              label: const Text('Démarrer pour tout le monde', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
            ),
            TextButton(
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => LiveScreen(run: r, startAt: DateTime.now().add(const Duration(seconds: 5))))),
              child: const Text('Démarrer seulement ma course', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
          ] else ...[
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: kYellow, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 16), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => LiveScreen(run: r, startAt: DateTime.now().add(const Duration(seconds: 5))))),
              icon: const Icon(Icons.play_arrow),
              label: const Text('Démarrer ma course', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            ),
            const Padding(padding: EdgeInsets.only(top: 6), child: Text('Garde l\u2019appli ouverte : quand l\u2019organisateur donne le départ, ta course démarre toute seule. C\u2019est toi qui l\u2019arrêtes.', style: TextStyle(fontSize: 14, color: kMuted, height: 1.3))),
          ],
          TextButton(
            onPressed: () async {
              try {
                await leaveRun(r);
              } catch (_) {
                if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Désinscription impossible : vérifie ta connexion et réessaie.')));
              }
              if (mounted) setState(() {});
            },
            child: Text('Me désinscrire', style: TextStyle(color: isDark(context) ? const Color(0xFFFFB59A) : kOrange, fontWeight: FontWeight.w700)),
          ),
        ],
        const SizedBox(height: 30),
        ])),
      ]),
    );
  }
}

class LiveScreen extends StatefulWidget {
  const LiveScreen({super.key, required this.run, this.startAt, this.preset, this.title, this.seance});
  final Seance? seance; // séance du coach : il parle pendant la course
  final Run run;
  final DateTime? startAt;
  final List<Pt>? preset;
  final String? title;
  @override
  State<LiveScreen> createState() => _LiveScreenState();
}

class _LiveScreenState extends State<LiveScreen> {
  static int ouverts = 0; // écrans de course ouverts
  Timer? timer;
  StreamSubscription<Position>? sub;
  final sw = Stopwatch();
  int lastShare = 0;
  final List<int> splits = [];
  final List<int> hrs = [];
  double elevGain = 0;
  double? lastAlt;
  int lastBg = -1;
  String? surface;
  int lastSurf = -100;
  List<LivePos> liveOthers = [];
  DateTime cheerSince = DateTime.now().toUtc();

  // vocaux reçus pendant la course : lus l'un après l'autre
  final vocaux = <(String, String)>[];
  bool lecture = false;

  Future<void> lireVocaux() async {
    if (lecture) return;
    lecture = true;
    while (vocaux.isNotEmpty && mounted) {
      final (who, url) = vocaux.removeAt(0);
      if (!voice.enabled) continue;
      try {
        await voice.say('Message vocal de $who');
        await Future.delayed(const Duration(milliseconds: 300));
        RadioPlayer.I.duck();
        await lireVocal(url);
        await voice.init(); // remet le réglage audio de la voix
      } catch (_) {}
    }
    lecture = false;
  }

  // côtes du tracé : annoncées avant d'arriver dessus
  Relief? relief;
  AnnonceMontees? montees;
  bool resumeDit = false;

  Future<void> prepareRelief(List<Pt> pts) async {
    final r = await reliefReseau(pts);
    final g = guide;
    if (r == null || g == null || !mounted) return;
    setState(() {
      relief = r;
      montees = AnnonceMontees(r, g.cum.last);
    });
  }

  static const _mots = ['Continue comme ça.', 'Relâche les épaules.', 'Respire bien.', 'Regarde loin devant.', 'Tu tiens le bon rythme.', 'Petites foulées, tout en souplesse.'];

  Future<void> shareAndListen() async {
    final l = last;
    final rid = widget.run.id.isEmpty ? 'solo' : widget.run.id;
    try {
      if (l != null && Prefs.liveShare.value) {
        final ici = Pt(l.latitude, l.longitude);
        if (rid == 'solo') {
          // seul : les autres voient qu'on court, jamais où
          await sharePosition(rid, const Pt(0, 0), 0);
        } else if (!await presDeChezMoi(ici)) {
          await sharePosition(rid, ici, l.speed < 0 ? 0 : l.speed);
        }
      }
      if (widget.run.id.isNotEmpty) {
        final o = await positionsFor(widget.run.id);
        if (mounted) setState(() => liveOthers = [for (final x in o) if (x.userId != me?.id) x]);
      }
      final msgs = await sb.from('messages').select('from_id,body,created_at').eq('to_id', me!.id).gt('created_at', cheerSince.toIso8601String()).order('created_at');
      for (final m in msgs) {
        cheerSince = DateTime.parse('${m['created_at']}').toUtc();
        final who = people['${m['from_id']}']?.prenom ?? 'Quelqu\u2019un';
        if (estVocal('${m['body']}')) {
          vocaux.add((who, urlVocal('${m['body']}')));
          lireVocaux();
          continue;
        }
        final t = '${m['body']}'.replaceAll(RegExp(r"[^\p{L}\p{N}\s!?,.'’-]", unicode: true), '').trim();
        if (t.isNotEmpty && !t.startsWith('[img]')) voice.say('Message de $who : $t');
      }
    } catch (_) {}
  }
  int cd = 0;
  int sec = 0;
  double meters = 0;
  double speed = 0;
  bool paused = false;
  bool autoPaused = false;
  DateTime? lastFixAt;
  DateTime? slowSince;
  int fastFixes = 0;
  bool started = false;
  String? gpsError;
  Position? last;
  Pt? depart; // où l'on est avant le premier point GPS de la course : sert seulement à centrer la carte
  final List<Pt> trail = [];
  final List<List<num>> trailAT = [];
  List<Pt> route = [];
  Guide? guide;
  final voice = Voice();
  int lastKmSaid = 0;
  int? turnSaid100;
  int? turnSaid25;
  double alongM = 0;

  late final CoachLive? coach = widget.seance == null ? null : CoachLive(widget.seance!, CoachStore.allure, CoachStore.plan.value?.allureVisee(DateTime.now()) ?? 0, CoachStore.plan.value?.objectif == 'cardio' ? CoachStore.bpmFacile : 0, CoachStore.plan.value?.allureVite(DateTime.now()) ?? 0);

  double get km => meters / 1000;

  int countdown() {
    final s = widget.startAt;
    if (s == null) return 0;
    final ms = s.difference(DateTime.now()).inMilliseconds;
    return ms <= 0 ? 0 : (ms / 1000).ceil();
  }

  @override
  void initState() {
    super.initState();
    ouverts++;
    cielPause++;
    cd = countdown();
    centrer();
    if (Prefs.radioAuto.value) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted || RadioPlayer.I.now.value != null) return;
        final yes = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Lancer la radio ?'),
            content: const Text('Tu peux aussi garder ta propre musique.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Non, ma musique')),
              FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Choisir une radio')),
            ],
          ),
        );
        if (yes == true && mounted) showRadioSheet(context);
      });
    }
    final pre = widget.preset;
    if (pre != null && pre.length > 1) {
      route = pre;
      if (pre.length > 4) guide = Guide(pre);
      prepareRelief(pre);
    }
    if (widget.run.id.isNotEmpty) {
      routeFor(widget.run.id).then((v) {
        if (mounted) setState(() {
          route = v;
          if (v.length > 4) guide = Guide(v);
        });
        prepareRelief(v);
      });
    }
    voice.enabled = Prefs.voice.value;
    voice.init();
    timer = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (!mounted) return;
      if (cd > 0) {
        final n = countdown();
        if (n != cd && n > 0 && n <= 3) voice.say('$n');
        setState(() => cd = n);
        return;
      }
      if (!started) {
        started = true;
        if (coach == null) voice.say('C\u2019est parti ! Bonne sortie.');
        startTracking();
        watchStart(guide?.route ?? const [], widget.title ?? '');
        onWatchStop = () { if (mounted) finish(); };
        liveActStart(widget.title ?? (widget.run.km <= 0 ? 'Sortie libre' : 'Sortie en direct'));
        initGlucoseLow();
      }
      // pendant un fractionné, marcher ou s'arrêter pour récupérer ne doit pas couper le chrono
      if (Prefs.autoPause.value && !paused && !(coach?.intervalles ?? false) && lastFixAt != null && DateTime.now().difference(lastFixAt!).inSeconds >= 8) {
        togglePause(auto: true);
      }
      setState(() => sec = sw.elapsed.inSeconds);
      if (!paused && sec > 0) {
        final mot = coach?.tick(sec, meters, wBpm);
        if (mot != null) voice.say(mot);
      }
      watchLive(meters / 1000, sec);
      liveActUpdate(meters / 1000, sec, paused: paused, elev: elevGain.round());
      if (wBpm > 0 && sec % 5 == 0) hrs.add(wBpm);
      if (last != null && sec - lastSurf >= 20) {
        lastSurf = sec;
        surfaceAt(Pt(last!.latitude, last!.longitude)).then((v) {
          if (v != null && mounted && v != surface) setState(() => surface = v);
        });
      }
      if (sec % 60 == 1 && sec != lastBg) {
        lastBg = sec;
        readGlucose().then((g) {
          if (g != null && mounted) setState(() {});
        });
      }
      if (sec > 0 && sec % 10 == 0 && sec != lastShare) {
        lastShare = sec;
        shareAndListen();
      }
    });
  }

  /// Position avant le départ, pour que la carte soit déjà centrée sur le coureur (ne compte pas dans la course)
  Future<void> centrer() async {
    try {
      final perm = await Geolocator.checkPermission();
      if (perm != LocationPermission.always && perm != LocationPermission.whileInUse) return; // demandée au départ
      final v = await Geolocator.getLastKnownPosition();
      if (v != null && mounted && trail.isEmpty) setState(() => depart = Pt(v.latitude, v.longitude));
      final p = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 10)));
      if (mounted && trail.isEmpty) setState(() => depart = Pt(p.latitude, p.longitude));
    } catch (_) {}
  }

  Future<void> startTracking() async {
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        if (mounted) setState(() => gpsError = 'Autorise la localisation dans les réglages du téléphone pour suivre ta sortie.');
        return;
      }
      sw.start();
      final LocationSettings settings = defaultTargetPlatform == TargetPlatform.iOS
          ? AppleSettings(accuracy: Prefs.batterySaver.value ? LocationAccuracy.high : LocationAccuracy.bestForNavigation, activityType: ActivityType.fitness, distanceFilter: Prefs.batterySaver.value ? 8 : 2, pauseLocationUpdatesAutomatically: false, showBackgroundLocationIndicator: true, allowBackgroundLocationUpdates: true)
          : AndroidSettings(
              accuracy: Prefs.batterySaver.value ? LocationAccuracy.high : LocationAccuracy.best,
              distanceFilter: Prefs.batterySaver.value ? 8 : 2,
              intervalDuration: Duration(seconds: Prefs.batterySaver.value ? 3 : 1),
              foregroundNotificationConfig: const ForegroundNotificationConfig(notificationTitle: 'Porce\u2019run', notificationText: 'Suivi de ta sortie en cours', enableWakeLock: true),
            );
      sub = Geolocator.getPositionStream(locationSettings: settings).listen(onPos, onError: (_) {
        if (mounted) setState(() => gpsError = 'Signal GPS perdu.');
      });
    } catch (e) {
      if (mounted) setState(() => gpsError = 'GPS indisponible : $e');
    }
  }

  void autoPauseCheck(Position p) {
    if (!Prefs.autoPause.value || (coach?.intervalles ?? false)) return;
    final v = p.speed < 0 ? 0.0 : p.speed;
    if (!paused) {
      if (v < 0.7) {
        slowSince ??= DateTime.now();
        if (DateTime.now().difference(slowSince!).inSeconds >= 6) togglePause(auto: true);
      } else {
        slowSince = null;
      }
    } else if (autoPaused) {
      if (v > 1.2) {
        fastFixes++;
        if (fastFixes >= 2) togglePause(auto: true);
      } else {
        fastFixes = 0;
      }
    }
  }

  void onPos(Position p) {
    if (p.accuracy > 35) return;
    if (started) autoPauseCheck(p);
    if (paused) return;
    lastFixAt = DateTime.now();
    final l = last;
    if (l != null) {
      final d = Geolocator.distanceBetween(l.latitude, l.longitude, p.latitude, p.longitude);
      if (d > 1 && d < 120) meters += d;
    }
    last = p;
    final here = Pt(p.latitude, p.longitude);
    trail.add(here);
    trailAT.add([p.altitude.round(), sw.elapsed.inSeconds]);
    while (meters >= (splits.length + 1) * 1000) {
      splits.add(sw.elapsed.inSeconds - splits.fold<int>(0, (a, b) => a + b));
    }
    if (p.altitude != 0) {
      final la = lastAlt;
      if (la == null) {
        lastAlt = p.altitude;
      } else if ((p.altitude - la).abs() >= 2) {
        if (p.altitude > la) elevGain += p.altitude - la;
        lastAlt = p.altitude;
      }
    }
    final k = (meters / 1000).floor();
    if (k > lastKmSaid && sw.elapsed.inSeconds > 0) {
      lastKmSaid = k;
      final pace = sw.elapsed.inSeconds / (meters / 1000);
      final rest = widget.run.km > 0 ? widget.run.km - meters / 1000 : 0.0;
      if (!(coach?.intervalles ?? false)) voice.say('$k kilomètre${k > 1 ? 's' : ''}. Allure ${paceWords(pace)}.${rest > 0.2 ? ' Encore ${rest.toStringAsFixed(1).replaceAll('.', ',')} kilomètres.' : ''} ${_mots[k % _mots.length]}');
    }
    final g = guide;
    if (g != null) {
      alongM = g.along(here);
      final t = g.nextTurn(alongM);
      if (t != null) {
        final dist = t.alongM - alongM;
        final dir = t.left ? 'à gauche' : 'à droite';
        wTurnLeft = t.left;
        wTurnDist = dist;
        wTurnText = dist < 30 ? 'Tourne $dir' : 'Dans ${(dist / 10).round() * 10} m';
        if (dist <= 110 && dist > 40 && turnSaid100 != t.index) {
          turnSaid100 = t.index;
          voice.say('Dans ${(dist / 10).round() * 10} mètres, tournez $dir.');
          notifyTurn('Dans ${(dist / 10).round() * 10} m, tourne $dir');
        } else if (dist <= 30 && turnSaid25 != t.index) {
          turnSaid25 = t.index;
          voice.say('Tournez $dir.');
          notifyTurn('Tourne $dir maintenant', now: true);
        }
      }
      final c = montees;
      if (c != null) {
        if (!resumeDit) {
          resumeDit = true;
          if (alongM < 400) voice.say(c.resume);
        }
        final mot = c.tick(alongM);
        if (mot != null) voice.say(mot);
      }
    }
    if (mounted) {
      setState(() {
        gpsError = null;
        speed = p.speed < 0 ? 0 : p.speed * 3.6;
      });
    }
  }

  void togglePause({bool auto = false}) {
    setState(() {
      paused = !paused;
      autoPaused = auto && paused;
      slowSince = null;
      fastFixes = 0;
      lastFixAt = DateTime.now();
      if (auto) voice.say(paused ? 'Pause automatique' : 'C\u2019est reparti');
      if (paused) {
        sw.stop();
        last = null;
        speed = 0;
      } else {
        sw.start();
      }
    });
    liveActUpdate(meters / 1000, sw.elapsed.inSeconds, paused: paused, force: true, elev: elevGain.round());
  }

  void finish() {
    onWatchStop = null;
    watchStop();
    liveActEnd();
    stopSharing().catchError((_) {});
    timer?.cancel();
    sub?.cancel();
    voice.stop();
    sw.stop();
    Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => ResultScreen(km: km, seconds: sw.elapsed.inSeconds, runId: widget.run.id, trail: List<Pt>.from(trail), at: List<List<num>>.from(trailAT), splits: List<int>.from(splits), hrs: List<int>.from(hrs), elev: elevGain)));
  }

  @override
  void dispose() {
    ouverts--;
    cielPause--;
    timer?.cancel();
    sub?.cancel();
    voice.stop();
    RadioPlayer.I.stop();
    liveActEnd();
    super.dispose();
  }

  /// Étape en cours de la séance du coach
  Widget coachCard() {
    final c = coach;
    if (c == null) return const SizedBox();
    final e = c.etape, r = c.reste(sec);
    final apres = e != null && c.i + 1 < c.etapes.length ? nomEtape(c.etapes[c.i + 1]) : null;
    final rapide = e != null && (e.type == 'vite' || e.type == 'cote' || e.type == 'soutenu');
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(8, 6, 14, 6),
      decoration: BoxDecoration(color: kAsphalt, borderRadius: BorderRadius.circular(20)),
      child: Row(children: [
        RobotCoach(hauteur: 62, content: c.fini),
        const SizedBox(width: 8),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(c.fini ? 'Séance terminée, bravo !' : e == null ? 'Prêt ?' : nomEtape(e), style: TextStyle(color: rapide ? kYellow : Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
            Text(apres != null ? 'Ensuite : $apres' : c.fini ? 'Finis en marchant' : 'Objectif : ${km1(c.seance.km)} km', style: const TextStyle(color: Colors.white70, fontSize: 13)),
          ]),
        ),
        if (e != null && e.duree > 0) Text(fmtTime(r), style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w800)),
      ]),
    );
  }

  Widget turnCard(double pace) {
    final g = guide;
    if (g == null || last == null) return const SizedBox();
    final t = g.nextTurn(alongM);
    final restM = math.max(0.0, g.cum.last - alongM);
    final left = t?.left ?? false;
    final dist = t == null ? restM : t.alongM - alongM;
    final secs = pace > 0 ? (dist / 1000 * pace).round() : 0;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: kAsphalt, borderRadius: BorderRadius.circular(20), boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 14, offset: Offset(0, 6))]),
      child: Row(children: [
        Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(color: kYellow, borderRadius: BorderRadius.circular(16)),
          child: Icon(t == null ? Icons.flag : (t.sharp ? (left ? Icons.u_turn_left : Icons.u_turn_right) : (left ? Icons.turn_left : Icons.turn_right)), size: 36, color: kAsphalt),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(t == null ? 'Arrivée dans ${dist.round()} m' : 'Dans ${dist.round()} m · ${left ? 'à gauche' : 'à droite'}', style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
            Text(pace > 0 ? 'soit ${fmtTime(secs)} à ton allure · reste ${km1(restM / 1000)} km' : 'reste ${km1(restM / 1000)} km', style: const TextStyle(color: Colors.white70, fontSize: 13)),
          ]),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pace = km > 0.05 ? sec / km : 0.0;
    final solo = widget.run.km <= 0;
    final prog = solo ? 0.0 : (km / widget.run.km).clamp(0.0, 1.0);
    final others = widget.run.ids.map((i) => people[i]).whereType<Profile>().where((p) => p.id != me?.id).toList();
    final here = last != null ? Pt(last!.latitude, last!.longitude) : (trail.isNotEmpty ? trail.last : depart);
    return Scaffold(
      appBar: AppBar(title: Text(widget.title ?? (solo ? 'Sortie libre' : 'Sortie en direct'), style: const TextStyle(fontWeight: FontWeight.w700)), actions: [
        ValueListenableBuilder<String?>(
          valueListenable: RadioPlayer.I.now,
          builder: (_, n, __) => IconButton(tooltip: 'Radio', onPressed: () => showRadioSheet(context), icon: Icon(n == null ? Icons.radio_outlined : Icons.radio, color: n == null ? null : kOrange)),
        ),
        IconButton(tooltip: 'Guidage vocal', onPressed: () => setState(() {
          voice.enabled = !voice.enabled;
          if (!voice.enabled) voice.stop();
        }), icon: Icon(voice.enabled ? Icons.volume_up : Icons.volume_off)),
      ]),
      body: Stack(children: [
        Padding(
          padding: const EdgeInsets.all(20),
          child: Column(children: [
            turnCard(pace),
            coachCard(),
            // la carte prend toute la place libre
            Expanded(child: Stack(fit: StackFit.expand, children: [
            RouteMap(points: route, relief: relief, trail: trail, me: here, height: double.infinity, live: true, speedKmh: speed, others: [for (final p in liveOthers) (p.pt, people[p.userId]?.prenom ?? '?')]),
            if (started && montees?.affiche(alongM) != null)
              Positioned(
                left: 8,
                top: surface == null ? 8 : 42,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(color: const Color(0xFFC2410C), borderRadius: BorderRadius.circular(20)),
                  child: Text(montees!.affiche(alongM)!, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 14)),
                ),
              ),
            if (surface != null)
              Positioned(
                left: 8,
                top: 8,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(color: Colors.black.withValues(alpha: .65), borderRadius: BorderRadius.circular(20)),
                  child: Text(surface!, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13)),
                ),
              ),
            ])),
            if (gpsError != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(gpsError!, textAlign: TextAlign.center, style: const TextStyle(color: kOrange))),
            if (trail.isEmpty && started && gpsError == null)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                  SizedBox(width: 8),
                  Text('Recherche du GPS…', style: TextStyle(color: kMuted, fontWeight: FontWeight.w600)),
                ]),
              ),
            ValueListenableBuilder<Glucose?>(
              valueListenable: glucoseNow,
              builder: (_, g, __) => g == null || g.minutes > 15
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        const Icon(Icons.water_drop, color: Color(0xFFD42F2F), size: 20),
                        const SizedBox(width: 6),
                        Text(g.label, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                        Text('  mg/dL · il y a ${g.minutes} min', style: const TextStyle(color: kMuted)),
                      ]),
                    ),
            ),
            const SizedBox(height: 10),
            Text(km2(km), style: const TextStyle(fontSize: 48, fontWeight: FontWeight.w800, height: 1)),
            const Text('kilomètres', style: TextStyle(color: kMuted)),
            const SizedBox(height: 10),
            Row(children: [
              Stat(fmtTime(sec), 'Temps'),
              const SizedBox(width: 10),
              Stat(pace == 0 ? "-'--" : fmtPace(pace), 'Allure /km'),
              const SizedBox(width: 10),
              Stat(km1(speed), 'km/h'),
            ]),
            if (!solo) ...[
            const SizedBox(height: 14),
            ClipRRect(borderRadius: BorderRadius.circular(6), child: LinearProgressIndicator(value: prog, minHeight: 10, color: kYellow, backgroundColor: Colors.black12)),
            const SizedBox(height: 6),
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Text('${(prog * 100).round()} % du parcours', style: const TextStyle(fontSize: 12, color: kMuted)),
              Text('reste ${km1(math.max(0.0, widget.run.km - km))} km', style: const TextStyle(fontSize: 12, color: kMuted)),
            ]),
            ],
            if (widget.startAt != null && others.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('Avec toi : ${others.map((o) => o.prenom).join(', ')}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
            const SizedBox(height: 12),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              IconButton.filled(
                style: IconButton.styleFrom(backgroundColor: kYellow, foregroundColor: kAsphalt, minimumSize: const Size(72, 72)),
                iconSize: 36,
                onPressed: () => togglePause(),
                icon: Icon(paused ? Icons.play_arrow : Icons.pause),
              ),
              const SizedBox(width: 20),
              OutlinedButton(
                style: OutlinedButton.styleFrom(foregroundColor: kOrange, side: const BorderSide(color: kOrange), padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16)),
                onPressed: finish,
                child: const Text('Terminer', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
            ]),
            const SizedBox(height: 8),
          ]),
        ),
        // compte à rebours en bas : la carte reste visible au-dessus
        if (cd > 0)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              height: math.max(270.0, MediaQuery.sizeOf(context).height * .42),
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
              alignment: Alignment.center,
              decoration: const BoxDecoration(color: Color(0xFF2A2D32), borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(widget.run.ids.length > 1 && widget.run.id.isNotEmpty ? 'Départ dans' : 'Prêt ? Départ dans', style: const TextStyle(color: Colors.white, fontSize: 20)),
                Text('$cd', style: TextStyle(color: kYellow, fontSize: 120, fontWeight: FontWeight.w800, height: 1.1)),
                Text(widget.run.id.isEmpty ? 'Range ton téléphone, le GPS démarre tout seul' : 'Tout le monde part en même temps', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
              ]),
            ),
          ),
      ]),
    );
  }
}

class ResultScreen extends StatelessWidget {
  const ResultScreen({super.key, required this.km, required this.seconds, this.runId = '', this.trail = const [], this.at = const [], this.splits = const [], this.hrs = const [], this.elev = 0});
  final List<Pt> trail;
  final List<List<num>> at;

  Future<void> done(BuildContext context, bool priv, {bool parcours = false}) async {
            final before = km >= 0.2 ? await unlockedBefore() : null;
            var saved = false;
            if (km >= 0.2) {
              try {
                final enLigne = await saveActivity(km, seconds, runId, priv: priv, trail: trail, at: at, splits: splits, hrs: hrs, elev: elev);
                saved = true;
                if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(enLigne ? 'Course enregistrée ✅' : 'Pas de réseau : ta course est gardée sur ton téléphone et partira toute seule.'), duration: Duration(seconds: enLigne ? 2 : 6)));
                await addKmToShoe(resultShoe, km);
              } catch (_) {
                if (!saved) {
                  if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Course non enregistrée. Réessaie.')));
                  return; // on reste sur cet écran pour ne pas perdre la course
                }
              }
            }
            if (saved && context.mounted) await showNewBadges(context, before);
            if (parcours && context.mounted) await askSaveParcours(context, km, trail);
            if (!parcours && context.mounted && runId.isEmpty && trail.length > 10 && km >= 0.5) {
              final share = await showDialog<bool>(
                context: context,
                builder: (c) => AlertDialog(
                  title: const Text('Partager ce parcours ?'),
                  content: const Text('Ajoute-le dans les Parcours du village : tout le monde pourra le courir, le noter et dire s\u2019il est facile ou difficile.'),
                  actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Non merci')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Oui, partager'))],
                ),
              );
              if (share == true && context.mounted) await askSaveParcours(context, km, trail);
            }
            // course de groupe : photo de groupe dans la discussion de la course
            var groupPhoto = false;
            final grp = runId.isNotEmpty && runs.any((r) => r.id == runId && r.count > 1);
            if (context.mounted && grp && saved && Prefs.groupPhoto.value) {
              final yes = await showDialog<bool>(
                context: context,
                builder: (c) => AlertDialog(
                  title: const Text('Photo de groupe ? 📸'),
                  content: const Text('Elle sera partagée dans la discussion de la sortie, avec tous les inscrits.'),
                  actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Non merci')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Prendre la photo'))],
                ),
              );
              if (yes == true && context.mounted) {
                final u = await pickChatPhoto(context);
                if (u != null) {
                  try {
                    await sb.from('run_messages').insert({'run_id': runId, 'body': u});
                    groupPhoto = true;
                    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Photo de groupe envoyée 🎉')));
                  } catch (_) {
                    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Photo non envoyée.')));
                  }
                }
              }
            }
            if (context.mounted && km >= 0.2 && !priv && !groupPhoto) {
              final ph = await showDialog<bool>(
                context: context,
                builder: (c) => AlertDialog(
                  title: const Text('Ajouter une photo ? 📸'),
                  content: const Text('Elle partira avec ta sortie dans le Fil.'),
                  actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Non merci')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Oui'))],
                ),
              );
              if (ph == true && context.mounted) await sharePost(context);
            }
            if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
  }
  final List<int> splits;
  final List<int> hrs;
  final double elev;
  final double km;
  final int seconds;
  final String runId;
  @override
  Widget build(BuildContext context) {
    final pace = km > 0 ? seconds / km : 0.0;
    final level = km < 0.3 ? '—' : levelFromPace(pace);
    return Scaffold(
      appBar: AppBar(automaticallyImplyLeading: false, title: const Text('Résultat')),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        const Text('Bien joué !', style: TextStyle(fontSize: 32, fontWeight: FontWeight.w800)),
        const SizedBox(height: 14),
        Row(children: [Stat('${km1(km)} km', 'Distance'), const SizedBox(width: 10), Stat(fmtTime(seconds), 'Temps'), const SizedBox(width: 10), Stat(fmtPace(pace), 'Allure /km')]),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(color: kAsphalt, borderRadius: BorderRadius.circular(24)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('TON NIVEAU', style: TextStyle(color: kYellow, fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 1.2)),
            const SizedBox(height: 6),
            Text(level, style: const TextStyle(color: Colors.white, fontSize: 32, fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            const Text('Calculé sur l\'allure moyenne de cette sortie.', style: TextStyle(color: Colors.white70)),
          ]),
        ),
        if (km >= 0.2) const ShoePicker(),
        const SizedBox(height: 20),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: kYellow, foregroundColor: const Color(0xFF1B1B1B), padding: const EdgeInsets.symmetric(vertical: 16), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
          onPressed: () => done(context, false),
          child: Text(km >= 0.2 ? 'Enregistrer et publier dans le Fil' : 'Terminer', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        ),
        if (km >= 0.2)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
              onPressed: () => done(context, true),
              icon: const Icon(Icons.lock_outline),
              label: const Text('Enregistrer pour moi seulement', style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ),
        if (trail.length > 10 && km >= 0.5)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(foregroundColor: kYellow, side: BorderSide(color: kYellow), padding: const EdgeInsets.symmetric(vertical: 14), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
              onPressed: () => done(context, false, parcours: true),
              icon: const Icon(Icons.route),
              label: const Text('Publier la course et partager le parcours', style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ),
        TextButton(
          onPressed: () async {
            final ok = km < 0.2 ||
                await showDialog<bool>(
                      context: context,
                      builder: (c) => AlertDialog(
                        title: const Text('Effacer cette course ?'),
                        content: Text('Tes ${km1(km)} km seront perdus.'),
                        actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Garder')), FilledButton(style: FilledButton.styleFrom(backgroundColor: kOrange), onPressed: () => Navigator.pop(c, true), child: const Text('Effacer'))],
                      ),
                    ) ==
                    true;
            if (ok && context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
          },
          child: const Text('Ne pas enregistrer', style: TextStyle(color: kOrange)),
        ),
      ]),
    );
  }
}

/// Renvoie true si la sortie a été publiée
Future<bool> ouvreProposition(BuildContext context, bool evenement) async =>
    await Navigator.push<bool>(context, MaterialPageRoute(builder: (ctx) => Scaffold(appBar: AppBar(), body: SchedulePage(asEvent: evenement, onPublished: () => Navigator.pop(ctx, true))))) ?? false;

class SchedulePage extends StatefulWidget {
  const SchedulePage({super.key, required this.onPublished, this.edit, this.asEvent = false});
  final bool asEvent;
  final VoidCallback onPublished;
  final Run? edit;
  @override
  State<SchedulePage> createState() => _SchedulePageState();
}

class _SchedulePageState extends State<SchedulePage> {
  static const months = ['JAN', 'FÉV', 'MAR', 'AVR', 'MAI', 'JUN', 'JUL', 'AOÛ', 'SEP', 'OCT', 'NOV', 'DÉC'];
  static const monthsLong = ['janvier', 'février', 'mars', 'avril', 'mai', 'juin', 'juillet', 'août', 'septembre', 'octobre', 'novembre', 'décembre'];
  static const daysLong = ['lundi', 'mardi', 'mercredi', 'jeudi', 'vendredi', 'samedi', 'dimanche'];
  DateTime date = DateTime.now().add(const Duration(days: 5));
  TimeOfDay from = const TimeOfDay(hour: 9, minute: 0);
  TimeOfDay to = const TimeOfDay(hour: 12, minute: 0);
  List<Pt> pts = [];
  String? gpxText;
  String gpxName = '';
  String level = 'Tous niveaux';
  double kmManual = 10;
  final lieu = TextEditingController();
  final desc = TextEditingController();
  final eventName = TextEditingController();
  late bool isEvent = widget.asEvent || widget.edit?.event != null;
  bool publishing = false;

  /// Haut de la fourchette ; null : distance unique
  double? kmHaut;

  @override
  void initState() {
    super.initState();
    final e = widget.edit;
    if (e != null) {
      eventName.text = e.event ?? '';
      date = e.date;
      final m = RegExp(r'(\d{1,2})h(\d{2})?').allMatches(e.slot).toList();
      if (m.isNotEmpty) from = TimeOfDay(hour: int.parse(m[0].group(1)!), minute: int.parse(m[0].group(2) ?? '0'));
      if (m.length > 1) to = TimeOfDay(hour: int.parse(m[1].group(1)!), minute: int.parse(m[1].group(2) ?? '0'));
      level = e.level.isEmpty ? 'Tous niveaux' : e.level;
      kmManual = e.km <= 0 ? 10 : e.km.roundToDouble();
      kmHaut = e.kmMax;
      lieu.text = e.lieu ?? '';
      desc.text = e.description ?? '';
      routeFor(e.id).then((v) {
        if (mounted && v.length > 1 && pts.isEmpty) setState(() {
          pts = v;
          gpxName = 'le tracé actuel';
        });
      });
    }
  }

  bool fromLib = false;
  Future<void> pickParcours() async {
    final l = await loadParcours();
    if (!mounted) return;
    if (l.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Aucun parcours enregistré pour l\u2019instant.')));
      return;
    }
    final p = await showModalBottomSheet<Parcours>(
      context: context,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * .7),
          child: ListView(shrinkWrap: true, children: [
            const Padding(padding: EdgeInsets.all(16), child: Text('Parcours du village', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700))),
            for (final x in l)
              ListTile(
                leading: const Icon(Icons.route),
                title: Text(x.name),
                subtitle: Text('${km1(x.km)} km'),
                onTap: () => Navigator.pop(c, x),
              ),
          ]),
        ),
      ),
    );
    if (p == null || p.pts.length < 2) return;
    final b = StringBuffer('<?xml version="1.0" encoding="UTF-8"?><gpx version="1.1" creator="Porcerun"><trk><name>${p.name}</name><trkseg>');
    for (final q in p.pts) {
      b.write('<trkpt lat="${q.lat}" lon="${q.lon}"></trkpt>');
    }
    b.write('</trkseg></trk></gpx>');
    setState(() {
      pts = p.pts;
      gpxText = b.toString();
      gpxName = p.name;
      fromLib = true;
    });
  }

  Future<void> pickGpx() async {
    fromLib = false;
    try {
      final res = await FilePicker.platform.pickFiles(type: FileType.any, withData: true);
      if (res == null || res.files.isEmpty) return;
      final f = res.files.single;
      final bytes = f.bytes;
      if (bytes == null) return;
      final text = utf8.decode(bytes, allowMalformed: true);
      final p = parseGpx(text);
      if (p.length < 2) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Ce fichier ne contient pas de tracé GPX.')));
        return;
      }
      setState(() {
        pts = p;
        gpxText = text;
        gpxName = f.name;
      });
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Import impossible : $e')));
    }
  }

  String t(TimeOfDay x) => '${x.hour}h${x.minute == 0 ? '' : x.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final dl = '${daysLong[date.weekday - 1]} ${date.day} ${monthsLong[date.month - 1]}';
    return ListView(padding: const EdgeInsets.all(20), children: [
      Container(width: 48, height: 6, decoration: BoxDecoration(color: kYellow, borderRadius: BorderRadius.circular(3))),
      const SizedBox(height: 12),
      Text(widget.edit == null ? (isEvent ? 'Créer un événement' : 'Programmer une sortie') : 'Modifier la sortie', style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        value: isEvent,
        onChanged: (v) => setState(() => isEvent = v),
        title: const Text('🎉 C\u2019est un événement', style: TextStyle(fontWeight: FontWeight.w700)),
        subtitle: const Text('Sortie nocturne, run de Noël, sortie spéciale… mise en avant pour tout le monde'),
      ),
      if (isEvent)
        TextField(
          controller: eventName,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(prefixIcon: Icon(Icons.celebration, color: kYellow), labelText: 'Nom de l\u2019événement', hintText: 'Ex. Sortie nocturne à la frontale'),
        ),
      const SizedBox(height: 16),
      ListTile(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        leading: const Icon(Icons.event),
        title: Text(dl),
        subtitle: const Text('Date'),
        onTap: () async {
          final d = await pickDate(context, date);
          if (d != null) setState(() => date = d);
        },
      ),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(
          child: ListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            title: Text(t(from)),
            subtitle: const Text('De'),
            onTap: () async {
              final x = await pickTime(context, from);
              if (x != null) setState(() => from = x);
            },
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: ListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            title: Text(t(to)),
            subtitle: const Text('À'),
            onTap: () async {
              final x = await pickTime(context, to);
              if (x != null) setState(() => to = x);
            },
          ),
        ),
      ]),
      const SizedBox(height: 8),
      PlaceField(controller: lieu, label: 'Lieu de départ (ex. place de l\u2019église)'),
      const SizedBox(height: 8),
      TextField(
        controller: desc,
        maxLines: 3,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(prefixIcon: const Icon(Icons.notes, color: kOrange), labelText: 'Description (facultatif)', hintText: 'Ex. sortie tranquille, on attend tout le monde', border: UnderlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none)),
      ),
      const SizedBox(height: 14),
      WeatherCard(date: date, slot: '${t(from)} – ${t(to)}', title: 'Météo prévue sur ce créneau'),
      const SizedBox(height: 14),
      const Text('Tracé', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
      const SizedBox(height: 8),
      if (pts.length > 1) ...[
        RouteMap(points: pts, height: 200),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(child: Text('${km1(lengthKm(pts))} km calculés depuis $gpxName', style: const TextStyle(color: kMuted))),
          TextButton(onPressed: pickGpx, child: const Text('Changer')),
        ]),
      ] else
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Glass(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Column(children: [
              Row(children: [
                const Icon(Icons.straighten, color: kOrange),
                const SizedBox(width: 10),
                Expanded(child: Text(kmHaut == null ? 'Distance' : 'Au moins', style: const TextStyle(fontWeight: FontWeight.w600))),
                IconButton(tooltip: 'Moins', onPressed: kmManual > 1 ? () => setState(() => kmManual -= 1) : null, icon: const Icon(Icons.remove_circle_outline)),
                Text('${kmManual.round()} km', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
                IconButton(
                  tooltip: 'Plus',
                  onPressed: kmManual < 50
                      ? () => setState(() {
                            kmManual += 1;
                            if (kmHaut != null && kmHaut! <= kmManual) kmHaut = kmManual + 1;
                          })
                      : null,
                  icon: const Icon(Icons.add_circle_outline),
                ),
              ]),
              if (kmHaut != null)
                Row(children: [
                  const SizedBox(width: 34),
                  const Expanded(child: Text('Au plus', style: TextStyle(fontWeight: FontWeight.w600))),
                  IconButton(tooltip: 'Moins au plus', onPressed: kmHaut! > kmManual + 1 ? () => setState(() => kmHaut = kmHaut! - 1) : null, icon: const Icon(Icons.remove_circle_outline)),
                  Text('${kmHaut!.round()} km', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
                  IconButton(tooltip: 'Plus au plus', onPressed: kmHaut! < 60 ? () => setState(() => kmHaut = kmHaut! + 1) : null, icon: const Icon(Icons.add_circle_outline)),
                ]),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                tileColor: Colors.transparent,
                activeTrackColor: kYellow,
                value: kmHaut != null,
                onChanged: (v) => setState(() => kmHaut = v ? kmManual + 2 : null),
                title: const Text('Mettre une fourchette', style: TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text(kmHaut == null ? 'Par exemple de 7 à 9 km' : 'Affiché : ${kmManual.round()} à ${kmHaut!.round()} km'),
              ),
            ]),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
            onPressed: pickGpx,
            icon: const Icon(Icons.upload_file),
            label: const Text('Importer un fichier GPX (facultatif)'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
            onPressed: pickParcours,
            icon: const Icon(Icons.route),
            label: const Text('Choisir un parcours déjà enregistré'),
          ),
        ]),
      const SizedBox(height: 14),
      const Text('Niveau', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
      const SizedBox(height: 8),
      Wrap(spacing: 8, children: [
        for (final l in ['Tous niveaux', 'Débutant', 'Intermédiaire', 'Confirmé'])
          ChoiceChip(label: Text(l), selected: level == l, selectedColor: kYellow, onSelected: (_) => setState(() => level = l)),
      ]),
      const SizedBox(height: 4),
      const SizedBox(height: 6),
      Text(const {
        'Tous niveaux': 'Ouvert à tout le monde, chacun à son rythme.',
        'Débutant': 'Allure plus lente que 7\'00 /km (moins de 8,5 km/h). 10 km en plus d\u20191 h 10.',
        'Intermédiaire': 'Allure entre 5\'45 et 7\'00 /km (8,5 à 10,5 km/h). 10 km en 58 min à 1 h 10.',
        'Confirmé': 'Allure plus rapide que 5\'45 /km (plus de 10,5 km/h). 10 km en moins de 58 min.',
      }[level] ?? '', style: const TextStyle(fontSize: 13, color: kMuted)),
      const SizedBox(height: 20),
      FilledButton(
        style: FilledButton.styleFrom(backgroundColor: kYellow, foregroundColor: const Color(0xFF1B1B1B), padding: const EdgeInsets.symmetric(vertical: 16), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
        onPressed: publishing ? null : () async {
          setState(() => publishing = true);
          try {
            final data = <String, dynamic>{
              'run_date': date.toIso8601String().substring(0, 10),
              'slot': '${t(from)} – ${t(to)}',
              'km': pts.length > 1 ? double.parse(lengthKm(pts).toStringAsFixed(1)) : kmManual,
              'gpx': gpxText,
              'level': level,
            };
            if (lieu.text.trim().isNotEmpty) data['lieu'] = lieu.text.trim();
            final texte = ecrisFourchette(kmManual, pts.length > 1 ? null : kmHaut, desc.text);
            if (texte != null) data['description'] = texte;
            data['event'] = isEvent && eventName.text.trim().isNotEmpty ? eventName.text.trim() : null;
            final e = widget.edit;
            if (e != null) {
              if (gpxText == null) data.remove('gpx');
              data['lieu'] = lieu.text.trim().isEmpty ? null : lieu.text.trim();
              data['description'] = texte;
              await sb.from('runs').update(data).eq('id', e.id);
              routeCache.remove(e.id);
              await loadAll();
              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Sortie modifiée')));
              Navigator.pop(context, true);
              return;
            }
            Map<String, dynamic> row;
            try {
              row = await sb.from('runs').insert(data).select().single();
            } catch (_) {
              data.remove('lieu');
              data.remove('description');
              data.remove('event');
              row = await sb.from('runs').insert(data).select().single();
            }
            await sb.from('registrations').insert({'run_id': row['id']});
            // le tracé GPX rejoint aussi la bibliothèque « Parcours du village »
            if (gpxText != null && pts.length > 1 && !fromLib) {
              try {
                final n = (gpxName.isEmpty ? 'Parcours' : gpxName).replaceAll(RegExp(r'\.gpx$', caseSensitive: false), '');
                await saveParcours(n, lengthKm(pts), pts);
              } catch (_) {}
            }
            await loadAll();
            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Sortie publiée !')));
            setState(() {
              pts = [];
              gpxText = null;
              publishing = false;
              desc.clear();
              lieu.clear();
              kmHaut = null;
            });
            widget.onPublished();
          } catch (e) {
            if (mounted) setState(() => publishing = false);
            if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erreur : $e')));
          }
        },
        child: Text(widget.edit == null ? 'Publier la sortie' : 'Enregistrer les modifications', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
      ),
    ]);
  }
}




// Carte « verre dépoli » : translucide, bord clair et ombre douce
/// Reflet de verre sur une couleur vive (bouton Courir)
LinearGradient glassTint(Color c) => LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color.lerp(c, Colors.white, .12)!, c, Color.lerp(c, Colors.black, .06)!], stops: const [0, .5, 1]);

/// Barre du bas en verre : elle flotte, et la page passe floutée derrière
class GlassBar extends StatelessWidget {
  const GlassBar({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final dark = isDark(context);
    final safe = MediaQuery.viewPaddingOf(context).bottom;
    final solid = MediaQuery.highContrastOf(context); // réglage « augmenter le contraste » du téléphone
    final r = BorderRadius.circular(32);
    return Padding(
      padding: EdgeInsets.fromLTRB(12, 0, 12, math.max(10, safe - 12)),
      child: DecoratedBox(
        decoration: BoxDecoration(borderRadius: r, boxShadow: [BoxShadow(color: dark ? const Color(0x80000000) : const Color(0x29000000), blurRadius: 24, offset: const Offset(0, 8))]),
        child: ClipRRect(
          borderRadius: r,
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 24, sigmaY: 24),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: r,
                border: Border.all(color: dark ? const Color(0x4DFFFFFF) : const Color(0xE6FFFFFF), width: 1.2),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: solid
                      ? (dark ? const [Color(0xFF1A1D22), Color(0xFF1A1D22)] : const [Colors.white, Colors.white])
                      : (dark ? const [Color(0xB3353B45), Color(0xA614171B)] : const [Color(0xD1FFFFFF), Color(0x9EFFFFFF)]),
                ),
              ),
              child: MediaQuery.removePadding(context: context, removeBottom: true, child: child),
            ),
          ),
        ),
      ),
    );
  }
}

class Glass extends StatelessWidget {
  const Glass({super.key, required this.child, this.radius = 20, this.padding = const EdgeInsets.all(16)});
  final Widget child;
  final double radius;
  final EdgeInsetsGeometry padding;
  @override
  Widget build(BuildContext context) {
    return BordCiel(child: Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          // reflet en haut à gauche ; assez opaque pour que le texte reste net
          colors: isDark(context) ? (Prefs.nouvelleVue.value ? const [Color(0xE6262E3D), Color(0xE6151A25)] : const [Color(0xD6343A44), Color(0xD61A1D22)]) : const [Color(0xF7FFFFFF), Color(0xCCFFFFFF)],
        ),
        border: Border.all(color: isDark(context) ? const Color(0x3DFFFFFF) : Colors.white, width: 1.2),
        boxShadow: [
          BoxShadow(color: isDark(context) ? const Color(0x66000000) : const Color(0x14000000), blurRadius: 14, offset: const Offset(0, 4)),
          BoxShadow(color: isDark(context) ? const Color(0x14FFFFFF) : const Color(0xCCFFFFFF), blurRadius: 1, offset: const Offset(0, -1)),
        ],
      ),
      child: Material(type: MaterialType.transparency, child: Padding(padding: padding, child: child)),
    ));
  }
}


// Effet « ressort » : la carte s'enfonce légèrement quand on appuie dessus
class Bounce extends StatefulWidget {
  const Bounce({super.key, required this.child, this.onTap});
  final Widget child;
  final VoidCallback? onTap;
  @override
  State<Bounce> createState() => _BounceState();
}

class _BounceState extends State<Bounce> {
  bool down = false;
  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => setState(() => down = true),
      onPointerUp: (_) => setState(() => down = false),
      onPointerCancel: (_) => setState(() => down = false),
      // un bouton à l'intérieur de la carte garde la priorité sur l'appui de la carte
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedScale(scale: down ? .96 : 1, duration: const Duration(milliseconds: 140), curve: Curves.easeOut, child: widget.child),
      ),
    );
  }
}


// Sélecteurs de date et d'heure natifs : roue iPhone sur iOS, cadran Android sur Android
Future<T?> _iosSheet<T>(BuildContext context, Widget picker, T Function() result) {
  return showModalBottomSheet<T>(
    context: context,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (c) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Annuler')),
          TextButton(onPressed: () => Navigator.pop(c, result()), child: const Text('OK', style: TextStyle(fontWeight: FontWeight.w800))),
        ]),
        SizedBox(height: 220, child: picker),
      ]),
    ),
  );
}

Future<DateTime?> pickDate(BuildContext context, DateTime initial) {
  final now = DateTime.now();
  final first = DateTime(now.year, now.month, now.day);
  if (defaultTargetPlatform == TargetPlatform.iOS) {
    var v = initial;
    return _iosSheet<DateTime>(
      context,
      CupertinoDatePicker(mode: CupertinoDatePickerMode.date, initialDateTime: initial, minimumDate: first, maximumDate: now.add(const Duration(days: 365)), onDateTimeChanged: (d) => v = d),
      () => v,
    );
  }
  return showDatePicker(context: context, initialDate: initial, firstDate: first, lastDate: now.add(const Duration(days: 365)));
}

Future<TimeOfDay?> pickTime(BuildContext context, TimeOfDay initial) {
  if (defaultTargetPlatform == TargetPlatform.iOS) {
    var v = initial;
    final base = DateTime(2026, 1, 1, initial.hour, initial.minute);
    return _iosSheet<TimeOfDay>(
      context,
      CupertinoDatePicker(mode: CupertinoDatePickerMode.time, use24hFormat: true, minuteInterval: 5, initialDateTime: base.subtract(Duration(minutes: base.minute % 5)), onDateTimeChanged: (d) => v = TimeOfDay(hour: d.hour, minute: d.minute)),
      () => v,
    );
  }
  return showTimePicker(context: context, initialTime: initial, builder: (c, child) => MediaQuery(data: MediaQuery.of(c).copyWith(alwaysUse24HourFormat: true), child: child!));
}


// ---------------------------------------------------------------------------
// Discussion de groupe d'une course
// ---------------------------------------------------------------------------

class RunChatScreen extends StatefulWidget {
  const RunChatScreen({super.key, required this.run});
  final Run run;
  @override
  State<RunChatScreen> createState() => _RunChatScreenState();
}

class _RunChatScreenState extends State<RunChatScreen> {
  final ctrl = TextEditingController();
  final scroll = ScrollController();
  Timer? poll;
  List<Bubble> msgs = [];
  String? error;
  String get key => 'run:${widget.run.id}';

  @override
  void initState() {
    super.initState();
    openChat = key;
    load();
    poll = Timer.periodic(const Duration(seconds: 3), (_) => load());
  }

  void toBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (scroll.hasClients) scroll.animateTo(scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    });
  }

  Future<void> load() async {
    try {
      final rows = await sb.from('run_messages').select().eq('run_id', widget.run.id).order('created_at', ascending: true);
      final list = <Bubble>[
        for (final m in rows) if (!bloques.contains('${m['user_id']}')) Bubble(text: '${m['body']}', mine: m['user_id'] == me?.id, at: DateTime.parse('${m['created_at']}').toLocal(), sender: people[m['user_id']]),
      ];
      final grew = list.length != msgs.length;
      if (mounted) setState(() {
        msgs = list;
        error = null;
      });
      if (grew) toBottom();
      markRead(key);
    } catch (e) {
      if (mounted) setState(() => error = 'Discussion indisponible pour le moment.');
    }
  }

  Future<void> send(String t) async {
    t = t.trim();
    if (t.isEmpty) return;
    ctrl.clear();
    setState(() => msgs = [...msgs, Bubble(text: t, mine: true, at: DateTime.now(), sender: me)]);
    toBottom();
    try {
      await sb.from('run_messages').insert({'run_id': widget.run.id, 'body': t});
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Message non envoyé.')));
    }
  }

  @override
  void dispose() {
    if (openChat == key) openChat = null;
    poll?.cancel();
    ctrl.dispose();
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const quick = ['J\u2019arrive dans 5 min', 'Je suis en retard', 'Je suis au point de départ', 'Je ne pourrai pas venir'];
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(children: [
          Container(width: 38, height: 38, decoration: BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: [kYellow, Color(0xFFF59E0B)])), child: const Icon(Icons.directions_run, color: kAsphalt, size: 22)),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(widget.run.long, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17)), Text('${widget.run.count} inscrit${widget.run.count > 1 ? 's' : ''}', style: const TextStyle(fontSize: 12, color: kMuted))])),
        ]),
      ),
      body: Column(children: [
        Expanded(
          child: error != null
              ? Center(child: Text(error!, style: const TextStyle(color: kMuted)))
              : msgs.isEmpty
                  ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('Aucun message. Préviens les autres si tu es en retard !', textAlign: TextAlign.center, style: TextStyle(color: kMuted))))
                  : BubbleList(items: msgs, controller: scroll, showNames: true),
        ),
        SizedBox(
          height: 42,
          child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 10), children: [
            for (final q in quick) Padding(padding: const EdgeInsets.only(right: 6), child: ActionChip(label: Text(q), onPressed: () => send(q))),
          ]),
        ),
        Composer(ctrl: ctrl, onSend: send, hint: 'Message aux inscrits…', onPhoto: () async {
          final u = await pickChatPhoto(context);
          if (u != null) send(u);
        }),
      ]),
    );
  }
}


class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, this.icon, {super.key});
  final String text;
  final IconData icon;
  @override
  Widget build(BuildContext context) {
    return surDecor(context, Row(children: [
      Container(width: 4, height: 22, decoration: BoxDecoration(color: kYellow, borderRadius: BorderRadius.circular(2))),
      const SizedBox(width: 10),
      Icon(icon, size: 20, color: kYellow),
      const SizedBox(width: 8),
      Expanded(child: Text(text, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, letterSpacing: .2))),
    ]));
  }
}
