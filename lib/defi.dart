import 'dart:async';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'cockpit.dart';
import 'data.dart';
import 'fete.dart';
import 'gpx.dart';
import 'look.dart';
import 'main.dart';
import 'map.dart';
import 'social.dart';

/// Une ville du Tour ; [km] : distance depuis Porcelette en suivant les étapes (environ, par la route)
class Etape {
  const Etape(this.nom, this.km, this.lieu, this.emoji, this.photo, this.auteur, {this.cadre = Alignment.center});
  final String nom, emoji;
  final double km;
  final Pt lieu;

  /// Photo libre de droits (fichier Wikimedia Commons), son auteur et sa licence
  final String photo, auteur;
  final Alignment cadre;
}

const _depart = Pt(49.157, 6.657);
final kTourDebut = DateTime(2027), kTourFin = DateTime(2028);

/// Le Tour de France du village : une seule route, sans remise à zéro
const kTour = <Etape>[
  Etape('Metz', 42, Pt(49.119, 6.176), '🐉', 'Metz_(Moselle)_-_Cathédrale_Saint-Étienne_(32283913217).jpg', 'Patrick, CC BY-SA 2.0'),
  Etape('Verdun', 108, Pt(49.160, 5.384), '🕊', 'Verdun_towers.JPG', 'Alf van Beem, CC0', cadre: Alignment(0, -.7)),
  Etape('Reims', 225, Pt(49.258, 4.032), '🥂', 'Exterior_view_of_the_west_facade_of_Notre-Dame_Cathedral_in_Reims.jpg', 'Gennadii Saus i Segura, CC BY-SA 4.0', cadre: Alignment(0, -.5)),
  Etape('Paris', 370, Pt(48.857, 2.352), '🗼', 'Eiffel_Tower_from_the_Tour_Montparnasse_3,_Paris_May_2014.jpg', 'David McSpadden, CC BY 2.0', cadre: Alignment(0, -.75)),
  Etape('Lille', 595, Pt(50.637, 3.063), '🍟', 'Lille_vue_gd_place.JPG', 'Velvet, CC BY-SA 3.0'),
  Etape('Rouen', 850, Pt(49.443, 1.099), '🔔', 'Gros-Horloge,_Rouen,_West_View_140215_2.jpg', 'DXR, CC BY-SA 3.0'),
  Etape('Rennes', 1160, Pt(48.117, -1.678), '🥞', 'Rennes_-_Parlement_de_Bretagne.jpg', 'Eusebius, CC BY 3.0'),
  Etape('Nantes', 1270, Pt(47.218, -1.554), '🐘', 'Nantes_aérien_château3.jpg', 'Jibi44, CC BY-SA 3.0'),
  Etape('Bordeaux', 1615, Pt(44.838, -.579), '🍷', 'Bordeaux,_France_December_17,_2016_(49556985143).jpg', 'Fernando Lozano, CC BY-SA 2.0'),
  Etape('Toulouse', 1860, Pt(43.605, 1.444), '💜', 'Toulouse_Capitole_Night_Wikimedia_Commons.jpg', 'Benh LIEU SONG, CC BY-SA 3.0'),
  Etape('Montpellier', 2105, Pt(43.611, 3.877), '🌞', 'Place_de_la_Comédie_(2377437375).jpg', 'Wolfgang Staudt, CC BY 2.0'),
  Etape('Marseille', 2275, Pt(43.296, 5.370), '⛵', 'Marseille_Old_Port.jpg', 'Ingo Mehling, CC BY-SA 3.0'),
  Etape('Nice', 2475, Pt(43.710, 7.262), '🌴', 'Promenadedesanglais.jpg', 'Baptiste Rossi, domaine public'),
  Etape('Lyon', 2945, Pt(45.764, 4.836), '🦁', 'Church_of_Notre_Dame_de_Fourviere_-_Lyon,_France_-_panoramio.jpg', 'Sergey Ashmarin, CC BY-SA 3.0'),
  Etape('Dijon', 3140, Pt(47.322, 5.041), '🌭', 'Dijon_-_Palais_des_Ducs_et_des_États_de_Bourgogne_-_01.jpg', 'Benjamin Smith, CC BY-SA 4.0'),
  Etape('Strasbourg', 3470, Pt(48.573, 7.752), '🥨', 'Strasbourg_Cathedral_Exterior_-_Diliff.jpg', 'Diliff, CC BY-SA 3.0', cadre: Alignment(0, -.5)),
  Etape('Porcelette', 3600, _depart, '💛', 'Porcelette_Vue-Mairie-Eglise_20092015_P6267_774x518_2.jpg', 'Elge001, CC BY-SA 4.0'),
];

