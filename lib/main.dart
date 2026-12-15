import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'weather.dart';
import 'social.dart';

const kYellow = Color(0xFFF5C518);
const kAsphalt = Color(0xFF2A2D32);
const kCream = Color(0xFFF5F1E8);
const kLight = Color(0xFFFFF3C4);
const kMap = Color(0xFFEDE8D8);
const kOrange = Color(0xFFB8400F);

void main() => runApp(const PorceRunApp());

class PorceRunApp extends StatelessWidget {
  const PorceRunApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: "Porce'run",
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: kCream,
        colorScheme: ColorScheme.fromSeed(seedColor: kYellow, primary: kYellow, onPrimary: const Color(0xFF1B1B1B), surface: kCream),
        appBarTheme: const AppBarTheme(backgroundColor: kCream, foregroundColor: kAsphalt, elevation: 0),
      ),
      home: const Root(),
    );
  }
}

class Root extends StatefulWidget {
  const Root({super.key});
  @override
  State<Root> createState() => _RootState();
}

class _RootState extends State<Root> {
  @override
  Widget build(BuildContext context) {
    if (me == null) return SignupScreen(onDone: () => setState(() {}));
    return HomeShell(onReset: () => setState(() => me = null));
  }
}

class Run {
  Run({required this.day, required this.month, required this.long, required this.slot, required this.km, required this.level, required this.count, this.joined = false});
  final String day, month, long, slot, level;
  final double km;
  int count;
  bool joined;
}

final List<Run> runs = [
  Run(day: '20', month: 'DÉC', long: 'Dimanche 20 décembre', slot: '9h – 12h', km: 10.2, level: 'Régulier', count: 14),
  Run(day: '27', month: 'DÉC', long: 'Dimanche 27 décembre', slot: '9h – 12h', km: 10.2, level: 'Tranquille', count: 8),
  Run(day: '03', month: 'JAN', long: 'Dimanche 3 janvier', slot: '10h – 13h', km: 10.0, level: 'Rapide', count: 5),
  Run(day: '10', month: 'JAN', long: 'Dimanche 10 janvier', slot: '9h – 12h', km: 10.2, level: 'Régulier', count: 3),
];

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

class _HomeShellState extends State<HomeShell> {
  int tab = 0;
  @override
  Widget build(BuildContext context) {
    final pages = [
      RunsList(onChanged: () => setState(() {}), onlyMine: false),
      RunsList(onChanged: () => setState(() {}), onlyMine: true),
      SchedulePage(onPublished: () => setState(() => tab = 0)),
      MessagesPage(onReset: widget.onReset),
    ];
    return Scaffold(
      body: SafeArea(child: pages[tab]),
      bottomNavigationBar: NavigationBar(
        backgroundColor: Colors.white,
        indicatorColor: kLight,
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.directions_run), label: 'Courses'),
          NavigationDestination(icon: Icon(Icons.check_circle_outline), label: 'Mes courses'),
          NavigationDestination(icon: Icon(Icons.add_circle_outline), label: 'Programmer'),
          NavigationDestination(icon: Icon(Icons.chat_bubble_outline), label: 'Messages'),
        ],
      ),
    );
  }
}

class RunsList extends StatefulWidget {
  const RunsList({super.key, required this.onChanged, required this.onlyMine});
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
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
      children: [
        if (!widget.onlyMine)
          const WeatherHeader()
        else ...[
          Container(width: 48, height: 6, decoration: BoxDecoration(color: kYellow, borderRadius: BorderRadius.circular(3))),
          const SizedBox(height: 12),
          const Text('Mes courses', style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800, color: kAsphalt)),
          const SizedBox(height: 4),
          const Text('Les courses où tu es inscrit', style: TextStyle(color: Colors.black54)),
        ],
        const SizedBox(height: 18),
        if (!widget.onlyMine && list.isNotEmpty) FeaturedCard(run: list.first, onTap: () => open(list.first)),
        if (widget.onlyMine && list.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 40),
            child: Center(child: Text("Tu n'es inscrit à aucune course.", style: TextStyle(color: Colors.black54))),
          ),
        const SizedBox(height: 18),
        if (!widget.onlyMine) const Text('À venir', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: kAsphalt)),
        const SizedBox(height: 8),
        for (final r in (widget.onlyMine ? list : list.skip(1)))
          RunTile(run: r, onTap: () => open(r)),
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
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(color: kAsphalt, borderRadius: BorderRadius.circular(24)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('PROCHAINE COURSE', style: TextStyle(color: kYellow, fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 1.2)),
        const SizedBox(height: 8),
        Text(run.long, style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        Text('${km1(run.km)} km · ${run.level} · ${run.count} inscrits', style: const TextStyle(color: Colors.white70)),
        const SizedBox(height: 10),
        const Row(children: [
          Icon(Icons.wb_cloudy_outlined, color: kYellow, size: 18),
          SizedBox(width: 6),
          Expanded(child: Text('À 9h : 5 °C · éclaircies · vent 12 km/h', style: TextStyle(color: Colors.white))),
        ]),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            style: FilledButton.styleFrom(backgroundColor: kYellow, foregroundColor: const Color(0xFF1B1B1B), padding: const EdgeInsets.symmetric(vertical: 14), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
            onPressed: onTap,
            child: Text(run.joined ? 'Tu es inscrit' : "Voir et s'inscrire", style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
          ),
        ),
      ]),
    );
  }
}

