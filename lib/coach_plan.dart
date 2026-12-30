import 'dart:math' as math;

// Coach gratuit : tout est calculé sur le téléphone, à partir des sorties réelles.
// Ce fichier ne contient que le calcul (aucun écran).
//
// Règles tirées d'études publiées :
// - sortie longue : pas plus de 10 % au-dessus de la plus longue des 30 derniers jours
//   (Br J Sports Med 2025, 5 205 coureurs, doi 10.1136/bjsports-2024-109380)
// - avant la course : environ 2 semaines à volume réduit de 41 à 60 %, sans enlever l'intensité
//   (Bosquet, méta-analyse 2007, doi 10.1249/mss.0b013e31806010e0)
// - l'essentiel du temps en allure facile, environ 80 % (Muñoz & Seiler 2014, doi 10.1123/ijspp.2012-0350)

DateTime jour(DateTime d) => DateTime(d.year, d.month, d.day);
DateTime plusJours(DateTime d, int n) => DateTime(d.year, d.month, d.day + n);
DateTime lundi(DateTime d) => plusJours(d, 1 - d.weekday);
int joursEntre(DateTime a, DateTime b) => (jour(b).difference(jour(a)).inHours / 24).round();

/// Une sortie réelle
class Fait {
  const Fait(this.id, this.date, this.km);
  final String id;
  final DateTime date;
  final double km;
}

/// Niveau actuel, d'après les 4 dernières semaines
class Niveau {
  const Niveau(this.kmSemaine, this.plusLongue, [this.derniere = 0, this.depuis = 0]);
  final double kmSemaine, plusLongue;
  final double derniere; // km des 7 derniers jours
  final int depuis; // jours écoulés depuis la plus longue sortie

  static Niveau de(List<Fait> faits, DateTime auj) {
    final l = [for (final f in faits) if (joursEntre(f.date, auj) >= 0 && joursEntre(f.date, auj) < 28) f];
    if (l.isEmpty) return const Niveau(0, 0);
    // quelqu'un qui débute depuis 2 semaines ne doit pas être divisé par 4
    final anciennete = faits.map((f) => joursEntre(f.date, auj) + 1).reduce(math.max).clamp(7, 28);
    final max = l.map((f) => f.km).reduce(math.max);
    // dernière sortie proche de la plus longue
    final depuis = l.where((f) => f.km >= max * .94).map((f) => joursEntre(f.date, auj)).reduce(math.min);
    return Niveau(l.fold<double>(0, (s, f) => s + f.km) / (anciennete / 7), l.map((f) => f.km).reduce(math.max), l.where((f) => joursEntre(f.date, auj) <= 7).fold<double>(0, (s, f) => s + f.km), depuis);
  }
}

class Seance {
  Seance(this.date, this.type, this.km, this.detail);
  DateTime date;
  final String type; // footing, longue, fractionne, cotes, allure, recup, course
  double km;
  final String detail;
  String etat = 'prevue'; // prevue, faite, manquee
  String? sortie; // id de la sortie qui l'a validée
  int ressenti = 0; // 1 facile, 2 bien, 3 dur
  bool deplacee = false;
  int rep = 0; // nombre de répétitions (fractionné, côtes, allure)

  bool get dure => type == 'longue' || type == 'fractionne' || type == 'cotes' || type == 'allure' || type == 'course';

  Map<String, dynamic> toJson() => {'d': date.toIso8601String(), 't': type, 'k': km, 'x': detail, 'e': etat, 's': sortie, 'r': ressenti, 'm': deplacee, 'n': rep};
  static Seance fromJson(Map j) => Seance(jour(DateTime.parse('${j['d']}')), '${j['t']}', (j['k'] as num).toDouble(), '${j['x']}')
    ..etat = '${j['e']}'
    ..sortie = j['s'] as String?
    ..ressenti = (j['r'] as num?)?.toInt() ?? 0
    ..deplacee = j['m'] == true
    ..rep = (j['n'] as num?)?.toInt() ?? 0;
}

/// Objectifs : (code, emoji, titre, sous-titre)
const objectifsProgres = <(String, String, String, String)>[
  ('vite', '⚡', 'Courir plus vite', 'Plus de fractionné et d\u2019allure soutenue'),
  ('loin', '🛣', 'Courir plus longtemps', 'La sortie longue grandit petit à petit'),
  ('cardio', '❤️', 'Améliorer mon cardio', 'Que le cœur batte moins vite à la même allure'),
  ('forme', '💚', 'Garder la forme', 'On reste à ton niveau, sans augmenter'),
];
const objectifsCourse = <(String, double, String)>[('5', 5, '5 km'), ('10', 10, '10 km'), ('15', 15, '15 km'), ('semi', 21.1, 'Semi-marathon'), ('marathon', 42.2, 'Marathon')];

