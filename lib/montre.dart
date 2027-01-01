import 'dart:io';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'data.dart';
import 'fichiers.dart';
import 'look.dart';
import 'main.dart' show Glass, km1, kMuted;
import 'sante.dart';
import 'social.dart' show me;

/// « Quelle montre as-tu ? » puis les réglages à faire pour cette montre
Future<String?> choisirMontre(BuildContext context) => showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(
        title: const Text('Quelle montre as-tu ?'),
        children: [
          for (final (nom, ic) in const [('Garmin', Icons.watch), ('Apple Watch', Icons.watch_outlined), ('Une autre montre', Icons.watch_later_outlined)])
            if (nom != 'Apple Watch' || Platform.isIOS)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(c, nom),
                child: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Row(children: [Icon(ic, color: kYellow), const SizedBox(width: 12), Text(nom, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700))])),
              ),
          SimpleDialogOption(onPressed: () => Navigator.pop(c, 'aucune'), child: const Padding(padding: EdgeInsets.symmetric(vertical: 6), child: Text('Je n\u2019ai pas de montre', style: TextStyle(fontSize: 16)))),
        ],
      ),
    );

/// À l'ouverture : une seule question tant qu'aucune course n'est arrivée d'une montre
Future<void> askSanteOnce(BuildContext context) async {
  final p = await SharedPreferences.getInstance();
  if (p.getString('santeSync') != null || p.getBool('aideMontreVue') == true || p.getString('watchKind') == 'aucune') return;
  if (!context.mounted) return;
  final w = await choisirMontre(context);
  await p.setBool('aideMontreVue', true);
  if (w == null) return;
  await p.setString('watchKind', w);
  if (w == 'aucune' || !context.mounted) return;
  await Navigator.push(context, MaterialPageRoute(builder: (_) => MontrePage(montre: w)));
}

/// Autorisations Android : (nom court, titre, à quoi ça sert)
const autorisations = <(String, String, String)>[
  ('READ_EXERCISE', 'Exercice', 'Pour que tes courses arrivent. Indispensable.'),
  ('READ_DISTANCE', 'Distance', 'Pour avoir les kilomètres et l\u2019allure. Indispensable.'),
  ('READ_HEART_RATE', 'Fréquence cardiaque', 'Pour voir ton cardio et aider le coach.'),
  ('READ_STEPS', 'Pas', 'Pour ta cadence.'),
  ('READ_TOTAL_CALORIES_BURNED', 'Calories', 'Pour les calories de chaque course.'),
  ('READ_HEALTH_DATA_HISTORY', 'Anciennes données', 'Pour retrouver tes courses de plus de 30 jours.'),
  ('READ_HEALTH_DATA_IN_BACKGROUND', 'Synchro automatique', 'Pour que tes courses arrivent toutes seules, vers 13 h, 19 h et 21 h, même appli fermée.'),
];

/// Donnée, ou impossible sur ce téléphone
bool _donnee(Set<String> d, String n) => d.contains(n) || (n == 'READ_HEALTH_DATA_IN_BACKGROUND' && d.contains('FOND_INDISPO'));

/// Android, une seule fois : s'il manque une autorisation, la page qui explique tout s'ouvre
Future<void> toutActiverOnce(BuildContext context) async {
  if (!Platform.isAndroid) return;
  final p = await SharedPreferences.getInstance();
  if (p.getBool('toutActiver2') == true || p.getString('watchKind') == 'aucune') return;
  if (p.getString('santeSync') == null && p.getBool('santeActif') != true) return;
  final d = await droitsSante();
  if (d == null || (tracesBloques == 0 && autorisations.every((a) => _donnee(d, a.$1))) || !context.mounted) return;
  await p.setBool('toutActiver2', true);
  if (!context.mounted) return;
  await Navigator.push(context, MaterialPageRoute(builder: (_) => MontrePage(montre: p.getString('watchKind'))));
}

/// Tout ce qu'il faut activer, avec l'état de chaque ligne et un seul bouton
class ActivationCarte extends StatelessWidget {
  const ActivationCarte({super.key, required this.droits, required this.busy, required this.insiste, required this.onActiver});
  final Set<String> droits;

  /// [insiste] : déjà demandé, il manque encore quelque chose
  final bool busy, insiste;
  final VoidCallback onActiver;