class RunTile extends StatelessWidget {
  const RunTile({super.key, required this.run, required this.onTap});
  final Run run;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    return Card(
      color: Colors.white,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            Container(
              width: 56,
              padding: const EdgeInsets.symmetric(vertical: 8),
              decoration: BoxDecoration(color: kLight, borderRadius: BorderRadius.circular(14)),
              child: Column(children: [
                Text(run.day, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: kAsphalt)),
                Text(run.month, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: kOrange)),
              ]),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${km1(run.km)} km · ${run.level}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: kAsphalt)),
                const SizedBox(height: 2),
                Text('${run.slot} · ${run.count} inscrits', style: const TextStyle(color: Colors.black54)),
              ]),
            ),
            if (run.joined) const Icon(Icons.check_circle, color: kOrange) else const Icon(Icons.chevron_right, color: Colors.black38),
          ]),
        ),
      ),
    );
  }
}

class RoutePainter extends CustomPainter {
  RoutePainter({this.progress});
  final double? progress;

  Path build(Size s) {
    final w = s.width, h = s.height;
    final p = Path()..moveTo(w * 0.12, h * 0.75);
    p.cubicTo(w * 0.02, h * 0.2, w * 0.35, h * 0.1, w * 0.55, h * 0.3);
    p.cubicTo(w * 0.7, h * 0.45, w * 0.8, h * 0.1, w * 0.9, h * 0.25);
    p.cubicTo(w * 1.0, h * 0.5, w * 0.8, h * 0.9, w * 0.55, h * 0.8);
    p.cubicTo(w * 0.35, h * 0.72, w * 0.25, h * 0.95, w * 0.12, h * 0.75);
    return p;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final path = build(size);
    canvas.drawPath(path, Paint()..color = kAsphalt..style = PaintingStyle.stroke..strokeWidth = 4..strokeCap = StrokeCap.round);
    final metric = path.computeMetrics().first;
    final start = metric.getTangentForOffset(0)!.position;
    canvas.drawCircle(start, 7, Paint()..color = kOrange);
    if (progress != null) {
      final pos = metric.getTangentForOffset(metric.length * progress!.clamp(0.0, 1.0))!.position;
      canvas.drawCircle(pos, 9, Paint()..color = kYellow);
      canvas.drawCircle(pos, 9, Paint()..color = kAsphalt..style = PaintingStyle.stroke..strokeWidth = 3);
    }
  }

  @override
  bool shouldRepaint(covariant RoutePainter old) => old.progress != progress;
}

class RouteMap extends StatelessWidget {
  const RouteMap({super.key, this.progress, this.height = 180});
  final double? progress;
  final double height;
  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      width: double.infinity,
      decoration: BoxDecoration(color: kMap, borderRadius: BorderRadius.circular(20)),
      child: Padding(padding: const EdgeInsets.all(16), child: CustomPaint(painter: RoutePainter(progress: progress))),
    );
  }
}

