import 'dart:async';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'account.dart';
import 'badges.dart';
import 'boucles.dart';
import 'coach.dart';
import 'coach_plan.dart';
import 'data.dart';
import 'fichiers.dart';
import 'glucose.dart';
import 'gpx.dart';
import 'look.dart';
import 'fete.dart';
import 'ciel.dart';
import 'bilan.dart';
import 'defi.dart';
import 'main.dart';
import 'map.dart';
import 'meteo.dart';
import 'parcours.dart';
import 'prefs.dart';
import 'radio.dart';
import 'sante.dart';
import 'shoes.dart';
import 'social.dart';
import 'sondages.dart';
import 'vocal.dart';
import 'weather.dart';
import 'robot.dart';

// ---------------------------------------------------------------------------
// Nouvelle présentation : cockpit d'accueil, onglet Courir, podium, profil
// (se coupe dans Préférences : l'ancienne présentation reste disponible)
// ---------------------------------------------------------------------------

/// Texte secondaire, lisible sur les cartes sombres
Color doux(BuildContext c) => themeIdx.value == 1 ? (isDark(c) ? const Color(0xFFC6CEDA) : const Color(0xFF47525D)) : isDark(c) ? const Color(0xFFA9B2C0) : kMuted;

String niveauAllure(double a) => a <= 0 ? '—' : a < 270 ? 'Expert' : a < 330 ? 'Confirmé' : a < 400 ? 'Intermédiaire' : 'Débutant';

/// Kilomètres du mois par membre, du plus au moins
Future<List<(Profile, double)>> classementMois() async {
  final n = DateTime.now();
  final rows = dedupeActs(await sb.from('activities').select('user_id,km,created_at,sport,source').gte('created_at', DateTime(n.year, n.month).toUtc().toIso8601String()));
  final tot = <String, double>{};
  for (final r in rows) {
    if (r['sport'] == 'marche') continue;
    tot['${r['user_id']}'] = (tot['${r['user_id']}'] ?? 0) + ((r['km'] as num?)?.toDouble() ?? 0);
  }
  return [for (final e in tot.entries) if (people[e.key] != null) (people[e.key]!, e.value)]..sort((a, b) => b.$2.compareTo(a.$2));
}

/// Petit titre en capitales au-dessus d'une carte
class Rubrique extends StatelessWidget {
  const Rubrique(this.texte, {super.key, this.action, this.onAction});
  final String texte;
  final String? action;
  final VoidCallback? onAction;
  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(themeIdx.value == 1 ? 0 : 2, 18, themeIdx.value == 1 ? 0 : 2, 8),
        child: surDecor(context, Row(children: [
          Expanded(child: Text(texte.toUpperCase(), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, letterSpacing: .8))),
          if (action != null)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onAction,
              child: Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text('$action \u2192', style: TextStyle(color: kYellow, fontSize: 14, fontWeight: FontWeight.w700))),
            ),
        ])),
      );
}

/// Carte avec un liseré orange lumineux
class CarteVive extends StatelessWidget {
  const CarteVive({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), border: Border.all(color: kYellow.withValues(alpha: .75), width: 1.4), boxShadow: [BoxShadow(color: kYellow.withValues(alpha: .22), blurRadius: 18)]),
        child: Glass(child: child),
      );
}

/// Bouton carré : icône, nom, précision
class Tuile extends StatelessWidget {
  const Tuile(this.icone, this.nom, this.detail, {super.key, required this.onTap, this.occupe = false, this.actif = false});
  final IconData icone;
  final String nom, detail;
  final VoidCallback? onTap;
  final bool occupe, actif;
  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        child: Bounce(
          onTap: occupe ? null : onTap,
          child: Glass(
            padding: const EdgeInsets.fromLTRB(8, 14, 8, 12),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              occupe ? const SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 2.5)) : Icon(icone, color: actif ? const Color(0xFF38E08C) : kYellow, size: 28),
              const SizedBox(height: 8),
              SizedBox(width: double.infinity, child: Text(nom, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, height: 1.15))),
              if (detail.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 3), child: Text(detail, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: doux(context), fontSize: 12.5, height: 1.15))),
            ]),
          ),
        ),
      );
}

