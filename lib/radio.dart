import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'look.dart';
import 'main.dart';

class Station {
  const Station(this.name, this.url, [this.logo]);
  final String name;
  final String url;
  final String? logo;
}

String _flat(String s) => s.toLowerCase().replaceAll(RegExp('[éèêë]'), 'e').replaceAll(RegExp('[àâä]'), 'a').replaceAll(RegExp('[ôö]'), 'o').replaceAll(RegExp('[îï]'), 'i').replaceAll(RegExp('[ùûü]'), 'u').replaceAll(RegExp('[^a-z0-9]'), '');

/// Raccourcis : nom affiché, mot cherché dans l'annuaire, flux de secours
class _Fav {
  const _Fav(this.name, this.query, this.backup);
  final String name, query, backup;
}

const _favs = [
  _Fav('Fun Radio', 'fun radio', 'https://icecast.funradio.fr/fun-1-44-128'),
  _Fav('Skyrock', 'skyrock', 'https://icecast.skyrock.net/s/natio_mp3_128k'),
  _Fav('Chérie FM', 'cherie fm', 'https://scdn.nrjaudio.fm/adwz1/fr/30201/mp3_128.mp3'),
  _Fav('Mouv\u2019', 'mouv', 'https://icecast.radiofrance.fr/mouv-midfi.mp3'),
];

const _hosts = ['https://de1.api.radio-browser.info', 'https://fr1.api.radio-browser.info', 'https://nl1.api.radio-browser.info'];

/// Lecteur radio unique : la radio continue pendant la course, et s'arrête avec elle
class RadioPlayer {
  RadioPlayer._();
  static final I = RadioPlayer._();
  final AudioPlayer _p = AudioPlayer();
  final ValueNotifier<String?> now = ValueNotifier(null);
  final ValueNotifier<bool> loading = ValueNotifier(false);
  final ValueNotifier<String?> error = ValueNotifier(null);
  Timer? _duck;

  /// Cherche des radios (annuaire communautaire radio-browser), France d'abord
  Future<List<Station>> search(String q, {bool france = true, int limit = 10}) async {
    for (final h in _hosts) {
      try {
        final uri = Uri.parse('$h/json/stations/search').replace(queryParameters: {
          'name': q,
          if (france) 'countrycode': 'FR',
          'hidebroken': 'true',
          'order': 'clickcount',
          'reverse': 'true',
          'limit': '$limit',
        });
        final r = await http.get(uri, headers: {'User-Agent': 'Porcerun/1.0'}).timeout(const Duration(seconds: 8));
        if (r.statusCode != 200) continue;
        final l = jsonDecode(r.body) as List;
        final out = <Station>[];
        for (final x in l) {
          final url = '${x['url_resolved'] ?? ''}';
          if (url.isEmpty || x['hls'] == 1) continue;
          final fav = '${x['favicon'] ?? ''}'.trim();
          out.add(Station('${x['name']}'.trim(), url, fav.startsWith('http') ? fav : null));
        }
        return out;
      } catch (_) {}
    }
    return [];
  }

  Future<bool> play(Station s) async {
    loading.value = true;
    error.value = null;
    try {
      await _p.stop();
      await _p.setUrl(s.url).timeout(const Duration(seconds: 12));
      await _p.setVolume(1);
      unawaited(_p.play());
      now.value = s.name;
      _saveLast(s);
      return true;
    } catch (_) {
      now.value = null;
      return false;
    } finally {
      loading.value = false;
    }
  }

  /// Logos des raccourcis (pris dans l'annuaire), gardés en mémoire
  final ValueNotifier<Map<String, String>> logos = ValueNotifier({});
  bool _logosLoading = false;

  Future<void> loadLogos() async {
    if (_logosLoading || logos.value.length >= _favs.length) return;
    _logosLoading = true;
    final m = Map<String, String>.from(logos.value);
    for (final f in _favs) {
      if (m.containsKey(f.name)) continue;
      final l = await search(f.query, limit: 8);
      for (final s in l) {
        if (s.logo != null && _flat(s.name).contains(_flat(f.query.split(' ').first))) {
          m[f.name] = s.logo!;
          break;
        }
      }
      logos.value = Map.of(m);
    }
    _logosLoading = false;
  }

  /// Un raccourci : on essaie l'annuaire (jusqu'à 6 flux), puis le flux de secours
  Future<void> playFav(_Fav f) async {
    loading.value = true;
    error.value = null;
    final key = _flat(f.query.split(' ').first);
    var cands = (await search(f.query, limit: 12)).where((s) => _flat(s.name).contains(key)).toList();
    if (cands.isEmpty) cands = (await search(f.query, france: false, limit: 12)).where((s) => _flat(s.name).contains(key)).toList();
    for (final s in cands.take(6)) {
      if (await play(Station(f.name, s.url))) return;
    }
    if (await play(Station(f.name, f.backup))) return;
    error.value = 'Impossible de lancer ${f.name} pour l\u2019instant.';
    loading.value = false;
  }