class WeatherCard extends StatelessWidget {
  const WeatherCard({super.key, this.title = 'Météo sur ton créneau'});
  final String title;
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: kLight, borderRadius: BorderRadius.circular(20)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.w700, color: kAsphalt)),
        const SizedBox(height: 12),
        Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
          for (final h in hours)
            Column(children: [
              Text(h[0], style: const TextStyle(color: Colors.black54)),
              const SizedBox(height: 6),
              Icon(h[2] == 'sun' ? Icons.wb_sunny : Icons.cloud, color: h[2] == 'sun' ? kOrange : Colors.black45),
              const SizedBox(height: 6),
              Text(h[1], style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18, color: kAsphalt)),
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
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(value, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: kAsphalt)),
          Text(label, style: const TextStyle(fontSize: 12, color: Colors.black54)),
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
  @override
  Widget build(BuildContext context) {
    final r = widget.run;
    return Scaffold(
      appBar: AppBar(title: Text(r.long, style: const TextStyle(fontWeight: FontWeight.w700))),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        const RouteMap(),
        const SizedBox(height: 14),
        Row(children: [
          Stat('${km1(r.km)} km', 'Distance'),
          const SizedBox(width: 10),
          Stat(r.slot, 'Créneau'),
          const SizedBox(width: 10),
          Stat('${r.count}', 'Inscrits'),
        ]),
        const SizedBox(height: 10),
        Row(children: [Stat(r.level, 'Niveau conseillé')]),
        const SizedBox(height: 14),
        const WeatherCard(),
        const SizedBox(height: 16),
        const Text('Coureurs inscrits', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: kAsphalt)),
        const SizedBox(height: 6),
        for (final c in crew.take(r.count < 5 ? r.count : 5))
          ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            leading: Avatar(c, size: 38),
            title: Text(c.full, style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text(c.niveau),
            trailing: const Icon(Icons.chat_bubble_outline, size: 20),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ChatScreen(who: c))),
          ),
        if (r.joined && me != null)
          ListTile(contentPadding: EdgeInsets.zero, dense: true, leading: Avatar(me!, size: 38), title: Text('${me!.full} (toi)', style: const TextStyle(fontWeight: FontWeight.w600)), subtitle: Text(me!.niveau)),
        const SizedBox(height: 14),
        if (!r.joined)
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: kYellow, foregroundColor: const Color(0xFF1B1B1B), padding: const EdgeInsets.symmetric(vertical: 16), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
            onPressed: () => setState(() {
              r.joined = true;
              r.count++;
            }),
            child: const Text("Je m'inscris", style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          )
        else ...[
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: kLight, borderRadius: BorderRadius.circular(14)),
            child: const Row(children: [Icon(Icons.check_circle, color: kOrange), SizedBox(width: 10), Text('Tu es inscrit', style: TextStyle(fontWeight: FontWeight.w700))]),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: kYellow, foregroundColor: const Color(0xFF1B1B1B), padding: const EdgeInsets.symmetric(vertical: 16), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => LiveScreen(run: r))),
            icon: const Icon(Icons.play_arrow),
            label: const Text('Démarrer ma course', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(foregroundColor: kAsphalt, side: const BorderSide(color: kAsphalt), padding: const EdgeInsets.symmetric(vertical: 14), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => LiveScreen(run: r, group: true))),
            icon: const Icon(Icons.groups),
            label: const Text('Lancer pour tous (organisateur)', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
          const Padding(padding: EdgeInsets.only(top: 4), child: Text('Le compte à rebours démarre en même temps chez tous les inscrits. Chacun peut arrêter sa propre course sans arrêter celle des autres.', style: TextStyle(fontSize: 12, color: Colors.black45))),
          TextButton(
            onPressed: () => setState(() {
              r.joined = false;
              r.count--;
            }),
            child: const Text('Me désinscrire', style: TextStyle(color: kOrange)),
          ),
        ],
      ]),
    );
  }
}

class LiveScreen extends StatefulWidget {
  const LiveScreen({super.key, required this.run, this.group = false});
  final Run run;
  final bool group;
  @override
  State<LiveScreen> createState() => _LiveScreenState();
}

class _LiveScreenState extends State<LiveScreen> {
  Timer? timer;
  int sec = 0;
  double km = 0;
  bool paused = false;
  double speed = 10.4;
  int cd = 0;
  static const factors = [1.04, .93, 1.1, .97, .88];
  static const stopKm = 4.0;