/// Une rangée de tuiles de même hauteur
Widget rangee(List<Widget> l) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var i = 0; i < l.length; i++) ...[if (i > 0) const SizedBox(width: 10), Expanded(child: l[i])],
        ]),
      ),
    );

/// Valeur Dexcom récente ; null si elle a plus de 15 minutes
Glucose? get _glyc => glucoseNow.value == null || glucoseNow.value!.minutes > 15 ? null : glucoseNow.value;

void ouvrirGlycemie(BuildContext context) => showModalBottomSheet(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => const SafeArea(child: Padding(padding: EdgeInsets.only(bottom: 16), child: GlucoseTile())),
    );

// ---------------------------------------------------------------- Accueil

class CockpitHaut extends StatefulWidget {
  const CockpitHaut({super.key, required this.onReset, required this.onMessages, required this.onActus, required this.onRun, required this.onChanged});
  final VoidCallback onReset, onMessages, onActus, onChanged;
  final void Function(Run) onRun;
  @override
  State<CockpitHaut> createState() => _CockpitHautState();
}

class _CockpitHautState extends State<CockpitHaut> with AutomaticKeepAliveClientMixin {
  // gardé d'une ouverture à l'autre : l'accueil s'affiche tout de suite
  static Stats? stats;
  static (int, int)? badges;
  static DateTime? badgesLe;
  static List<(Profile, double)> mois = const [];
  static DefiInfo defi = DefiInfo();
  static WeatherNow? meteo;
  static bool dexcom = false;
  bool fichier = false, inscription = false;

  @override
  bool get wantKeepAlive => true;

  void maj(VoidCallback f) {
    if (mounted) setState(f);
  }

  @override
  void initState() {
    super.initState();
    chargeSanteLu();
    charge();
  }

  void charge() {
    myStats().then((v) => maj(() => stats = v)).catchError((_) {});
    classementMois().then((v) => maj(() => mois = v)).catchError((_) {});
    chargeTour();
    fetchWeather().then((v) => maj(() => meteo = v ?? meteo)).catchError((_) {});
    CoachStore.charger().catchError((_) {});
    glucoseEnabled().then((v) {
      maj(() => dexcom = v);
      if (v) readGlucose();
    }).catchError((_) {});
    if (badgesLe == null || DateTime.now().difference(badgesLe!).inMinutes >= 5) {
      myBadges().then((l) {
        badgesLe = DateTime.now();
        maj(() => badges = (l.where((b) => b.$3).length, l.length));
      }).catchError((_) {});
    }
  }

  void chargeTour() => chargeDefi().then((v) => maj(() => defi = v)).catchError((_) {});