/// Dernière ville de chacun des quatre grands défis
const _buts = ['Paris', 'Nantes', 'Nice', 'Porcelette'];

/// Où en est le village
class Defi {
  Defi(this.total);
  final double total;

  int get _n => _buts.indexWhere((b) => total < kTour.firstWhere((e) => e.nom == b).km);

  /// Numéro du grand défi en cours (1 à 4)
  int get numero => _n < 0 ? _buts.length : _n + 1;
  bool get fini => _n < 0;
  Etape get but => kTour.firstWhere((e) => e.nom == _buts[numero - 1]);
  double get part => (total / but.km).clamp(0.0, 1.0).toDouble();

  /// Villes déjà passées, et la prochaine (null : tout est fait)
  int get passees => kTour.where((e) => total >= e.km).length;
  Etape? get prochaine => passees < kTour.length ? kTour[passees] : null;

  /// Villes du grand défi en cours
  List<Etape> get etapes {
    final avant = numero == 1 ? 0.0 : kTour.firstWhere((e) => e.nom == _buts[numero - 2]).km;
    return [for (final e in kTour) if (e.km > avant && e.km <= but.km) e];
  }

  /// Avance (ou retard, négatif) sur un Tour bouclé au 31 décembre
  double avance([DateTime? quand]) {
    final h = (quand ?? DateTime.now()).difference(kTourDebut).inHours / kTourFin.difference(kTourDebut).inHours;
    return total - kTour.last.km * h.clamp(0.0, 1.0);
  }

  List<Pt> get route => [_depart, for (final e in kTour) if (e.km <= but.km) e.lieu];

  /// Avancée sur le dessin de la route (0 à 1) : les km d'une étape ne sont pas à l'échelle de la ligne droite
  double get avancee {
    final r = route;
    var fait = 0.0, tout = 0.0, avant = 0.0;
    for (var i = 1; i < r.length; i++) {
      final l = metersBetween(r[i - 1], r[i]), fin = kTour[i - 1].km;
      fait += l * ((total - avant) / (fin - avant)).clamp(0.0, 1.0);
      tout += l;
      avant = fin;
    }
    return tout <= 0 ? 0 : fait / tout;
  }
}

/// Km d'un coureur sans l'appli, saisis par l'admin (voir supabase/defi.sql)
class Ajout {
  const Ajout({required this.id, required this.prenom, required this.km, required this.le, this.userId});
  final String id, prenom;
  final double km;
  final DateTime le;

  /// Membre à qui ces km ont été reliés ensuite
  final String? userId;
}

class Coureur {
  Coureur(this.cle, this.nom);
  final String cle, nom;
  double km = 0;
  int sorties = 0;
}

/// Une ville atteinte : qui a couru l'étape, et combien
class Trophee {
  const Trophee(this.etape, this.le, this.coureurs, this.ouvreur, this.depuis);
  final Etape etape;
  final DateTime le;
  final List<Coureur> coureurs; // du plus de km au moins
  final Coureur ouvreur; // ses km ont fait atteindre la ville
  final double depuis;
  double get km => etape.km - depuis;
}

/// Tout le défi, recalculé à partir des sorties et des ajouts
class DefiInfo {
  DefiInfo({this.total = 0, this.coureurs = const [], this.trophees = const [], this.ajouts = const []});
  final double total;
  final List<Coureur> coureurs;
  final List<Trophee> trophees;
  final List<Ajout> ajouts;