  @override
  Widget build(BuildContext context) {
    const vert = Color(0xFF2E9E5B), jaune = Color(0xFFE08A00);
    final traceOk = droits.contains('READ_EXERCISE_ROUTES') || (tracesOui > 0 && tracesBloques == 0);
    final tout = autorisations.every((a) => _donnee(droits, a.$1)) && tracesBloques == 0;
    Widget ligne(bool ok, String t, String d, String etat) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(ok ? Icons.check_circle : Icons.radio_button_unchecked, color: ok ? vert : jaune, size: 26),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(t, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
                Text(d, style: const TextStyle(fontSize: 15, height: 1.3)),
                Text(etat, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: ok ? vert : jaune)),
              ]),
            ),
          ]),
        );
    Widget pas(String n, String t) => Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('$n.  ', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)), Expanded(child: Text(t, style: const TextStyle(fontSize: 16, height: 1.35)))]),
        );
    return Glass(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(tout ? 'Tout est activé' : 'Active tout pour ta montre', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 21)),
        const SizedBox(height: 4),
        Text(tout ? 'Tu n\u2019as plus rien à faire ici.' : 'Android demande ton accord pour chaque information. Voici à quoi elles servent.', style: const TextStyle(fontSize: 16, height: 1.35)),
        const SizedBox(height: 8),
        for (final a in autorisations) ligne(droits.contains(a.$1), a.$2, a.$3, droits.contains(a.$1) ? 'Activé' : _donnee(droits, a.$1) ? 'Pas possible sur ce téléphone : ouvre l\u2019appli après ta course' : 'À activer'),
        ligne(
          traceOk,
          'Parcours GPS',
          'Pour voir ta course sur la carte. Ton départ et ton arrivée restent masqués aux autres.',
          traceOk ? 'Activé' : tracesBloques > 0 ? 'À activer' : tracesSans > 0 ? 'Ta montre ne l\u2019envoie pas : importe le fichier de ta course, en bas de la page' : 'Sera demandé après ta première course',
        ),
        if (!tout) ...[
          const SizedBox(height: 10),
          const Text('Ce qui va s\u2019ouvrir', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
          const SizedBox(height: 6),
          pas('1', 'Une liste d\u2019autorisations : touche « Tout autoriser », puis « Autoriser ».'),
          if (!traceOk) pas('2', 'Une fenêtre pour ton parcours GPS : accepte pour toutes tes courses si c\u2019est proposé, pas pour une seule.'),
          if (insiste) ...[
            const SizedBox(height: 6),
            const Text('Il manque encore quelque chose. Si aucune fenêtre ne s\u2019ouvre, ouvre Health Connect, puis Autorisations des applis, puis Porce\u2019run, et active tout, y compris les parcours.', style: TextStyle(fontSize: 16, height: 1.35, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            const SizedBox(width: double.infinity, child: OutlinedButton(onPressed: openSanteSettings, child: Text('Ouvrir Health Connect'))),
          ],
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              style: FilledButton.styleFrom(backgroundColor: kYellow, foregroundColor: Colors.white, minimumSize: const Size(0, 54)),
              onPressed: busy ? null : onActiver,
              child: Text(busy ? 'Un instant…' : 'Tout activer', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
            ),
          ),
        ],
      ]),
    );
  }
}

/// Ouvre l'aide. Après un échec, la page s'ouvre tout de suite et dit pourquoi ; la montre se choisit dessus si on ne la connaît pas
Future<void> aideMontre(BuildContext context, {String? resultat}) async {
  final p = await SharedPreferences.getInstance();
  var w = p.getString('watchKind');
  if (w == 'aucune') w = null;
  if (!context.mounted) return;
  if (w == null && resultat == null) {
    w = await choisirMontre(context);
    if (w == null) return;
    await p.setString('watchKind', w);
    if (w == 'aucune') return;
  }
  if (!context.mounted) return;
  await Navigator.push(context, MaterialPageRoute(builder: (_) => MontrePage(montre: w, resultat: resultat)));
}

class MontrePage extends StatefulWidget {
  const MontrePage({super.key, required this.montre, this.resultat});
  final String? montre;

  /// Résultat de la dernière lecture ; 'manque' : lecture réussie, mais il manque une course
  final String? resultat;
  @override
  State<MontrePage> createState() => _MontrePageState();
}