  void snack(String t) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  }

  Future<void> synchroniser() async {
    await synchroniserVisible(context);
    if (mounted) charge();
  }

  Future<void> importer() async {
    maj(() => fichier = true);
    String r;
    try {
      r = await importerFichiers();
    } catch (_) {
      r = 'Import impossible, réessaie.';
    }
    maj(() => fichier = false);
    snack(r);
    charge();
  }

  Future<void> participer(Run r) async {
    maj(() => inscription = true);
    try {
      await joinRun(r);
      if (mounted) explose(context);
      await loadAll(light: true);
      snack('Tu es inscrit ✅');
      widget.onChanged();
    } catch (_) {
      snack('Inscription impossible pour le moment, réessaie.');
    }
    maj(() => inscription = false);
  }

  Widget semaine(Plan? plan) {
    final s = stats, km = s?.weekKm ?? 0;
    final auj = jour(DateTime.now()), lundi = auj.subtract(Duration(days: auj.weekday - 1));
    final fin = DateTime(lundi.year, lundi.month, lundi.day + 7);
    var reste = 0.0;
    if (plan != null) {
      for (final x in plan.seances) {
        if (x.etat == 'prevue' && !x.date.isBefore(auj) && x.date.isBefore(fin)) reste += x.km;
      }
    }
    // sans programme : comparé à la moyenne des 4 dernières semaines
    var habitude = 0.0;
    final debut = lundi.subtract(const Duration(days: 28));
    for (final f in CoachStore.faits) {
      if (f.date.isAfter(debut) && f.date.isBefore(lundi)) habitude += f.km / 4;
    }
    final but = plan != null ? km + reste : habitude;
    final part = but <= 0 ? (km > 0 ? 1.0 : 0.0) : (km / but).clamp(0.0, 1.0).toDouble();
    final proch = plan == null ? null : CoachStore.prochaine(plan);
    return Bounce(
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CoachPage())),
      child: CarteVive(
        child: Stack(clipBehavior: Clip.none, children: [
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('MA SEMAINE', style: TextStyle(color: kYellow, fontSize: 13, fontWeight: FontWeight.w800, letterSpacing: 1)),
          const SizedBox(height: 10),
          Row(children: [
            Container(
              width: 84,
              height: 84,
              decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: [BoxShadow(color: kYellow.withValues(alpha: .25), blurRadius: 16)]),
              child: Stack(fit: StackFit.expand, children: [
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: part),
                  duration: const Duration(milliseconds: 900),
                  curve: Curves.easeOutCubic,
                  builder: (_, v, __) => CircularProgressIndicator(value: v, strokeWidth: 9, strokeCap: StrokeCap.round, color: kYellow, backgroundColor: isDark(context) ? const Color(0xFF2A3140) : const Color(0x1F000000)),
                ),
                Center(child: Text('${(part * 100).round()} %', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18))),
              ]),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text('${km1(km)} km', maxLines: 1, style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w900, height: 1.1))),
                Text(plan != null ? 'sur ${km1(but)} km avec le coach' : habitude > 0 ? 'ta moyenne : ${km1(habitude)} km par semaine' : 'courus cette semaine', style: TextStyle(color: doux(context), fontSize: 14)),
                const SizedBox(height: 6),
                if (s != null) Text('${km1(s.totalKm)} km au total · ${s.count} sortie${s.count > 1 ? 's' : ''}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                if (s != null) Text('Niveau ${niveauAllure(s.recentPace)}${badges == null ? '' : ' · ${badges!.$1}/${badges!.$2} badges 🏅'}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              ]),
            ),
          ]),
          if (proch != null) ...[
            const SizedBox(height: 12),
            Row(children: [
              Icon(styleSeance(proch.type).$1, size: 20, color: kYellow),
              const SizedBox(width: 8),
              Expanded(child: Text('Coach, ${quand(proch.date)} : ${titreSeance(proch.type).toLowerCase()}, ${km1(proch.km)} km', style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700))),
              Icon(Icons.chevron_right, color: doux(context)),
            ]),
          ],
        ]),
          // place de mon robot, dessiné par-dessus la page (voir robot.dart) ; en attendant ses images, celui du coach
          const Positioned(top: -26, right: -10, child: AncreRobot()),
          Positioned(top: -18, right: -6, child: ValueListenableBuilder(valueListenable: plancheRobot, builder: (_, p, __) => p == null ? RobotCoach(hauteur: 88, content: part >= 1) : const SizedBox())),
        ]),
      ),
    );
  }

  Widget sortie(Run r) {
    final noms = [for (final id in r.ids) if (people[id] != null && id != me?.id) people[id]!.prenom];
    final h = r.startAt == null ? r.slot : hhmm(r.startAt!);
    return Bounce(
      onTap: () => widget.onRun(r),
      child: CarteVive(
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (r.status != null) Text(r.status == 'annulee' ? '❌ Annulée' : '⏳ Reportée', style: const TextStyle(color: Color(0xFFFF6B5E), fontWeight: FontWeight.w800)),
              Text(r.event ?? 'Sortie village', style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
              const SizedBox(height: 3),
              Text('${r.long} · $h · ${r.distance}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
              if ((r.lieu ?? '').trim().isNotEmpty) Text(r.lieu!.split(',').first, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: doux(context), fontSize: 14)),
              Text('${r.count} inscrit${r.count > 1 ? 's' : ''}${noms.isEmpty ? '' : ' (${noms.take(3).join(', ')}${noms.length > 3 ? '…' : ''})'}', style: TextStyle(color: doux(context), fontSize: 14)),
            ]),
          ),
          const SizedBox(width: 10),
          r.joined
              ? const Column(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.check_circle, color: Color(0xFF38E08C), size: 30), Text('Inscrit', style: TextStyle(fontWeight: FontWeight.w700))])
              : FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: kYellow, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13)),
                  onPressed: inscription || r.status == 'annulee' ? null : () => participer(r),
                  child: const Text('Participer', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final w = meteo;
    const med = ['🥇', '🥈', '🥉'];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text('Salut ${me?.prenom ?? ''} 👋', maxLines: 1, style: const TextStyle(fontSize: 27, fontWeight: FontWeight.w800))),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const WeekWeatherPage())),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(children: [
                  Icon(Icons.place, size: 17, color: kYellow),
                  const SizedBox(width: 3),
                  Flexible(child: Text('$wPlace${w == null ? '' : ' · ${w.temp == null ? '' : '${w.temp!.round()}° '}${skyLabel(w.sky, w.day)}'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: doux(context), fontSize: 15, fontWeight: FontWeight.w600))),
                  Icon(Icons.chevron_right, size: 18, color: doux(context)),
                ]),
              ),
            ),
          ]),
        ),
        IconButton(tooltip: 'Messages non lus', onPressed: widget.onMessages, icon: Badge(isLabelVisible: unreadCount > 0, label: Text('$unreadCount'), child: Icon(Icons.notifications_none, color: kYellow, size: 28))),
        IconButton(tooltip: 'Préférences', onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => SettingsPage(onReset: widget.onReset))), icon: Icon(Icons.settings_outlined, color: kYellow, size: 27)),
      ]),
      const SizedBox(height: 10),
      const LiveBanner(),
      ValueListenableBuilder<Plan?>(valueListenable: CoachStore.plan, builder: (_, p, __) => semaine(p)),
      const BilanAccueil(),
      const SondageAccueil(),
      const Rubrique('Défi du village'),
      DefiCarte(defi, onRetour: chargeTour),
      if (mois.isNotEmpty) ...[
        Rubrique('Podium du mois', action: 'Voir tout', onAction: widget.onActus),
        GestureDetector(
          onTap: widget.onActus,
          child: Glass(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Column(children: [
              for (var i = 0; i < mois.length && i < 3; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(children: [
                    Text(med[i], style: const TextStyle(fontSize: 20)),
                    const SizedBox(width: 8),
                    Avatar(mois[i].$1, size: 30),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Row(children: [
                        Flexible(child: Text(mois[i].$1.full, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700))),
                        const SizedBox(width: 8),
                        PetitMaillot(niveauMaillot(defi.coureurs.where((c) => c.cle == mois[i].$1.id).firstOrNull?.km ?? 0)),
                        const SizedBox(width: 6),
                      ]),
                    ),
                    Text('${km1(mois[i].$2)} km', style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
                  ]),
                ),
            ]),
          ),
        ),
      ],
      const Rubrique('Prochaine sortie de groupe'),
      if (runs.isNotEmpty) sortie(runs.first) else Glass(child: Text('Rien de prévu pour l\u2019instant. Propose une sortie, en haut de l\u2019onglet Courir !', style: TextStyle(color: doux(context), fontSize: 15))),
      const Rubrique('Mes outils rapides'),
      rangee([
        ValueListenableBuilder<DateTime?>(valueListenable: santeLu, builder: (_, lu, __) => Tuile(Icons.sync, 'Synchroniser', lu == null ? 'Montre et Santé' : '✅ ${quandLu(lu)}', onTap: synchroniser)),
        Tuile(Icons.upload_file, 'Importer', 'Fichier GPX ou FIT', occupe: fichier, onTap: importer),
      ]),
      rangee([
        ValueListenableBuilder<List<Shoe>>(
          valueListenable: shoes,
          builder: (_, __, ___) => Tuile(Icons.hiking, 'Mes chaussures', defaultShoe == null ? 'Ajouter une paire' : '${defaultShoe!.name} · ${defaultShoe!.total.round()} km', onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ShoesPage()))),
        ),
        if (dexcom)
          ValueListenableBuilder<Glucose?>(valueListenable: glucoseNow, builder: (_, __, ___) => Tuile(Icons.water_drop, 'Glycémie Dexcom', _glyc == null ? 'Pas de valeur récente' : '${_glyc!.label} mg/dL · ${_glyc!.minutes} min', onTap: () => ouvrirGlycemie(context)))
        else
          Tuile(Icons.share, 'Inviter', 'Des amis du village', onTap: () => invite(context)),
      ]),
    ]);
  }
}