class Plan {
  Plan({required this.objectif, required this.fin, required this.jours, required this.debut});
  final String objectif;
  final DateTime fin; // jour de la course, ou fin du programme
  List<int> jours; // 1 = lundi … 7 = dimanche
  final DateTime debut;
  DateTime? bilan; // lundi du dernier réajustement
  DateTime? pause; // repos jusqu'à ce jour (non compris)
  String conseil = ''; // dernière décision du coach, avec la raison
  String rythme = 'garde'; // monte, garde, baisse
  List<Seance> seances = [];
  int version = 1; // version du calcul ; 2 : cycles calés sur la course
  double gain = 0; // objectif de vitesse (0.03 = 3 % plus vite), 0 : pas fixé
  double depart = 0; // allure de référence au moment où l'objectif est fixé (s/km)
  DateTime? gainDepuis;

  int temps = -1; // temps visé à la course en secondes ; 0 : juste finir ; -1 : pas encore demandé

  /// Fixe le temps visé à la course, à partir de ce que la personne vaut aujourd'hui sur la distance ([actuel], 0 si inconnu)
  void viser(int secondes, double actuel, DateTime auj) {
    temps = secondes;
    final but = kmCourse == 0 ? 0.0 : secondes / kmCourse;
    depart = secondes <= 0 ? 0 : actuel > 0 ? math.max(actuel / kmCourse, but) : but;
    gain = depart <= 0 ? 0 : 1 - but / depart;
    gainDepuis = auj;
  }

  /// Blocs d'allure : un peu plus lents que la course sur 5 et 10 km, un peu plus vite pour un marathon
  double get _bloc => switch (objectif) { '5' => 1.06, '10' => 1.03, 'marathon' => .97, _ => 1.0 };

  /// Allure à battre pendant les minutes rapides du fractionné
  double allureVite(DateTime d) => allureVisee(d) * (course ? .93 : 1);

  /// Allure à atteindre à la fin du programme (s/km)
  double get allureFinale => depart * (1 - gain);

  /// Allure soutenue visée ce jour-là : on s'en approche petit à petit
  double allureVisee(DateTime d) {
    if (depart <= 0 || (gain <= 0 && temps <= 0)) return 0;
    final a = gainDepuis ?? debut, t = math.max(1, joursEntre(a, fin));
    return depart * (1 - gain * (joursEntre(a, d) / t).clamp(0.0, 1.0)) * _bloc;
  }

  double get kmCourse => objectifsCourse.where((o) => o.$1 == objectif).firstOrNull?.$2 ?? 0;
  bool get course => kmCourse > 0;
  String get titre => course ? objectifsCourse.firstWhere((o) => o.$1 == objectif).$3 : objectifsProgres.firstWhere((o) => o.$1 == objectif).$3;

  Map<String, dynamic> toJson() => {
        'o': objectif, 'f': fin.toIso8601String(), 'j': jours, 'd': debut.toIso8601String(), 'b': bilan?.toIso8601String(), 'p': pause?.toIso8601String(), //
        'c': conseil, 'y': rythme, 'v': version, 'h': temps, 'g': gain, 'a': depart, 'q': gainDepuis?.toIso8601String(), 's': [for (final s in seances) s.toJson()],
      };
  static Plan fromJson(Map j) => Plan(objectif: '${j['o']}', fin: jour(DateTime.parse('${j['f']}')), jours: [for (final x in j['j'] as List) (x as num).toInt()], debut: jour(DateTime.parse('${j['d']}')))
    ..bilan = j['b'] == null ? null : jour(DateTime.parse('${j['b']}'))
    ..pause = j['p'] == null ? null : jour(DateTime.parse('${j['p']}'))
    ..conseil = '${j['c'] ?? ''}'
    ..rythme = '${j['y'] ?? 'garde'}'
    ..version = (j['v'] as num?)?.toInt() ?? 1
    ..temps = (j['h'] as num?)?.toInt() ?? -1
    ..gain = (j['g'] as num?)?.toDouble() ?? 0
    ..depart = (j['a'] as num?)?.toDouble() ?? 0
    ..gainDepuis = j['q'] == null ? null : jour(DateTime.parse('${j['q']}'))
    ..seances = [for (final s in j['s'] as List) Seance.fromJson(s as Map)];