  factory DefiInfo.de(List rows, List<Ajout> ajouts) {
    final pas = <(DateTime, String, String, double)>[];
    for (final r in rows) {
      final p = people['${r['user_id']}'], d = DateTime.tryParse('${r['created_at']}')?.toLocal(), km = (r['km'] as num?)?.toDouble() ?? 0;
      if (p == null || d == null || km <= 0 || r['sport'] == 'marche' || r['private'] == true || d.isBefore(kTourDebut) || !d.isBefore(kTourFin)) continue;
      pas.add((d, p.id, p.prenom, km));
    }
    for (final a in ajouts) {
      if (a.km <= 0 || a.le.isBefore(kTourDebut) || !a.le.isBefore(kTourFin)) continue;
      final p = people[a.userId];
      pas.add((a.le, p?.id ?? 'sans:${a.prenom.trim().toLowerCase()}', p?.prenom ?? a.prenom.trim(), a.km));
    }
    pas.sort((a, b) => a.$1.compareTo(b.$1));
    final tous = <String, Coureur>{}, trophees = <Trophee>[];
    var etape = <String, Coureur>{};
    var total = 0.0;
    for (final (le, cle, nom, km) in pas) {
      (tous[cle] ??= Coureur(cle, nom))
        ..km += km
        ..sorties += 1;
      var reste = km;
      // une sortie à cheval sur deux étapes compte pour chacune
      while (reste > 0) {
        final i = trophees.length;
        final ici = i < kTour.length ? (kTour[i].km - total) : double.infinity, pris = reste < ici ? reste : ici;
        final c = etape[cle] ??= Coureur(cle, nom);
        c
          ..km += pris
          ..sorties += 1;
        total += pris;
        reste -= pris;
        if (i < kTour.length && pris == ici) {
          total = kTour[i].km;
          trophees.add(Trophee(kTour[i], le, etape.values.toList()..sort((a, b) => b.km.compareTo(a.km)), c, i == 0 ? 0 : kTour[i - 1].km));
          etape = {};
        }
      }
    }
    return DefiInfo(total: total, coureurs: tous.values.toList()..sort((a, b) => b.km.compareTo(a.km)), trophees: trophees, ajouts: ajouts);
  }
}

Future<List<Ajout>> chargeAjouts() async => [
      for (final r in await sb.from('defi_ajouts').select('id,prenom,km,le,user_id').order('le'))
        // midi : la date reste la même quel que soit le fuseau
        Ajout(id: '${r['id']}', prenom: '${r['prenom']}', km: (r['km'] as num).toDouble(), le: DateTime.parse('${r['le']} 12:00:00'), userId: r['user_id'] as String?),
    ];

Future<List<Map<String, dynamic>>> _sorties(String colonnes) async {
  final rows = <Map<String, dynamic>>[];
  // le serveur rend 1000 lignes au plus à la fois
  for (var i = 0; ; i += 1000) {
    final l = await sb
        .from('activities')
        .select(colonnes)
        .gte('created_at', kTourDebut.toUtc().toIso8601String())
        .lt('created_at', kTourFin.toUtc().toIso8601String())
        .order('created_at')
        .order('id')
        .range(i, i + 999);
    rows.addAll(l);
    if (l.length < 1000) return rows;
  }
}

Future<DefiInfo> chargeDefi() async {
  List<Map<String, dynamic>> rows;
  try {
    rows = await _sorties('user_id,km,created_at,sport,source,private');
  } catch (_) {
    rows = await _sorties('user_id,km,created_at,sport,source'); // ancienne base
  }
  var ajouts = <Ajout>[];
  try {
    ajouts = await chargeAjouts();
  } catch (_) {} // pas encore activé sur le serveur
  return DefiInfo.de(dedupeActs(rows), ajouts);
}

// ---------------------------------------------------------------------------
// Badges du défi
// ---------------------------------------------------------------------------

String badgeVille(Etape e) => 'Étape ${e.nom}';

/// Mes badges du défi : un par ville, et ceux de ceux qui courent seuls. [r] : toutes mes sorties
List<(String, String, bool)> defiBadges(DefiInfo d, String uid, List r) {
  final miens = [for (final t in d.trophees) if (t.coureurs.any((c) => c.cle == uid)) t];
  final solo = r.where((x) {
    final le = DateTime.tryParse('${x['created_at']}')?.toLocal();
    return le != null && !le.isBefore(kTourDebut) && le.isBefore(kTourFin) && x['run_id'] == null;
  }).length;
  (String, String, bool) cnt(String e, String l, int n, int but) => (e, n >= but ? l : '$l\n${n < but ? n : but}/$but', n >= but);
  return [
    ('🌱', 'Dans l\u2019aventure', d.coureurs.any((c) => c.cle == uid)),
    cnt('🐺', 'Loup solitaire', solo, 5),
    ('🔑', 'Ouvreur de ville', miens.any((t) => t.ouvreur.cle == uid)),
    cnt('🧳', 'Grand voyageur', miens.length, 4),
    // gagnées, et la prochaine : pas de longue liste grise
    for (final t in miens) (t.etape.emoji, badgeVille(t.etape), true),
    if (Defi(d.total).prochaine case final e?) (e.emoji, badgeVille(e), false),
  ];
}