// ---------------------------------------------------------------- Courir

class CourirPage extends StatefulWidget {
  const CourirPage({super.key, required this.onProposer});

  /// true : événement, false : simple sortie
  final void Function(bool) onProposer;
  @override
  State<CourirPage> createState() => _CourirPageState();
}

class _CourirPageState extends State<CourirPage> {
  static Pt? ici;
  double? precision;
  bool refuse = false, dexcom = false, cherche = false;
  Timer? minuteur;

  @override
  void initState() {
    super.initState();
    gps();
    // pas de suivi continu ici : il gênerait celui de la course
    minuteur = Timer.periodic(const Duration(seconds: 12), (_) {
      if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) gps();
    });
    CoachStore.charger().catchError((_) {});
    glucoseEnabled().then((v) {
      if (mounted) setState(() => dexcom = v);
      if (v) readGlucose();
    }).catchError((_) {});
  }

  @override
  void dispose() {
    minuteur?.cancel();
    super.dispose();
  }

  Future<void> gps() async {
    if (cherche) return;
    cherche = true;
    try {
      final p = await Geolocator.checkPermission();
      if (p != LocationPermission.always && p != LocationPermission.whileInUse) {
        if (mounted) setState(() => refuse = true);
      } else {
        final x = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 10)));
        if (mounted) setState(() {
          refuse = false;
          precision = x.accuracy;
          ici = Pt(x.latitude, x.longitude);
        });
      }
    } catch (_) {
      if (mounted) setState(() => precision = null);
    }
    cherche = false;
  }

  void va(Widget w) => Navigator.push(context, MaterialPageRoute(builder: (_) => w));

  @override
  Widget build(BuildContext context) {
    final p = precision;
    final (sig, col) = refuse
        ? ('GPS : l\u2019autorisation sera demandée au départ', const Color(0xFFFFB020))
        : p == null
            ? ('Recherche du signal GPS…', const Color(0xFFFFB020))
            : p <= 12
                ? ('Signal GPS excellent', const Color(0xFF38E08C))
                : p <= 30
                    ? ('Signal GPS bon', const Color(0xFF38E08C))
                    : ('Signal GPS faible : sors à découvert', const Color(0xFFFFB020));
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text('Courir · $wPlace 🏃', maxLines: 1, style: const TextStyle(fontSize: 27, fontWeight: FontWeight.w800))),
          const SizedBox(height: 3),
          Row(children: [
            Icon(Icons.circle, size: 11, color: col),
            const SizedBox(width: 6),
            Expanded(child: Text(sig, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: doux(context), fontSize: 14.5, fontWeight: FontWeight.w600))),
          ]),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: SatMap(key: ValueKey(ici != null), me: ici, start: ici, height: (MediaQuery.sizeOf(context).height * .28).clamp(160.0, 300.0).toDouble()),
      ),
      Expanded(
        child: ListView(cacheExtent: 3000, padding: EdgeInsets.fromLTRB(16, 14, 16, 20 + MediaQuery.paddingOf(context).bottom), children: [
          DecoratedBox(
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), boxShadow: [BoxShadow(color: kYellow.withValues(alpha: .5), blurRadius: 24)]),
            child: FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: kYellow, foregroundColor: Colors.white, minimumSize: const Size(double.infinity, 66), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20))),
              onPressed: () => startAlone(context),
              icon: const Icon(Icons.directions_run, size: 30),
              label: const FittedBox(fit: BoxFit.scaleDown, child: Text('DÉMARRER LA COURSE', maxLines: 1, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, letterSpacing: .5))),
            ),
          ),
          const Rubrique('Avec le village'),
          rangee([
            Tuile(Icons.event_available, 'Proposer une sortie', 'Courir à plusieurs', onTap: () => widget.onProposer(false)),
            Tuile(Icons.celebration, 'Créer un événement', 'Nocturne, sortie à thème…', onTap: () => widget.onProposer(true)),
          ]),
          rangee([Tuile(Icons.how_to_vote, 'Faire un sondage', 'Tout le monde vote', onTap: () => creerSondage(context))]),
          const Rubrique('Modes'),
          rangee([
            ValueListenableBuilder<Plan?>(
              valueListenable: CoachStore.plan,
              builder: (_, pl, __) {
                final s = pl == null ? null : CoachStore.prochaine(pl);
                return Tuile(Icons.smart_toy, 'Mon coach', s == null ? 'Mon programme' : '${km1(s.km)} km, ${quand(s.date)}', onTap: () => va(const CoachPage()));
              },
            ),
            Tuile(Icons.auto_awesome, 'Créer ma boucle', 'Tracé auto', onTap: () => va(const BouclesPage())),
            Tuile(Icons.route, 'Suivre un parcours', '', onTap: () => va(const ParcoursPage())),
          ]),
          const Rubrique('Équipement et capteurs'),
          rangee([
            ValueListenableBuilder<String?>(valueListenable: RadioPlayer.I.now, builder: (_, r, __) => Tuile(Icons.music_note, 'Radio', r ?? 'Choisir', actif: r != null, onTap: () => showRadioSheet(context))),
            ValueListenableBuilder<bool>(valueListenable: Prefs.voice, builder: (_, v, __) => Tuile(v ? Icons.volume_up : Icons.volume_off, 'Voix du coach', v ? 'Activée' : 'Coupée', actif: v, onTap: () => Prefs.set('pf_voice', Prefs.voice, !v))),
          ]),
          rangee([
            ValueListenableBuilder<List<Shoe>>(valueListenable: shoes, builder: (_, __, ___) => Tuile(Icons.hiking, defaultShoe?.name ?? 'Chaussures', defaultShoe == null ? 'Ajouter une paire' : '${defaultShoe!.total.round()} km', onTap: () => va(const ShoesPage()))),
            if (dexcom)
              ValueListenableBuilder<Glucose?>(valueListenable: glucoseNow, builder: (_, __, ___) => Tuile(Icons.water_drop, 'Dexcom', _glyc == null ? 'Pas de valeur récente' : '${_glyc!.label} mg/dL', actif: _glyc != null, onTap: () => ouvrirGlycemie(context))),
          ]),
        ]),
      ),
    ]);
  }
}