  @override
  void initState() {
    super.initState();
    cd = widget.group ? 5 : 0;
    // Démo : la course est simulée et accélérée (1 s = 20 s de course).
    timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (cd > 0) {
        setState(() => cd--);
        return;
      }
      if (paused) return;
      setState(() {
        sec += 20;
        speed = 10.4 + math.sin(sec / 120) * 0.6;
        km += speed / 3600 * 20;
        if (km >= widget.run.km) {
          km = widget.run.km;
          finish();
        }
      });
    });
  }

  void finish() {
    timer?.cancel();
    Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => ResultScreen(km: km, seconds: sec)));
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pace = km > 0.05 ? sec / km : 0.0;
    final prog = km / widget.run.km;
    return Scaffold(
      appBar: AppBar(title: const Text('Course en direct', style: TextStyle(fontWeight: FontWeight.w700))),
      body: Stack(children: [
       Padding(
        padding: const EdgeInsets.all(20),
        child: Column(children: [
          RouteMap(progress: prog, height: 200),
          const SizedBox(height: 20),
          Text(km2(km), style: const TextStyle(fontSize: 64, fontWeight: FontWeight.w800, color: kAsphalt, height: 1)),
          const Text('kilomètres', style: TextStyle(color: Colors.black54)),
          const SizedBox(height: 18),
          Row(children: [
            Stat(fmtTime(sec), 'Temps'),
            const SizedBox(width: 10),
            Stat(pace == 0 ? "-'--" : fmtPace(pace), 'Allure /km'),
            const SizedBox(width: 10),
            Stat(km1(speed), 'km/h'),
          ]),
          const SizedBox(height: 14),
          ClipRRect(borderRadius: BorderRadius.circular(6), child: LinearProgressIndicator(value: prog, minHeight: 10, color: kYellow, backgroundColor: Colors.black12)),
          const SizedBox(height: 6),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Text('${(prog * 100).round()} % du parcours', style: const TextStyle(fontSize: 12, color: Colors.black54)),
            Text('reste ${km1(widget.run.km - km)} km', style: const TextStyle(fontSize: 12, color: Colors.black54)),
          ]),
          Expanded(
            child: ListView(children: [
              if (widget.group) ...[
                const SizedBox(height: 10),
                const Text('Les autres coureurs', style: TextStyle(fontWeight: FontWeight.w700, color: kAsphalt)),
                for (var i = 0; i < crew.length && i < 5; i++)
                  Builder(builder: (_) {
                    final v = km * factors[i];
                    final stopped = i == 2 && v >= stopKm;
                    final shown = stopped ? stopKm : v;
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Avatar(crew[i], size: 30),
                      title: Text(crew[i].prenom),
                      trailing: Text(stopped ? 'a arrêté · ${km1(shown)} km' : '${km1(shown)} km', style: TextStyle(fontWeight: FontWeight.w700, color: stopped ? kOrange : kAsphalt)),
                    );
                  }),
              ],
              TextButton.icon(onPressed: () => showLockPreview(context, km, sec, pace, widget.run.km), icon: const Icon(Icons.lock_outline, size: 18), label: const Text('Aperçu écran verrouillé')),
              const Center(child: Text('Mode démo : course simulée (GPS réel à venir)', style: TextStyle(fontSize: 12, color: Colors.black45))),
            ]),
          ),
          const SizedBox(height: 12),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            IconButton.filled(
              style: IconButton.styleFrom(backgroundColor: kYellow, foregroundColor: kAsphalt, minimumSize: const Size(72, 72)),
              iconSize: 36,
              onPressed: () => setState(() => paused = !paused),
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
       if (cd > 0)
         Positioned.fill(
           child: Container(
             color: const Color(0xEB2A2D32),
             child: Center(
               child: Column(mainAxisSize: MainAxisSize.min, children: [
                 const Text('Départ pour tous dans', style: TextStyle(color: Colors.white, fontSize: 20)),
                 Text('$cd', style: const TextStyle(color: kYellow, fontSize: 140, fontWeight: FontWeight.w800, height: 1.1)),
                 const Text('Tout le monde est prêt', style: TextStyle(color: Colors.white70)),
               ]),
             ),
           ),
         ),
      ]),
    );
  }
}

class ResultScreen extends StatelessWidget {
  const ResultScreen({super.key, required this.km, required this.seconds});
  final double km;
  final int seconds;
  @override
  Widget build(BuildContext context) {
    final pace = km > 0 ? seconds / km : 0.0;
    final level = levelFromPace(pace);
    return Scaffold(
      appBar: AppBar(automaticallyImplyLeading: false, title: const Text('Résultat')),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        const Text('Bien joué !', style: TextStyle(fontSize: 32, fontWeight: FontWeight.w800, color: kAsphalt)),
        const SizedBox(height: 14),
        const RouteMap(progress: 1.0, height: 160),
        const SizedBox(height: 14),
        Row(children: [Stat('${km1(km)} km', 'Distance'), const SizedBox(width: 10), Stat(fmtTime(seconds), 'Temps'), const SizedBox(width: 10), Stat(fmtPace(pace), 'Allure /km')]),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(color: kAsphalt, borderRadius: BorderRadius.circular(24)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('TON NIVEAU', style: TextStyle(color: kYellow, fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 1.2)),
            const SizedBox(height: 6),
            Text(level, style: const TextStyle(color: Colors.white, fontSize: 32, fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            const Text('Calculé sur l\'allure moyenne de tes dernières sorties.', style: TextStyle(color: Colors.white70)),
          ]),
        ),
        const SizedBox(height: 20),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: kYellow, foregroundColor: const Color(0xFF1B1B1B), padding: const EdgeInsets.symmetric(vertical: 16), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
          onPressed: () => Navigator.of(context).popUntil((r) => r.isFirst),
          child: const Text('Enregistrer la sortie', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        ),
        TextButton(onPressed: () => Navigator.of(context).popUntil((r) => r.isFirst), child: const Text('Ne pas enregistrer', style: TextStyle(color: kOrange))),
      ]),
    );
  }
}