  /// Sortie longue à atteindre pour l'objectif
  /// Avec du temps devant soi ([sem] semaines), on court la distance complète bien avant le jour J (sauf marathon).
  double cible(double plusLongue, [int sem = 0]) => switch (objectif) {
        '5' => 6,
        '10' => 11,
        '15' => sem >= 14 ? 16 : 14,
        'semi' => sem >= 14 ? 21.1 : 18,
        'marathon' => 30,
        'vite' => math.max(8, plusLongue),
        'cardio' => (plusLongue * 1.4).clamp(8, 16).toDouble(),
        'loin' => (plusLongue * 1.7).clamp(10, 25).toDouble(),
        _ => plusLongue.clamp(4, 14).toDouble(),
      };
}

/// Gain de vitesse réaliste (part de l'allure) selon le nombre de semaines.
/// Repères publiés chez des coureurs amateurs, tous déjà entraînés :
/// 38 s sur 5 km en 8 semaines (doi 10.1111/sms.12356), 3 à 5 % sur 10 km en 10 semaines (doi 10.1123/ijspp.2012-0350).
double gainRealiste(double semaines) {
  const l = [(0.0, 0.0), (4.0, .015), (8.0, .03), (12.0, .04), (16.0, .05)];
  for (var i = 1; i < l.length; i++) {
    if (semaines <= l[i].$1) return l[i - 1].$2 + (l[i].$2 - l[i - 1].$2) * (semaines - l[i - 1].$1) / (l[i].$1 - l[i - 1].$1);
  }
  return .05;
}

/// Temps probable sur [km] d'après une sortie de [k] km en [s] secondes (formule de Riegel, exposant 1,06)
double predire(double k, double s, double km) => s * math.pow(km / k, 1.06);

/// Avis honnête sur un temps visé : (code, phrase)
(String, String) avisTemps(int vise, double actuel, double semaines) {
  if (actuel <= 0) return ('?', 'Je n\u2019ai pas encore de sortie de 3 km pour juger. On ajustera après tes prochaines sorties.');
  final g = 1 - vise / actuel, r = gainRealiste(semaines);
  if (g <= 0) return ('ok', 'À ta portée dès maintenant si tu tiens la distance. On travaille surtout l\u2019endurance.');
  if (g <= r * .6 + .0001) return ('ok', 'Objectif prudent : très faisable en suivant les séances.');
  if (g <= r + .0001) return ('ok', 'Objectif réaliste avec le temps que tu as.');
  if (g <= r * 1.4 + .0001) return ('dur', 'Objectif ambitieux : possible, mais pas garanti.');
  return ('non', 'Trop rapide par rapport à tes sorties actuelles. Vise plutôt un palier, et on relèvera l\u2019objectif si tes stats montent.');
}

/// (nom, part du gain réaliste, explication)
const niveauxGain = <(String, double, String)>[
  ('Prudent', .6, 'Presque sûr si tu suis les séances'),
  ('Réaliste', 1, 'Ce qu\u2019on observe en moyenne'),
  ('Ambitieux', 1.4, 'Possible, mais pas garanti'),
];

double _demi(double k) => (k * 2).round() / 2;

/// Écart en jours entre deux jours de semaine (0 à 3)
int _ecart(int a, int b) {
  final d = (a - b).abs();
  return math.min(d, 7 - d);
}

/// Jours conseillés pour [n] séances par semaine : espacés, sortie longue le dimanche
List<int> joursConseilles(int n) => switch (n) { 1 => [7], 2 => [3, 7], 3 => [2, 4, 7], 4 => [2, 4, 5, 7], _ => [1, 2, 4, 5, 7] };