// ---------------------------------------------------------------- Actus : podium

class PodiumCarte extends StatelessWidget {
  const PodiumCarte(this.mois, {super.key});
  final List<(Profile, double)> mois;

  Widget place(BuildContext context, int i) {
    final (p, km) = mois[i];
    const anneaux = [Color(0xFFFFC53D), Color(0xFFC3CBD6), Color(0xFFD08A55)];
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => MemberPage(p: p))),
        child: Column(children: [
          SizedBox(
            width: i == 0 ? 82 : 70,
            height: i == 0 ? 82 : 70,
            child: Stack(clipBehavior: Clip.none, children: [
              Positioned.fill(child: Container(padding: const EdgeInsets.all(3), decoration: BoxDecoration(shape: BoxShape.circle, color: anneaux[i]), child: FittedBox(child: Avatar(p, size: 64)))),
              Positioned(right: -6, bottom: -4, child: Text(const ['🥇', '🥈', '🥉'][i], style: const TextStyle(fontSize: 26))),
            ]),
          ),
          const SizedBox(height: 8),
          Text(p.full, maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, height: 1.15)),
          Text('${km1(km)} km', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => CarteVive(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('CLASSEMENT DU MOIS', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, letterSpacing: .8)),
          const SizedBox(height: 14),
          if (mois.isEmpty)
            Text('Pas encore de km ce mois-ci.', style: TextStyle(color: doux(context)))
          else
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [for (var i = 0; i < mois.length && i < 3; i++) place(context, i)]),
          if (mois.length > 3) ...[
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ClassementPage(mois))),
                child: Text('Classement complet (${mois.length} coureurs)', style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
            ),
          ],
        ]),
      );
}