/// Ce qu'il faut faire pour un badge du défi (null : ce n'en est pas un)
String? infoBadgeDefi(String nom) => switch (nom) {
      'Dans l\u2019aventure' => 'Tu as couru tes premiers km pour le Tour de France du village.',
      'Loup solitaire' => 'Tu as fait 5 sorties en solo en 2027 : même seul, tu fais avancer tout le village.',
      'Ouvreur de ville' => 'Ce sont tes km qui ont fait atteindre une ville du Tour.',
      'Grand voyageur' => 'Tu as couru pendant 4 étapes différentes du Tour.',
      _ => nom.startsWith('Étape ') ? 'Cours au moins une fois pendant l\u2019étape de ${nom.substring(6)} : le badge est gagné quand le village y arrive.' : null,
    };

/// Arrivée propre à chaque badge du défi : d'où il vient, tours sur lui-même, taille de départ
(Offset, double, double) arriveeBadgeDefi(String nom) => switch (nom) {
      'Dans l\u2019aventure' => (const Offset(0, 120), 0, .0), // pousse depuis le sol
      'Loup solitaire' => (const Offset(-300, 40), 0, 1), // traverse en courant
      'Ouvreur de ville' => (Offset.zero, 6.283, .3), // tourne comme une clé
      'Grand voyageur' => (const Offset(280, -60), -.6, 1),
      'Étape Metz' => (const Offset(-220, -220), -.9, .4), // le Graoully descend du ciel
      'Étape Verdun' => (const Offset(260, -200), .4, .6),
      'Étape Reims' => (const Offset(0, 240), .5, 1),
      'Étape Paris' => (const Offset(0, 330), 0, .2), // la tour s'élève
      'Étape Lille' => (const Offset(0, -300), 6.283, 1),
      'Étape Rouen' => (const Offset(0, -140), 1.4, 1), // la cloche balance
      'Étape Rennes' => (const Offset(0, -260), 12.566, 1), // la crêpe saute
      'Étape Nantes' => (const Offset(-330, 0), 0, 1.6),
      'Étape Bordeaux' => (const Offset(200, 120), -1.2, .8),
      'Étape Toulouse' => (Offset.zero, 0, 3.2), // un cœur qui se resserre
      'Étape Montpellier' => (const Offset(0, 260), 3.1416, .5), // le soleil se lève
      'Étape Marseille' => (const Offset(320, 20), .35, 1),
      'Étape Nice' => (const Offset(90, 240), .8, .3),
      'Étape Lyon' => (Offset.zero, 0, .05), // bondit vers nous
      'Étape Dijon' => (const Offset(-260, 120), -6.283, 1),
      'Étape Strasbourg' => (const Offset(160, -240), 9.425, .7),
      'Étape Porcelette' => (Offset.zero, 12.566, 4),
      _ => (Offset.zero, 0, 1),
    };

// ---------------------------------------------------------------------------
// Affichage
// ---------------------------------------------------------------------------

String _km(double v) => v < 100 ? km1(v) : '${v.round()}';
String _rang(double v) => v < 1000 ? '${v.round()}' : '${v.round() ~/ 1000} ${(v.round() % 1000).toString().padLeft(3, '0')}';

/// La photo de la ville en fond, assombrie pour que le texte blanc reste net
class PhotoVille extends StatelessWidget {
  const PhotoVille(this.e, {super.key, required this.child, this.padding = const EdgeInsets.all(16), this.credit = false, this.radius = 20});
  final Etape e;
  final Widget child;
  final EdgeInsetsGeometry padding;
  final bool credit;
  final double radius;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Stack(children: [
          // sans réseau : un fond bleu nuit, tout reste lisible
          const Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF33445C), Color(0xFF151B27)])))),
          Positioned.fill(child: ImageVille(e)),
          const Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, stops: [0, .35, 1], colors: [Color(0x59000000), Color(0x73000000), Color(0xD9000000)])))),
          Padding(
            padding: padding,
            child: DefaultTextStyle.merge(style: const TextStyle(color: Colors.white), child: IconTheme.merge(data: const IconThemeData(color: Colors.white), child: SizedBox(width: double.infinity, child: child))),
          ),
          if (credit)
            Positioned(
              right: 6,
              bottom: 2,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => launchUrl(Uri.parse('https://commons.wikimedia.org/wiki/File:${Uri.encodeComponent(e.photo)}'), mode: LaunchMode.externalApplication),
                child: Padding(padding: const EdgeInsets.all(6), child: Text('Photo : ${e.auteur}', style: const TextStyle(fontSize: 11, color: Colors.white70))),
              ),
            ),
        ]),
      );
}