/// (Re)construit les séances à partir de [depuis], sans toucher à celles déjà faites.
/// Renvoie la plus longue sortie prévue.
double construire(Plan p, Niveau niv, DateTime depuis) {
  p.seances = [for (final s in p.seances) if (s.date.isBefore(depuis) || s.etat == 'faite') s];
  final pris = {for (final s in p.seances) s.date};
  final jours = [...p.jours]..sort();
  if (jours.isEmpty) return 0;
  final longJour = jours.contains(7) ? 7 : jours.contains(6) ? 6 : jours.last;
  // séance rapide : jamais la veille ni le lendemain de la sortie longue ou d'une autre séance dure
  final rapides = <int>[];
  final libres = [for (final j in jours) if (j != longJour) j]..sort((a, b) => _ecart(b, longJour).compareTo(_ecart(a, longJour)));
  final maxRapides = jours.length < (p.objectif == 'cardio' ? 4 : 3) ? 0 : ((p.objectif == 'vite' || p.course && p.temps > 0 && p.gain >= .035 && niv.kmSemaine >= 20) && jours.length >= 4 ? 2 : 1);
  for (final j in libres) {
    if (rapides.length < maxRapides && _ecart(j, longJour) >= 2 && rapides.every((r) => _ecart(r, j) >= 2)) rapides.add(j);
  }

  final cible = p.cible(niv.plusLongue, joursEntre(p.debut, p.fin) ~/ 7);
  final monte = p.objectif == 'forme' || p.rythme != 'monte' ? 0.0 : 1.0;
  final fact = p.rythme == 'baisse' ? .8 : 1.0;
  var longue = (math.max(niv.plusLongue * .9, 3.0) * fact).clamp(3.0, math.max(3.0, cible)).toDouble();
  var volume = math.max(niv.kmSemaine * fact, jours.length * 3.0);
  if (monte > 0) {
    longue = math.max(3.0, math.min(cible, niv.plusLongue + (niv.plusLongue * .1).clamp(.5, 1.5)));
    // la semaine dernière compte, sans jamais dépasser de 30 % la moyenne du mois
    volume = math.max(volume, math.min(niv.derniere, niv.kmSemaine * 1.3)) * 1.08;
  }
  // la sortie longue ne prend pas toute la semaine
  if (jours.length > 1) longue = math.min(longue, math.max(3.0, volume * .6));
  final hausse = p.objectif == 'forme' ? 0.0 : p.objectif == 'vite' ? .03 : p.objectif == 'cardio' ? .06 : .10;

  final l0 = lundi(depuis), lf = lundi(p.fin), ld = lundi(p.debut);
  final n = joursEntre(l0, lf) ~/ 7 + 1;
  final affutage = !p.course ? 0 : p.kmCourse > 40 ? 2 : p.kmCourse > 14 ? 1 : 0;
  var pic = 0.0;
  // distance atteinte : on l'entretient par cycles de 4 semaines calés sur la course (75 %, 90 %, 100 %, repos),
  // la dernière grande sortie tombant 3 semaines avant le jour J
  var atteint = p.course && (niv.plusLongue >= cible * .95 || p.seances.any((s) => s.type == 'longue' && s.etat == 'faite' && s.km >= cible * .95) && niv.plusLongue >= cible * .6);
  var depuisPic = atteint ? niv.depuis ~/ 7 + 1 : 9; // semaines depuis la dernière grande sortie
  for (var i = 0; i < n; i++) {
    final lu = plusJours(l0, 7 * i);
    final num = joursEntre(ld, lu) ~/ 7; // n° de semaine depuis le début du programme
    final avantFin = n - 1 - i;
    final semCourse = p.course && avantFin == 0;
    final affute = p.course && !semCourse && avantFin <= affutage;
    final legere = !semCourse && !affute && (atteint ? avantFin % 4 == 2 : num % 4 == 3); // une semaine sur 4 pour récupérer
    if (i > 0 && !semCourse && !affute && !legere) {
      longue = math.min(cible, longue + (longue * hausse).clamp(0.0, 2.0));
      volume *= 1 + hausse * .9;
    }
    if (atteint) {
      longue = cible;
      volume = math.min(volume, cible * 1.9);
    }
    final onde = !atteint || affute ? 1.0 : switch (avantFin % 4) { 3 => depuisPic < 2 ? .75 : 1.0, 0 => depuisPic < 2 ? .75 : .9, 1 => .75, _ => .7 };
    depuisPic = onde == 1.0 && atteint ? 1 : depuisPic + 1;
    final k = semCourse ? .45 : affute ? (avantFin == 2 ? .75 : .6) : legere ? .75 : 1.0;
    final kmLong = _demi(math.max(3, longue * math.min(k, onde)));
    if (!semCourse) pic = math.max(pic, kmLong);
    if (!atteint && p.course && !semCourse && kmLong >= cible * .95) {
      atteint = true;
      depuisPic = 1;
    }
    final autres = jours.length - 1;
    final kmAutre = autres == 0 ? 0.0 : _demi(((volume * k - kmLong) / autres).clamp(3.0, math.max(3.0, math.min(12.0, longue * .75))).toDouble());
    for (final j in jours) {
      final d = plusJours(lu, j - 1);
      if (d.isBefore(depuis) || d.isAfter(p.fin) || pris.contains(d)) continue;
      if (p.pause != null && d.isBefore(p.pause!)) continue;
      if (p.course && joursEntre(d, p.fin) <= 1) continue; // la veille : repos
      Seance s;
      if (semCourse) {
        s = Seance(d, 'footing', math.min(5, kmAutre == 0 ? 4 : kmAutre), 'Très tranquille, pour garder les jambes fraîches avant la course.');
      } else if (j == longJour) {
        s = Seance(d, 'longue', kmLong, 'À l\u2019aise du début à la fin : tu dois pouvoir parler. Emporte à boire au-delà d\u2019une heure.');
      } else if (rapides.contains(j) && !legere && !(p.course && p.temps == 0 && num.isOdd) && (niv.kmSemaine >= 12 || num >= 3)) {
        s = _rapide(d, num + (rapides.indexOf(j) == 1 ? 1 : 0), affute);
      } else if (_ecart(j, longJour) == 1 && jours.length >= 4) {
        s = Seance(d, 'recup', _demi(math.max(3, kmAutre * .7)), 'Récupération : tout doux, sans regarder le chrono.');
      } else {
        s = Seance(d, 'footing', kmAutre, niv.kmSemaine < 6 ? 'Alterne 2 min de course facile et 1 min de marche, sans forcer.' : 'Allure facile : tu dois pouvoir faire des phrases entières.');
      }
      p.seances.add(s);
    }
  }
  if (p.course && !p.seances.any((s) => s.type == 'course')) p.seances.add(Seance(p.fin, 'course', p.kmCourse, 'C\u2019est le grand jour ! Pars plus doucement que tu n\u2019en as envie.'));
  p.seances.sort((a, b) => a.date.compareTo(b.date));
  p.version = 2;
  return pic;
}