class ClassementPage extends StatelessWidget {
  const ClassementPage(this.mois, {super.key});
  final List<(Profile, double)> mois;
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Classement du mois', style: TextStyle(fontWeight: FontWeight.w800))),
        body: ListView(padding: EdgeInsets.fromLTRB(16, 8, 16, 24 + MediaQuery.paddingOf(context).bottom), children: [
          for (var i = 0; i < mois.length; i++)
            ListTile(
              tileColor: Colors.transparent,
              contentPadding: EdgeInsets.zero,
              leading: Row(mainAxisSize: MainAxisSize.min, children: [
                SizedBox(width: 36, child: Text(i < 3 ? const ['🥇', '🥈', '🥉'][i] : '${i + 1}.', style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700))),
                Avatar(mois[i].$1, size: 42),
              ]),
              title: Text(mois[i].$1.full, style: TextStyle(fontSize: 16.5, fontWeight: mois[i].$1.id == me?.id ? FontWeight.w900 : FontWeight.w600, color: mois[i].$1.id == me?.id ? kYellow : null)),
              trailing: Text('${km1(mois[i].$2)} km', style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800)),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => MemberPage(p: mois[i].$1))),
            ),
        ]),
      );
}

// ---------------------------------------------------------------- Profil

/// Sous la photo : nom, niveau, ville
class IdentiteProfil extends StatefulWidget {
  const IdentiteProfil({super.key});
  @override
  State<IdentiteProfil> createState() => _IdentiteProfilState();
}

