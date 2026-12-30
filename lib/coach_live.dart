import 'coach_plan.dart';

/// Une étape de la séance en cours
class Etape {
  const Etape(this.type, this.duree, [this.n = 0, this.sur = 0]);
  final String type; // chauffe, vite, soutenu, cote, repos, retour, facile
  final int duree; // secondes (0 : jusqu'à la distance prévue)
  final int n, sur; // répétition n sur …
}

List<Etape> etapesDe(Seance s) {
  final (t, effort, repos) = switch (s.type) { 'fractionne' => ('vite', 60, 60), 'cotes' => ('cote', 30, 75), 'allure' => ('soutenu', 480, 120), _ => ('', 0, 0) };
  if (t.isEmpty || s.rep == 0) return const [Etape('facile', 0)];
  return [
    const Etape('chauffe', 600),
    for (var i = 1; i <= s.rep; i++) ...[Etape(t, effort, i, s.rep), Etape('repos', repos, i, s.rep)],
    const Etape('retour', 600),
  ];
}

String nomEtape(Etape e) => switch (e.type) {
      'chauffe' => 'Échauffement',
      'vite' => 'Vite ${e.n}/${e.sur}',
      'soutenu' => 'Allure soutenue ${e.n}/${e.sur}',
      'cote' => 'Côte ${e.n}/${e.sur}',
      'repos' => 'Récupération',
      'retour' => 'Retour au calme',
      _ => 'Allure facile',
    };

/// Le coach pendant la course : annonce les étapes et corrige l'allure dans les écouteurs
class CoachLive {
  CoachLive(this.seance, this.allure, [this.visee = 0, this.bpmFacile = 0, this.viteVisee = 0]) : etapes = etapesDe(seance);
  final Seance seance;
  final double allure; // allure moyenne récente en s/km (0 : inconnue)
  final double visee; // allure soutenue visée ce jour (0 : pas d'objectif de vitesse)
  final double viteVisee; // allure à battre pendant les minutes rapides
  final int bpmFacile; // cœur à ne pas dépasser en allure facile (0 : inconnu)
  final List<Etape> etapes;
  int _haut = 0; // secondes de suite au-dessus
  int i = -1;
  int debut = 0; // seconde de début de l'étape
  int _dernier = 0; // dernière correction d'allure
  int _vu = -1;
  bool _moitie = false, _dix = false, fini = false;
  final _pts = <(int, double)>[];

  bool get intervalles => etapes.length > 1;
  Etape? get etape => fini || i < 0 ? null : etapes[i];
  int reste(int sec) => etape == null || etape!.duree == 0 ? 0 : (etape!.duree - (sec - debut)).clamp(0, etape!.duree);

  String _debutEtape(Etape e) => switch (e.type) {
        'chauffe' => 'On commence par dix minutes d\u2019échauffement, tranquille.',
        'vite' => 'C\u2019est parti, une minute vite ! ${e.n} sur ${e.sur}.',
        'soutenu' => 'Huit minutes à allure soutenue. ${e.n} sur ${e.sur}.',
        'cote' => 'Trente secondes en montée, petites foulées ! ${e.n} sur ${e.sur}.',
        'repos' => e.n == e.sur ? 'Bravo, c\u2019était la dernière. Récupère.' : 'Stop, récupère ${e.duree == 60 ? 'une minute' : e.duree == 120 ? 'deux minutes' : 'en redescendant'}. Trottine ou marche.',
        'retour' => 'Dix minutes tranquilles pour finir.',
        _ => switch (seance.type) {
            'longue' => 'Sortie longue. On part doucement, tu dois pouvoir parler.',
            'recup' => 'Sortie de récupération. Tout doux aujourd\u2019hui.',
            'course' => 'C\u2019est le grand jour ! Ne pars pas trop vite.',
            _ => 'Footing facile. Tu dois pouvoir parler.',
          },
      };

  /// À appeler chaque seconde ; renvoie ce que le coach doit dire (ou null)
  String? tick(int sec, double metres, [int bpm = 0]) {
    if (fini || sec == _vu) return null;
    _vu = sec;
    _pts.add((sec, metres));
    while (_pts.length > 2 && sec - _pts.first.$1 > 20) {
      _pts.removeAt(0);
    }
    if (i < 0) return _suivante(sec);
    final e = etapes[i], t = sec - debut;
    if (e.duree > 0 && t >= e.duree) return _suivante(sec);
    if (e.duree == 0) {
      if (metres >= seance.km * 1000) {
        fini = true;
        return 'Séance terminée, bravo ! Finis en marchant quelques minutes.';
      }
      if (!_moitie && metres >= seance.km * 500) {
        _moitie = true;
        return 'Tu es à la moitié. Relâche les épaules.';
      }
    } else if (!_dix && e.duree - t <= 10 && e.duree >= 30) {
      _dix = true;
      return e.type == 'repos' ? (e.n == e.sur ? null : 'Prépare-toi, dix secondes.') : e.type == 'chauffe' ? 'On va accélérer dans dix secondes.' : e.type == 'retour' ? null : 'Encore dix secondes, tiens bon !';
    }
    // cœur trop haut pendant 30 s sur une allure facile
    final facile = seance.type != 'course' && (e.type == 'facile' || e.type == 'retour');
    _haut = facile && bpmFacile > 0 && bpm > bpmFacile ? _haut + 1 : 0;
    if (_haut >= 30 && t > 300 && sec - _dernier >= 90) {
      _haut = 0;
      _dernier = sec;
      return 'Ton cœur monte. Ralentis, ou marche une minute.';
    }
    return _corrige(e, sec, t);
  }

  String? _suivante(int sec) {
    i++;
    debut = sec;
    _dix = false;
    _dernier = sec;
    _pts.removeRange(0, _pts.length - 1); // l'allure de l'étape d'avant ne compte plus
    if (i >= etapes.length) {
      fini = true;
      return 'Séance terminée, bravo ! Finis en marchant quelques minutes.';
    }
    return _debutEtape(etapes[i]);
  }

  /// Allure des 20 dernières secondes, comparée à celle attendue
  String? _corrige(Etape e, int sec, int t) {
    if (allure <= 0 || seance.type == 'course' || e.type == 'cote' || e.type == 'repos') return null;
    final court = e.type == 'vite';
    if (t < (court ? 20 : 45) || sec - _dernier < (court ? 20 : 75)) return null;
    final ds = _pts.last.$1 - _pts.first.$1, dm = _pts.last.$2 - _pts.first.$2;
    if (ds < 15 || dm < 15) return null;
    final p = ds / dm * 1000 / allure; // 1 = allure habituelle, moins = plus vite
    final v = visee > 0 ? ds / dm * 1000 / visee : 0.0; // comparé à l'objectif de vitesse
    final mot = switch (e.type) {
      'vite' when viteVisee > 0 => ds / dm * 1000 > viteVisee ? 'Plus vite, si tu te sens bien !' : null,
      'soutenu' when visee > 0 => v < .95 ? 'Un peu moins vite, garde de la réserve.' : v > 1.04 ? 'Accélère un tout petit peu.' : 'Parfait, tu es à la bonne allure.',
      'vite' => p > .93 ? 'Plus vite, si tu te sens bien !' : null,
      'soutenu' => p < .84 ? 'Un peu moins vite, garde de la réserve.' : p > .98 ? 'Accélère un tout petit peu.' : null,
      _ => p < (seance.type == 'recup' ? 1.0 : seance.type == 'longue' ? .97 : .94) ? 'Ralentis un peu, tu vas trop vite pour cette séance.' : null,
    };
    if (mot != null) _dernier = sec;
    return mot;
  }
}