class _MontrePageState extends State<MontrePage> with WidgetsBindingObserver {
  late String? res = widget.resultat;
  late String? montre = widget.montre;
  bool busy = false, envoye = false;
  Set<String>? droits;
  bool demande = false;
  bool get ios => Platform.isIOS;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    relit();
  }

  // de retour de Health Connect : les coches se mettent à jour
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) relit();
  }

  Future<void> relit() async {
    final d = await droitsSante();
    if (mounted && d != null) setState(() => droits = d);
  }

  String get hub => ios ? 'Santé' : 'Health Connect';

  List<(String, String)> get etapes => switch (montre) {
        'Garmin' => [
            ios
                ? ('Dans Garmin Connect', 'Plus (en bas à droite) › Paramètres › Applications connectées › Apple Santé (ou Apple Health). Connecte, active TOUT, puis Autoriser.')
                : ('Dans Garmin Connect', 'Plus › Paramètres › Health Connect (parfois dans Applications connectées). Autorise TOUT. Il faut Android 14 ou plus et Garmin Connect à jour.'),
            ('Synchronise ta montre', 'Toujours dans Garmin Connect, attends que ta dernière course apparaisse.'),
          ],
        'Apple Watch' => [('Cours avec l\u2019app Exercice', 'Ou avec Porce\u2019run sur la montre. La course arrive toute seule dans Santé.')],
        _ => [
            ('Dans l\u2019appli de ta montre', 'Ouvre ses réglages et active le partage vers ${ios ? 'Apple Santé' : 'Health Connect'} : autorise tout, surtout les exercices et la distance.'),
            ('Synchronise ta montre', 'Attends que ta dernière course apparaisse dans son appli.'),
          ],
      };

  Future<void> verifier() async {
    setState(() {
      busy = true;
      envoye = false;
    });
    var r = '';
    try {
      r = await importSante();
    } catch (e) {
      r = 'Erreur : $e';
    }
    await relit();
    if (!mounted) return;
    setState(() {
      busy = false;
      demande = true;
      res = r;
    });
    // la raison est tout en haut : on y remonte
    if (defile.hasClients) defile.animateTo(0, duration: const Duration(milliseconds: 350), curve: Curves.easeOut);
  }

  final defile = ScrollController();

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    defile.dispose();
    super.dispose();
  }

  Future<void> changer() async {
    final w = await choisirMontre(context);
    if (w == null || w == 'aucune') return;
    await (await SharedPreferences.getInstance()).setString('watchKind', w);
    if (mounted) setState(() => montre = w);
  }

  /// En haut de la page : ce qui bloque, puis quoi faire
  Widget pourquoi(bool organisateur) {
    final ok = res!.contains('✅'), manque = res == 'manque';
    final d = santeDerniere;
    final (titre, faire) = ok
        ? (res!.replaceAll(' ✅', ''), 'C\u2019est bon ! Les prochaines arriveront toutes seules.')
        : manque
            ? (
                garminAbsent(montre) ? 'Rien ne vient de Garmin dans ${ios ? 'Apple Santé' : 'Health Connect'}.' : 'La course qui manque n\u2019est pas arrivée dans ${ios ? 'Apple Santé' : 'Health Connect'}.',
                '${d == null ? '' : 'La plus récente que je vois : ${km1(d.$2)} km, ${quandLu(d.$1)}. '}Fais les étapes ci-dessous dans l\u2019ordre, puis vérifie.',
              )
            : raisonSante(montre);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Glass(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(ok ? Icons.check_circle : Icons.error_outline, color: ok ? const Color(0xFF2E9E5B) : const Color(0xFFFFB020), size: 26),
            const SizedBox(width: 8),
            Expanded(child: Text(ok ? 'Ça marche' : 'Pourquoi ça ne marche pas', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15))),
          ]),
          const SizedBox(height: 10),
          Text(titre, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 19, height: 1.25)),
          const SizedBox(height: 6),
          Text(faire, style: const TextStyle(fontSize: 16, height: 1.35)),
          if (!ok) ...[
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 4, children: [
              OutlinedButton(onPressed: openSanteSettings, child: Text('Ouvrir $hub')),
              if (organisateur) OutlinedButton(onPressed: envoye ? null : envoyer, child: Text(envoye ? 'Envoyé, merci !' : 'Envoyer à l\u2019organisateur')),
            ]),
            if (santeDiag.isNotEmpty)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                shape: const Border(),
                title: const Text('Voir le détail', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                children: [Align(alignment: Alignment.centerLeft, child: Text(santeDiag, style: const TextStyle(fontSize: 14, height: 1.35)))],
              ),
          ],
        ]),
      ),
    );
  }

  Future<void> envoyer() async {
    final a = people.values.where((x) => x.admin && x.id != me?.id).toList();
    if (a.isEmpty) return;
    try {
      await sb.from('messages').insert({'from_id': me!.id, 'to_id': a.first.id, 'body': '⌚ Ma montre (${montre ?? 'inconnue'}) ne remonte pas.\n${res == 'manque' ? 'Il manque une course' : raisonSante(montre).$1}\n$santeDiag'});
      if (mounted) setState(() => envoye = true);
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Envoi impossible, réessaie.')));
    }
  }

  Widget etape(int n, String t, String s, [Widget? bas]) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Glass(
          padding: const EdgeInsets.all(14),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            CircleAvatar(radius: 16, backgroundColor: kYellow, child: Text('$n', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800))),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(t, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
                const SizedBox(height: 4),
                Text(s, style: const TextStyle(fontSize: 15, height: 1.35)),
                if (bas != null) ...[const SizedBox(height: 10), bas],
              ]),
            ),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final e = etapes;
    final garmin = montre == 'Garmin';
    final organisateur = people.values.any((x) => x.admin && x.id != me?.id);
    return Scaffold(
      appBar: AppBar(title: Text('Relier ma montre${garmin ? ' Garmin' : ''}')),
      body: ListView(controller: defile, padding: EdgeInsets.fromLTRB(16, 8, 16, 24 + MediaQuery.paddingOf(context).bottom), children: [
        if (res != null) pourquoi(organisateur),
        if (droits != null) Padding(padding: const EdgeInsets.only(bottom: 16), child: ActivationCarte(droits: droits!, busy: busy, insiste: demande, onActiver: verifier)),
        Row(children: [
          Expanded(child: Text(montre == null ? 'Quelle montre as-tu ?' : 'Ma montre : $montre', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17))),
          TextButton(onPressed: changer, child: Text(montre == null ? 'Choisir' : 'Changer', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
        ]),
        Text('À faire une seule fois : ensuite tes courses arrivent toutes seules quand tu ouvres Porce\u2019run.', style: TextStyle(color: kMuted, fontSize: 15)),
        const SizedBox(height: 14),
        for (var i = 0; i < e.length; i++)
          etape(
            i + 1,
            e[i].$1,
            e[i].$2,
            garmin && i == 0
                ? OutlinedButton.icon(
                    onPressed: () async {
                      try {
                        await launchUrl(Uri.parse(ios ? 'itms-apps://apps.apple.com/app/id583446403' : 'market://details?id=com.garmin.android.apps.connectmobile'), mode: LaunchMode.externalApplication);
                      } catch (_) {}
                    },
                    icon: const Icon(Icons.open_in_new, size: 18),
                    label: const Text('Ouvrir Garmin Connect'),
                  )
                : null,
          ),
        etape(
          e.length + 1,
          'Autorise Porce\u2019run et vérifie',
          ios ? 'Dans la fenêtre qui s\u2019ouvre, touche « Tout activer » tout en haut, puis « Autoriser ». Il faut les entraînements et leurs parcours, la distance, le cœur et les pas.\n\nSi elle ne s\u2019ouvre pas : app Santé › ta photo › Apps › Porce\u2019run, et active tout.' : 'Active TOUT dans la fenêtre qui s\u2019ouvre, surtout « Exercice » et « Distance ».',
          FilledButton.icon(
            onPressed: busy ? null : verifier,
            icon: busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.check),
            label: Text(busy ? 'Je cherche tes courses…' : 'Autoriser et vérifier'),
          ),
        ),
        const SizedBox(height: 14),
        if (garmin && ios)
          const Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: Text('Garmin n\u2019envoie pas la carte du parcours à l\u2019iPhone, seulement la distance et le temps. Pour avoir la carte, importe le fichier de ta course ci-dessous.', style: TextStyle(height: 1.35)),
          ),
        const Text('Ça ne marche toujours pas ?', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
        const SizedBox(height: 8),
        const FichiersTile(),
      ]),
    );
  }
}