Seance _rapide(DateTime d, int num, bool affute) {
  const e = '10 à 15 min d\u2019échauffement facile, puis ', f = ', et 10 min de retour au calme.';
  final x = affute ? 0 : math.min(num ~/ 3, 4);
  final genre = num % 3, rep = genre == 1 ? 2 + x ~/ 2 : 6 + x;
  // 20 min faciles + les répétitions, à environ 6'40 /km
  final km = _demi((1200 + rep * (genre == 1 ? 600 : genre == 0 ? 120 : 105)) / 400);
  return switch (genre) {
    0 => Seance(d, 'fractionne', km, '$e${6 + x} × 1 min vite / 1 min en trottinant$f')..rep = 6 + x,
    1 => Seance(d, 'allure', km, '$e${2 + x ~/ 2} × 8 min à allure soutenue (quelques mots, pas plus) / 2 min facile$f')..rep = 2 + x ~/ 2,
    _ => Seance(d, 'cotes', km, '$e${6 + x} montées de 30 s en côte, redescente tranquille$f')..rep = 6 + x,
  };
}

/// Premier jour où la sortie longue couvre déjà la distance de la course
DateTime? pretLe(Plan p) => p.course ? p.seances.where((s) => s.type == 'longue' && s.etat != 'manquee' && s.km >= p.kmCourse * .94).firstOrNull?.date : null;

/// Grandes étapes vers la course : (km, date prévue de la première sortie longue de cette distance)
List<(double, DateTime)> etapesCles(Plan p) {
  if (!p.course) return const [];
  final out = <(double, DateTime)>[];
  for (final k in [5.0, 10.0, 15.0, 20.0, 25.0, 30.0]) {
    if (k >= p.kmCourse * .94) break;
    final s = p.seances.where((s) => s.type == 'longue' && s.etat != 'manquee' && s.km >= k).firstOrNull;
    if (s != null) out.add((k, s.date));
  }
  final d = pretLe(p);
  if (d != null) out.add((p.kmCourse, d));
  return out;
}

/// La préparation atteint-elle une sortie longue suffisante pour la course ?
bool delaiSerre(Plan p, double pic) => p.course && pic < switch (p.objectif) { '5' => 4, '10' => 8, '15' => 11, 'semi' => 15, _ => 26 };