class ImageVille extends StatelessWidget {
  const ImageVille(this.e, {super.key, this.largeur = 960});
  final Etape e;
  final int largeur;
  @override
  Widget build(BuildContext context) => Image.network(
        'https://commons.wikimedia.org/wiki/Special:Redirect/file/${Uri.encodeComponent(e.photo)}?width=$largeur',
        // Wikimedia demande que chaque appli se présente
        headers: const {'User-Agent': 'Porcerun/1.0 (https://github.com/raphlermu/porcerun)'},
        fit: BoxFit.cover,
        alignment: e.cadre,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => const SizedBox(),
      );
}

/// Carte de l'accueil
class DefiCarte extends StatelessWidget {
  const DefiCarte(this.info, {super.key, this.onRetour});
  final DefiInfo info;
  final VoidCallback? onRetour;

  @override
  Widget build(BuildContext context) {
    final d = Defi(info.total), p = d.prochaine;
    return Bounce(
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => DefiPage(info))).then((_) => onRetour?.call()),
      child: PhotoVille(
        d.but,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: Text(d.fini ? 'Le Tour de France est bouclé !' : 'Ensemble jusqu\u2019à ${d.but.nom}', style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w900, height: 1.15))),
            const Icon(Icons.chevron_right),
          ]),
          const SizedBox(height: 74), // on voit la ville
          _Barre(d.part),
          const SizedBox(height: 10),
          Text('${_km(d.total)} km courus à plusieurs, sur ${_rang(d.but.km)}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          if (p != null) Text('Encore ${_km(p.km - d.total)} km jusqu\u2019à ${p.nom}. Même seul, même 3 km, ça compte !', style: const TextStyle(fontSize: 15)),
        ]),
      ),
    );
  }
}

class _Barre extends StatelessWidget {
  const _Barre(this.part);
  final double part;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: part),
        duration: const Duration(milliseconds: 1100),
        curve: Curves.easeOutCubic,
        builder: (_, v, __) => ClipRRect(
          borderRadius: BorderRadius.circular(7),
          child: LinearProgressIndicator(value: v, minHeight: 14, color: kYellow, backgroundColor: const Color(0x66FFFFFF)),
        ),
      );
}

class DefiPage extends StatefulWidget {
  const DefiPage(this.info, {super.key});
  final DefiInfo info;
  @override
  State<DefiPage> createState() => _DefiPageState();
}

class _DefiPageState extends State<DefiPage> {
  late DefiInfo info = widget.info;

  @override
  void initState() {
    super.initState();
    _fete().catchError((_) {});
  }

  Future<void> recharge() async {
    try {
      final i = await chargeDefi();
      if (mounted) setState(() => info = i);
    } catch (_) {}
  }

  /// Une nouvelle ville atteinte depuis ma dernière visite : on fête ça
  Future<void> _fete() async {
    final p = await SharedPreferences.getInstance(), n = info.trophees.length;
    if (n <= (p.getInt('tour_2027') ?? 0)) return;
    await p.setInt('tour_2027', n);
    await Future.delayed(const Duration(milliseconds: 700));
    if (mounted) await montreTrophee(context, info.trophees.last);
  }