  Future<void> _saveLast(Station s) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString('radio_last', jsonEncode({'n': s.name, 'u': s.url}));
    } catch (_) {}
  }

  /// Relance la dernière radio écoutée (si rien ne joue déjà)
  Future<void> startLast() async {
    if (now.value != null || loading.value) return;
    try {
      final p = await SharedPreferences.getInstance();
      final j = p.getString('radio_last');
      if (j == null) return;
      final m = jsonDecode(j) as Map;
      await play(Station('${m['n']}', '${m['u']}'));
    } catch (_) {}
  }

  Future<void> stop() async {
    _duck?.cancel();
    try {
      await _p.stop();
    } catch (_) {}
    now.value = null;
  }

  void baisse() {
    _duck?.cancel();
    if (now.value != null) _p.setVolume(.2);
  }

  void remonte() {
    _duck?.cancel();
    if (now.value != null) _p.setVolume(1);
  }

  /// Baisse la radio quand la voix du guidage parle
  void duck() {
    if (now.value == null) return;
    _p.setVolume(.25);
    _duck?.cancel();
    _duck = Timer(const Duration(seconds: 6), () => _p.setVolume(1));
  }
}

void showRadioSheet(BuildContext context) {
  RadioPlayer.I.loadLogos();
  final ctl = TextEditingController();
  var results = <Station>[];
  var searching = false;
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => StatefulBuilder(
      builder: (c, set) {
        final r = RadioPlayer.I;
        Future<void> go() async {
          final q = ctl.text.trim();
          if (q.isEmpty) return;
          set(() => searching = true);
          var l = await r.search(q);
          if (l.isEmpty) l = await r.search(q, france: false);
          set(() {
            results = l;
            searching = false;
          });
        }

        return Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, MediaQuery.of(c).viewInsets.bottom + 20),
          child: SingleChildScrollView(
            child: ValueListenableBuilder<String?>(
              valueListenable: r.now,
              builder: (_, now, __) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('📻 Radio', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
                const SizedBox(height: 4),
                ValueListenableBuilder<bool>(
                  valueListenable: r.loading,
                  builder: (_, ld, __) => Text(ld ? 'Chargement…' : now == null ? 'Choisis une radio, elle jouera pendant ta sortie.' : 'En écoute : $now', style: const TextStyle(color: kMuted)),
                ),
                ValueListenableBuilder<String?>(
                  valueListenable: r.error,
                  builder: (_, e, __) => e == null ? const SizedBox.shrink() : Padding(padding: const EdgeInsets.only(top: 4), child: Text(e, style: const TextStyle(color: kOrange))),
                ),
                const SizedBox(height: 10),
                ValueListenableBuilder<Map<String, String>>(
                  valueListenable: r.logos,
                  builder: (_, lg, __) => Wrap(spacing: 10, runSpacing: 10, children: [
                    for (final f in _favs)
                      GestureDetector(
                        onTap: () => r.playFav(f),
                        child: Container(
                          width: 74,
                          height: 74,
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: now == f.name ? kOrange : const Color(0xFFE5E5E2), width: now == f.name ? 3 : 1),
                          ),
                          child: lg[f.name] == null
                              ? Center(child: Text(f.name, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12)))
                              : Image.network(lg[f.name]!, fit: BoxFit.contain, errorBuilder: (_, __, ___) => Center(child: Text(f.name, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12)))),
                        ),
                      ),
                  ]),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: ctl,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => go(),
                  decoration: InputDecoration(
                    hintText: 'Chercher une autre radio',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: IconButton(icon: const Icon(Icons.arrow_forward), onPressed: go),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                ),
                if (searching) const Padding(padding: EdgeInsets.all(14), child: Center(child: CircularProgressIndicator())),
                for (final s in results)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: s.logo != null ? SizedBox(width: 32, height: 32, child: Image.network(s.logo!, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const Icon(Icons.radio, color: kOrange))) : Icon(now == s.name ? Icons.graphic_eq : Icons.radio, color: kOrange),
                    title: Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                    onTap: () async {
                      final ok = await r.play(s);
                      if (!ok) r.error.value = 'Cette radio ne répond pas, essaie-en une autre.';
                    },
                  ),
                if (now != null) ...[
                  const SizedBox(height: 10),
                  SizedBox(width: double.infinity, child: OutlinedButton.icon(onPressed: r.stop, icon: const Icon(Icons.stop), label: const Text('Arrêter la radio'))),
                ],
              ]),
            ),
          ),
        );
      },
    ),
  );
}