/// Met à jour le plan : valide les séances courues, décale les séances loupées, fait le bilan du lundi.
/// Renvoie les messages à montrer.
List<String> ajuster(Plan p, List<Fait> faits, DateTime maintenant) {
  final auj = jour(maintenant);
  final msg = <String>[];
  // 1. séances courues (le jour même d'abord, sinon à 2 jours près dans la même semaine)
  final pris = {for (final s in p.seances) if (s.sortie != null) s.sortie!};
  for (final ecart in const [0, 1, 2]) {
    for (final s in p.seances) {
      if (s.etat != 'prevue') continue;
      for (final f in faits) {
        final d = jour(f.date);
        if (pris.contains(f.id) || d.isBefore(p.debut) || joursEntre(d, s.date).abs() != ecart || lundi(d) != lundi(s.date)) continue;
        if (s.type == 'course' && ecart > 0) continue;
        if (f.km < s.km * (ecart == 0 ? .6 : .8)) continue;
        s
          ..etat = 'faite'
          ..sortie = f.id
          ..date = d;
        pris.add(f.id);
        break;
      }
    }
  }
  // 2. séances loupées : décalées dans la semaine si un jour convient, sinon laissées de côté
  for (final s in [...p.seances]) {
    if (s.etat != 'prevue' || !s.date.isBefore(auj)) continue;
    final d = s.type == 'course' ? null : jourLibre(p, s, auj, plusJours(lundi(s.date), 6));
    if (d == null) {
      s.etat = 'manquee';
    } else {
      s
        ..date = d
        ..deplacee = true;
      msg.add('${nomSeance(s.type)} loupée : je l\u2019ai décalée à ${nomJour(d)}.');
    }
  }
  p.seances.sort((a, b) => a.date.compareTo(b.date));
  // 3. bilan du lundi
  final lu = lundi(auj);
  if (p.bilan != null && p.bilan!.isBefore(lu) && !auj.isAfter(p.fin)) {
    msg.add(_bilan(p, faits, auj));
  }
  return msg;
}

String _bilan(Plan p, List<Fait> faits, DateTime auj) {
  final lu = lundi(auj), av = plusJours(lu, -7);
  final sem = [for (final s in p.seances) if (!s.date.isBefore(av) && s.date.isBefore(lu)) s];
  final faites = sem.where((s) => s.etat == 'faite').length;
  final dures = sem.where((s) => s.ressenti == 3).length;
  final niv = Niveau.de(faits, auj);
  if (sem.isEmpty) {
    p.rythme = 'garde';
    p.conseil = 'Pas de séance prévue la semaine dernière : on reprend à ton niveau actuel.';
  } else if (faites * 2 < sem.length) {
    p.rythme = 'baisse';
    p.conseil = '$faites séance${faites > 1 ? 's' : ''} sur ${sem.length} la semaine dernière : j\u2019allège pour repartir en douceur, sans rattraper.';
  } else if (dures >= 2) {
    p.rythme = 'garde';
    p.conseil = 'Tu as trouvé $dures séances dures : je n\u2019augmente pas cette semaine.';
  } else if (faites == sem.length || faites >= 3 && faites >= sem.length - 1) {
    p.rythme = p.objectif == 'forme' ? 'garde' : 'monte';
    p.conseil = p.objectif == 'forme' ? '$faites séances sur ${sem.length} : parfait, on garde ce rythme.' : '$faites séance${faites > 1 ? 's' : ''} sur ${sem.length} : bravo, j\u2019augmente un petit peu.';
  } else {
    p.rythme = 'garde';
    p.conseil = '$faites séance${faites > 1 ? 's' : ''} sur ${sem.length} : on reste au même niveau cette semaine.';
  }
  p.bilan = lu;
  // la séance déjà courue aujourd'hui reste en place
  construire(p, niv, auj);
  return p.conseil;
}

/// Premier jour libre entre [de] et [a], sans coller deux séances dures
DateTime? jourLibre(Plan p, Seance s, DateTime de, DateTime a) {
  for (var d = de; !d.isAfter(a); d = plusJours(d, 1)) {
    if (p.course && joursEntre(d, p.fin) <= 1) return null;
    final autres = [for (final x in p.seances) if (x != s && x.etat != 'manquee') x];
    if (autres.any((x) => x.date == d)) continue;
    if (s.dure && autres.any((x) => x.dure && joursEntre(x.date, d).abs() == 1)) continue;
    return d;
  }
  return null;
}

String nomJour(DateTime d) => const ['lundi', 'mardi', 'mercredi', 'jeudi', 'vendredi', 'samedi', 'dimanche'][d.weekday - 1];

String nomSeance(String t) => switch (t) {
      'longue' => 'Sortie longue',
      'fractionne' => 'Séance de fractionné',
      'cotes' => 'Séance de côtes',
      'allure' => 'Séance d\u2019allure',
      'recup' => 'Sortie de récupération',
      'course' => 'Course',
      _ => 'Sortie footing',
    };