  @override
  Widget build(BuildContext context) {
    final d = Defi(info.total), moi = info.coureurs.where((c) => c.cle == me?.id).firstOrNull?.km ?? 0, nb = info.coureurs.length, av = d.avance();
    return Scaffold(
      appBar: AppBar(title: const Text('Défi du village', style: TextStyle(fontWeight: FontWeight.w800))),
      body: ListView(padding: EdgeInsets.fromLTRB(16, 8, 16, 24 + MediaQuery.paddingOf(context).bottom), children: [
        PhotoVille(
          d.but,
          credit: true,
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 30),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Tour de France 2027 · défi ${d.numero} sur ${_buts.length}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(d.fini ? 'Bravo, le village a fait le tour de la France !' : 'Courons ensemble jusqu\u2019à ${d.but.nom}', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900, height: 1.15)),
            const SizedBox(height: 84),
            _Barre(d.part),
            const SizedBox(height: 10),
            Text('${_km(d.total)} km sur ${_rang(d.but.km)}', style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900)),
            Text('$nb coureur${nb > 1 ? 's' : ''} depuis le 1er janvier', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          ]),
        ),
        const SizedBox(height: 12),
        Glass(
          child: Row(children: [
            if (me != null) Avatar(me!, size: 46),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                moi > 0 ? 'Grâce à toi, on a avancé de ${km1(moi)} km. Merci !' : 'Ta prochaine course fera avancer tout le village, même seul, même 3 km.',
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, height: 1.3),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 12),
        ClipRRect(borderRadius: BorderRadius.circular(22), child: SatMap(key: ValueKey(d.total), points: d.route, height: 300, progress: AlwaysStoppedAnimation(d.avancee))),
        const SizedBox(height: 12),
        Glass(
          child: Column(children: [
            for (final e in d.etapes) _ligneVille(d, e),
          ]),
        ),
        const SizedBox(height: 12),
        Glass(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Objectif : le tour de la France d\u2019ici le 31 décembre', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, height: 1.25)),
            const SizedBox(height: 4),
            Text(
              '${_rang(kTour.last.km)} km en tout, ${kTour.length} villes. ${av >= 0 ? 'On a ${_km(av)} km d\u2019avance !' : 'Il y a ${_km(-av)} km à rattraper : chaque sortie compte.'}',
              style: TextStyle(fontSize: 16, height: 1.35, color: doux(context)),
            ),
          ]),
        ),
        if (info.trophees.isNotEmpty) ...[
          const SizedBox(height: 18),
          surDecorTitre(context, 'Nos trophées'),
          const SizedBox(height: 8),
          for (final t in info.trophees.reversed)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Bounce(
                onTap: () => montreTrophee(context, t),
                child: PhotoVille(
                  t.etape,
                  child: Row(children: [
                    Text(t.etape.emoji, style: const TextStyle(fontSize: 38)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(t.etape.nom, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
                        Text('${t.le.day} ${kMonthsLong[t.le.month - 1]} · ${t.coureurs.length} coureur${t.coureurs.length > 1 ? 's' : ''}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                      ]),
                    ),
                    const Icon(Icons.chevron_right),
                  ]),
                ),
              ),
            ),
        ],
        if (me?.admin == true) ...[
          const SizedBox(height: 12),
          Glass(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Admin (visible par toi seul)', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              ListTile(
                contentPadding: EdgeInsets.zero,
                tileColor: Colors.transparent,
                leading: Icon(Icons.person_add_alt_1, color: kYellow),
                title: const Text('Ajouter un coureur sans l\u2019appli', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                onTap: () async {
                  if (await ajouterCoureur(context)) await recharge();
                },
              ),
              for (final a in info.ajouts.reversed)
                Row(children: [
                  Expanded(
                    child: Text(
                      '${a.prenom} · ${km1(a.km)} km · ${a.le.day}/${a.le.month}${a.userId == null ? '' : '\nrelié à ${people[a.userId]?.full ?? 'un membre'}'}',
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                    ),
                  ),
                  IconButton(tooltip: 'Relier à un membre', icon: const Icon(Icons.link), onPressed: () => _relier(a)),
                  IconButton(tooltip: 'Supprimer', icon: const Icon(Icons.delete_outline), onPressed: () => _supprimer(a)),
                ]),
            ]),
          ),
        ],
        const SizedBox(height: 10),
        Center(child: surDecorTexte(context, 'Distances approximatives')),
      ]),
    );
  }

  Widget _ligneVille(Defi d, Etape e) {
    final i = kTour.indexOf(e), fait = i < d.passees, ici = i == d.passees;
    final t = i < info.trophees.length ? info.trophees[i] : null;
    return InkWell(
      onTap: t == null ? null : () => montreTrophee(context, t),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(children: [
          Icon(fait ? Icons.check_circle : ici ? Icons.directions_run : Icons.radio_button_unchecked, color: fait ? const Color(0xFF2BC77A) : ici ? kYellow : doux(context), size: 26),
          const SizedBox(width: 12),
          Expanded(child: Text('${e.nom} ${e.emoji}', style: TextStyle(fontSize: 17, fontWeight: ici ? FontWeight.w800 : FontWeight.w600))),
          Text(ici ? 'encore ${_km(e.km - d.total)} km' : '${_rang(e.km)} km', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: ici ? null : doux(context))),
        ]),
      ),
    );
  }

  Future<void> _ecrit(Future<void> Function() f) async {
    try {
      await f();
      await recharge();
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Impossible pour le moment. Réessaie plus tard.')));
    }
  }

  Future<void> _relier(Ajout a) async {
    final l = people.values.toList()..sort((x, y) => x.full.toLowerCase().compareTo(y.full.toLowerCase()));
    final id = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => SizedBox(
        height: MediaQuery.sizeOf(c).height * .7,
        child: ListView(children: [
          ListTile(title: Text('À qui sont les ${km1(a.km)} km de ${a.prenom} ?', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)), subtitle: const Text('Ses badges du défi s\u2019ajouteront à son profil.')),
          if (a.userId != null) ListTile(leading: const Icon(Icons.link_off), title: const Text('Ne plus relier'), onTap: () => Navigator.pop(c, '')),
          for (final p in l) ListTile(leading: Avatar(p, size: 36), title: Text(p.full), onTap: () => Navigator.pop(c, p.id)),
        ]),
      ),
    );
    if (id == null || !mounted) return;
    final p = people[id];
    if (p != null && !await _pasDeDoublon(context, a.le, a.km, [p])) return;
    await _ecrit(() => sb.from('defi_ajouts').update({'user_id': id.isEmpty ? null : id}).eq('id', a.id));
  }

  Future<void> _supprimer(Ajout a) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Supprimer les ${km1(a.km)} km de ${a.prenom} ?'),
        content: const Text('Ils ne compteront plus dans le défi.'),
        actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Supprimer'))],
      ),
    );
    if (ok == true) await _ecrit(() => sb.from('defi_ajouts').delete().eq('id', a.id));
  }
}