class _IdentiteProfilState extends State<IdentiteProfil> {
  static double allure = 0;
  @override
  void initState() {
    super.initState();
    myStats().then((s) {
      if (mounted && s != null) setState(() => allure = s.recentPace);
    }).catchError((_) {});
  }

  @override
  Widget build(BuildContext context) => Column(children: [
        Text(me?.full ?? '', textAlign: TextAlign.center, style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w800)),
        Text([if (allure > 0) niveauAllure(allure), if ((me?.ville ?? '').trim().isNotEmpty) me!.ville!.trim() else 'Porcelette'].join(' · '), textAlign: TextAlign.center, style: TextStyle(color: doux(context), fontSize: 16)),
      ]);
}

class ChaussuresCarte extends StatelessWidget {
  const ChaussuresCarte({super.key});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<List<Shoe>>(
        valueListenable: shoes,
        builder: (_, __, ___) {
          final s = defaultShoe;
          return Bounce(
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ShoesPage())),
            child: Glass(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  const Expanded(child: Text('MES CHAUSSURES', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, letterSpacing: .8))),
                  Icon(Icons.chevron_right, color: doux(context)),
                ]),
                const SizedBox(height: 8),
                if (s == null)
                  Text('Ajoute ta paire pour suivre ses kilomètres.', style: TextStyle(color: doux(context), fontSize: 15))
                else ...[
                  Text('${s.name} (${s.total.round()} km sur ${kShoeLife.round()})', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 10),
                  ClipRRect(borderRadius: BorderRadius.circular(6), child: LinearProgressIndicator(value: (s.total / kShoeLife).clamp(0.0, 1.0).toDouble(), minHeight: 9, color: kYellow, backgroundColor: isDark(context) ? const Color(0xFF2A3140) : Colors.black12)),
                ],
              ]),
            ),
          );
        },
      );
}

/// D'où viennent mes courses
class Connectes extends StatefulWidget {
  const Connectes({super.key});
  @override
  State<Connectes> createState() => _ConnectesState();
}

class _ConnectesState extends State<Connectes> {
  List<(IconData, String)> l = const [];
  @override
  void initState() {
    super.initState();
    charge();
  }

  Future<void> charge() async {
    try {
      final p = await SharedPreferences.getInstance();
      final sante = p.getString('santeSync') != null || p.getBool('santeActif') == true;
      final m = p.getString('watchKind');
      final d = await glucoseEnabled();
      if (!mounted) return;
      final ios = Theme.of(context).platform == TargetPlatform.iOS;
      setState(() => l = [
            if (sante) (Icons.favorite, ios ? 'Apple Santé' : 'Health Connect'),
            if (sante && m != null && m != 'aucune' && m != 'Une autre montre') (Icons.watch, m),
            if (d) (Icons.water_drop, 'Dexcom'),
          ]);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) => l.isEmpty
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text('Connecté :', style: TextStyle(color: doux(context), fontSize: 15)),
            for (final (i, t) in l)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), border: Border.all(color: isDark(context) ? const Color(0x40FFFFFF) : const Color(0x26000000))),
                child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(i, size: 16, color: kYellow), const SizedBox(width: 6), Text(t, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14))]),
              ),
          ]),
        );
}