class SchedulePage extends StatefulWidget {
  const SchedulePage({super.key, required this.onPublished});
  final VoidCallback onPublished;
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
  bool gpx = false;
  String level = 'Régulier';

  String t(TimeOfDay x) => '${x.hour}h${x.minute == 0 ? '' : x.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final dl = '${daysLong[date.weekday - 1]} ${date.day} ${monthsLong[date.month - 1]}';
    return ListView(padding: const EdgeInsets.all(20), children: [
      Container(width: 48, height: 6, decoration: BoxDecoration(color: kYellow, borderRadius: BorderRadius.circular(3))),
      const SizedBox(height: 12),
      const Text('Programmer une course', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: kAsphalt)),
      const SizedBox(height: 16),
      ListTile(
        tileColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        leading: const Icon(Icons.event),
        title: Text(dl),
        subtitle: const Text('Date'),
        onTap: () async {
          final d = await showDatePicker(context: context, initialDate: date, firstDate: DateTime.now(), lastDate: DateTime.now().add(const Duration(days: 365)));
          if (d != null) setState(() => date = d);
        },
      ),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(
          child: ListTile(
            tileColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            title: Text(t(from)),
            subtitle: const Text('De'),
            onTap: () async {
              final x = await showTimePicker(context: context, initialTime: from);
              if (x != null) setState(() => from = x);
            },
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: ListTile(
            tileColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            title: Text(t(to)),
            subtitle: const Text('À'),
            onTap: () async {
              final x = await showTimePicker(context: context, initialTime: to);
              if (x != null) setState(() => to = x);
            },
          ),
        ),
      ]),
      const SizedBox(height: 14),
      const WeatherCard(title: 'Météo prévue sur ce créneau'),
      const SizedBox(height: 14),
      const Text('Tracé', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: kAsphalt)),
      const SizedBox(height: 8),
      if (gpx) ...[
        const RouteMap(height: 130),
        const SizedBox(height: 6),
        Row(children: [
          const Expanded(child: Text('10,2 km calculés depuis boucle-porcelette.gpx', style: TextStyle(color: Colors.black54))),
          TextButton(onPressed: () => setState(() => gpx = false), child: const Text('Changer')),
        ]),
      ] else
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 18), foregroundColor: kAsphalt),
          onPressed: () => setState(() => gpx = true),
          icon: const Icon(Icons.upload_file),
          label: const Text('Importer un fichier GPX (démo)'),
        ),
      const SizedBox(height: 14),
      const Text('Niveau', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: kAsphalt)),
      const SizedBox(height: 8),
      Wrap(spacing: 8, children: [
        for (final l in ['Tranquille', 'Régulier', 'Rapide'])
          ChoiceChip(label: Text(l), selected: level == l, selectedColor: kYellow, onSelected: (_) => setState(() => level = l)),
      ]),
      const SizedBox(height: 4),
      const Text('Tranquille > 6\'30/km · Régulier 5\'30–6\'30 · Rapide < 5\'30/km', style: TextStyle(fontSize: 12, color: Colors.black54)),
      const SizedBox(height: 20),
      FilledButton(
        style: FilledButton.styleFrom(backgroundColor: kYellow, foregroundColor: const Color(0xFF1B1B1B), padding: const EdgeInsets.symmetric(vertical: 16), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
        onPressed: () {
          runs.add(Run(
            day: date.day.toString().padLeft(2, '0'),
            month: months[date.month - 1].toUpperCase(),
            long: '${daysLong[date.weekday - 1][0].toUpperCase()}${daysLong[date.weekday - 1].substring(1)} ${date.day} ${monthsLong[date.month - 1]}',
            slot: '${t(from)} – ${t(to)}',
            km: gpx ? 10.2 : 10.0,
            level: level,
            count: 1,
            joined: true,
          ));
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Course publiée !')));
          widget.onPublished();
        },
        child: const Text('Publier la course', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
      ),
    ]);
  }
}