/// Prévient si l'un de ces membres a déjà une sortie ce jour-là (vrai : on continue)
Future<bool> _pasDeDoublon(BuildContext context, DateTime le, double km, List<Profile> qui) async {
  if (qui.isEmpty) return true;
  final j = DateTime(le.year, le.month, le.day);
  final r = await sb
      .from('activities')
      .select('user_id,km')
      .inFilter('user_id', [for (final p in qui) p.id])
      .gte('created_at', j.toUtc().toIso8601String())
      .lt('created_at', DateTime(j.year, j.month, j.day + 1).toUtc().toIso8601String())
      .catchError((_) => <Map<String, dynamic>>[]);
  if (r.isEmpty) return true;
  if (!context.mounted) return false;
  final p = people['${r.first['user_id']}'];
  return await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Déjà enregistré ?'),
          content: Text('${p?.full ?? 'Ce membre'} a déjà une sortie de ${km1((r.first['km'] as num?)?.toDouble() ?? 0)} km ce jour-là. Si c\u2019est la même, n\u2019ajoute pas ces ${km1(km)} km : ils compteraient deux fois.'),
          actions: [TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Ajouter quand même')), FilledButton(onPressed: () => Navigator.pop(c, false), child: const Text('Ne pas ajouter'))],
        ),
      ) ==
      true;
}

/// Lit « 10 », « 10,5 » ou « 10.5 » (null : pas une distance crédible)
double? litKm(String t) {
  final v = double.tryParse(t.trim().replaceAll(',', '.'));
  return v == null || !v.isFinite || v <= 0 || v > 100 ? null : v;
}

/// Admin : les km de quelqu'un qui n'a pas l'appli. Vrai si c'est enregistré
Future<bool> ajouterCoureur(BuildContext context) async => await showDialog<bool>(context: context, builder: (_) => const _AjoutCoureur()) == true;

class _AjoutCoureur extends StatefulWidget {
  const _AjoutCoureur();
  @override
  State<_AjoutCoureur> createState() => _AjoutCoureurState();
}

class _AjoutCoureurState extends State<_AjoutCoureur> {
  final prenom = TextEditingController(), km = TextEditingController();
  DateTime le = DateTime.now();
  bool envoi = false;
  String? erreur;

  @override
  void dispose() {
    prenom.dispose();
    km.dispose();
    super.dispose();
  }

  Future<void> valide() async {
    final n = prenom.text.trim(), v = litKm(km.text);
    if (n.isEmpty || v == null) {
      setState(() => erreur = n.isEmpty ? 'Écris son prénom.' : 'Écris ses km, par exemple 10 ou 10,5.');
      return;
    }
    setState(() {
      envoi = true;
      erreur = null;
    });
    try {
      final memes = [for (final p in people.values) if (p.prenom.trim().toLowerCase() == n.toLowerCase()) p];
      if (!await _pasDeDoublon(context, le, v, memes)) {
        if (mounted) setState(() => envoi = false);
        return;
      }
      await sb.from('defi_ajouts').insert({'prenom': n, 'km': v, 'le': '${le.year}-${le.month.toString().padLeft(2, '0')}-${le.day.toString().padLeft(2, '0')}'}).timeout(const Duration(seconds: 15));
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        envoi = false;
        erreur = '$e'.contains('defi_ajouts') ? 'Pas encore activé : lance supabase/defi.sql dans Supabase, une seule fois.' : 'Enregistrement impossible. Vérifie ta connexion.';
      });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Ajouter un coureur'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextField(controller: prenom, maxLength: 40, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Prénom', counterText: '')),
            TextField(controller: km, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Distance', suffixText: 'km')),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () async {
                final d = await showDatePicker(context: context, initialDate: le, firstDate: kTourDebut, lastDate: DateTime.now());
                if (d != null && mounted) setState(() => le = d);
              },
              icon: const Icon(Icons.event),
              label: Text('${le.day} ${kMonthsLong[le.month - 1]}'),
            ),
            const SizedBox(height: 8),
            const Text('Son prénom sera visible par les membres : demande-lui son accord.', style: TextStyle(fontSize: 13, color: kMuted)),
            if (erreur != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(erreur!, style: const TextStyle(color: Color(0xFFD8352A), fontWeight: FontWeight.w700))),
          ]),
        ),
        actions: [
          TextButton(onPressed: envoi ? null : () => Navigator.pop(context, false), child: const Text('Annuler')),
          FilledButton(onPressed: envoi ? null : valide, child: Text(envoi ? 'Un instant…' : 'Ajouter')),
        ],
      );
}

/// Le trophée d'une ville s'ouvre : la photo avance, l'emblème arrive, puis les coureurs
Future<void> montreTrophee(BuildContext context, Trophee t) {
  dernierAppui = Offset.zero;
  explose(context);
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Fermer',
    barrierColor: const Color(0xB3000000),
    transitionDuration: const Duration(milliseconds: 450),
    transitionBuilder: (c, a, _, w) => FadeTransition(opacity: a, child: ScaleTransition(scale: CurvedAnimation(parent: a, curve: Curves.easeOutBack), child: w)),
    pageBuilder: (c, _, __) => Center(child: Padding(padding: const EdgeInsets.all(20), child: Material(type: MaterialType.transparency, child: TropheeVue(t)))),
  );
}

class TropheeVue extends StatelessWidget {
  const TropheeVue(this.t, {super.key});
  final Trophee t;

  @override
  Widget build(BuildContext context) {
    final plus = ([...t.coureurs]..sort((a, b) => b.sorties.compareTo(a.sorties))).first, calme = MediaQuery.disableAnimationsOf(context);
    final (depart, tour, taille) = arriveeBadgeDefi(badgeVille(t.etape));
    final i = kTour.indexOf(t.etape);
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: 420, maxHeight: MediaQuery.sizeOf(context).height * .84),
      child: PhotoVille(
        t.etape,
        radius: 28,
        credit: true,
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TweenAnimationBuilder<double>(
            tween: Tween(begin: calme ? 1 : 0, end: 1),
            duration: const Duration(milliseconds: 1500),
            curve: Curves.easeOutBack,
            builder: (_, v, w) => Transform.translate(offset: depart * (1 - v), child: Transform.rotate(angle: tour * (1 - v), child: Transform.scale(scale: taille + (1 - taille) * v, child: w))),
            child: Text(t.etape.emoji, style: const TextStyle(fontSize: 84, height: 1.15)),
          ),
          Text(i == kTour.length - 1 ? 'Le Tour est bouclé !' : '${t.etape.nom} est à nous !', textAlign: TextAlign.center, style: const TextStyle(fontSize: 27, fontWeight: FontWeight.w900, height: 1.15)),
          const SizedBox(height: 4),
          Text('${_km(t.km)} km courus ensemble par ${t.coureurs.length} coureur${t.coureurs.length > 1 ? 's' : ''}', textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          const SizedBox(height: 12),
          Flexible(
            child: SingleChildScrollView(
              child: Column(children: [
                for (final c in t.coureurs)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(children: [
                      Expanded(child: Text(c.nom, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700))),
                      Text('${km1(c.km)} km', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                    ]),
                  ),
                const Divider(color: Colors.white38, height: 22),
                _mention('🔑', 'Dernier kilomètre', t.ouvreur.nom),
                _mention('🔥', 'Le plus de sorties', '${plus.nom} (${plus.sorties})'),
                if (i + 1 < kTour.length) _mention('🧭', 'Prochaine ville', kTour[i + 1].nom),
              ]),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(width: double.infinity, child: FilledButton(style: FilledButton.styleFrom(backgroundColor: kYellow, foregroundColor: Colors.white), onPressed: () => Navigator.pop(context), child: const Text('Bravo à tous !', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)))),
        ]),
      ),
    );
  }

  Widget _mention(String e, String l, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [Text('$e  $l', style: const TextStyle(fontSize: 15)), const SizedBox(width: 10), Expanded(child: Text(v, textAlign: TextAlign.right, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)))]),
      );
}

Widget surDecorTitre(BuildContext c, String t) => Text(t, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900));
Widget surDecorTexte(BuildContext c, String t) => Text(t, style: TextStyle(fontSize: 14, color: doux(c)));
