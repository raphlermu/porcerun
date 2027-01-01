import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'data.dart';
import 'fete.dart';
import 'look.dart';
import 'main.dart';
import 'social.dart';
import 'village.dart' show ago;

/// Sondage ouvert à tous : n'importe quel membre le crée, tout le monde vote
class Sondage {
  Sondage(this.id, this.userId, this.question, this.choix, this.plusieurs, this.bienvenue, this.fin, this.at, this.votes);
  final String id, userId, question;
  final List<String> choix;
  final bool plusieurs, bienvenue;
  final DateTime fin, at;

  /// Pour chaque réponse, les personnes qui l'ont choisie
  final List<Set<String>> votes;

  bool get ouvert => fin.isAfter(DateTime.now());
  Set<String> get votants => {for (final v in votes) ...v};
  Set<int> mesVotes(String? uid) => {
        for (var i = 0; i < votes.length; i++)
          if (votes[i].contains(uid)) i
      };

  /// Réponses en tête (plusieurs en cas d'égalité, aucune sans vote)
  Set<int> get tete {
    final m = votes.fold<int>(0, (a, v) => v.length > a ? v.length : a);
    return {
      for (var i = 0; i < votes.length; i++)
        if (m > 0 && votes[i].length == m) i
    };
  }
}

Future<List<Sondage>> chargeSondages() async {
  final depuis = DateTime.now().subtract(const Duration(days: 31)).toUtc().toIso8601String();
  final rows = await sb.from('polls').select().gte('created_at', depuis).order('created_at', ascending: false).limit(20);
  if (rows.isEmpty) return [];
  final vs = await sb.from('poll_votes').select('poll_id,user_id,choix').inFilter('poll_id', [for (final r in rows) r['id']]);
  final out = <Sondage>[];
  for (final r in rows) {
    final c = [for (final x in r['choix'] as List) '$x'];
    final v = List.generate(c.length, (_) => <String>{});
    for (final x in vs) {
      final i = (x['choix'] as num).toInt();
      if (x['poll_id'] == r['id'] && i < v.length) v[i].add('${x['user_id']}');
    }
    out.add(Sondage('${r['id']}', '${r['user_id']}', '${r['question']}', c, r['plusieurs'] == true, r['bienvenue'] != false, DateTime.parse('${r['fin']}').toLocal(), DateTime.parse('${r['created_at']}').toLocal(), v));
  }
  return out;
}

/// Le sondage annoncé par une notification : celui de la personne citée dans le titre, sinon le dernier encore ouvert.
/// Sans titre (certains Android), on n'ouvre que le dernier auquel je n'ai pas répondu.
Future<Sondage?> sondageAOuvrir(String titre) async {
  final l = (await chargeSondages()).where((s) => s.ouvert).toList();
  if (titre.isEmpty) return l.where((s) => s.mesVotes(me?.id).isEmpty).firstOrNull;
  return l.where((s) => titre.endsWith('Sondage de ${people[s.userId]?.prenom}')).firstOrNull ?? l.firstOrNull;
}

/// Un sondage seul sur sa page, ouvert depuis la notification
class SondageVuePage extends StatelessWidget {
  const SondageVuePage(this.s, {super.key});
  final Sondage s;
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Sondage', style: TextStyle(fontWeight: FontWeight.w800))),
        body: ListView(padding: EdgeInsets.fromLTRB(16, 8, 16, 24 + MediaQuery.paddingOf(context).bottom), children: [SondageCarte(s, onChange: () => Navigator.maybePop(context))]),
      );
}

String _reste(DateTime fin) {
  final d = fin.difference(DateTime.now());
  if (d.inHours >= 48) return 'Encore ${(d.inHours / 24).round()} jours pour voter';
  if (d.inHours >= 2) return 'Encore ${d.inHours} heures pour voter';
  return 'Derniers instants pour voter';
}

class SondageCarte extends StatefulWidget {
  const SondageCarte(this.s, {super.key, this.onChange});
  final Sondage s;
  final VoidCallback? onChange;
  @override
  State<SondageCarte> createState() => _SondageCarteState();
}

class _SondageCarteState extends State<SondageCarte> {
  bool busy = false;
  Sondage get s => widget.s;

  void dit(String t) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  }

  Future<void> vote(int i) async {
    final uid = me?.id;
    if (uid == null || busy) return;
    final avant = s.mesVotes(uid);
    // un appui sur sa réponse la retire ; une seule réponse : la nouvelle remplace l'ancienne
    final apres = avant.contains(i) ? ({...avant}..remove(i)) : (s.plusieurs ? {...avant, i} : {i});
    void pose(Set<int> l) {
      for (var k = 0; k < s.votes.length; k++) {
        l.contains(k) ? s.votes[k].add(uid) : s.votes[k].remove(uid);
      }
    }

    setState(() {
      busy = true;
      pose(apres);
    });
    if (apres.length > avant.length || (!s.plusieurs && apres.isNotEmpty)) explose(context);
    try {
      await sb.rpc('voter', params: {'sondage': s.id, 'reponses': apres.toList()}).timeout(const Duration(seconds: 15));
    } on PostgrestException catch (e) {
      pose(avant);
      dit(e.message.contains('termine') ? 'Ce sondage est terminé.' : 'Vote refusé par le serveur, réessaie plus tard.');
    } catch (_) {
      pose(avant);
      dit('Vote non envoyé : vérifie ta connexion.');
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> supprimer() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Supprimer ce sondage ?'),
        content: const Text('Les votes seront perdus.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')),
          FilledButton(style: FilledButton.styleFrom(backgroundColor: Colors.red), onPressed: () => Navigator.pop(c, true), child: const Text('Supprimer')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final r = await sb.from('polls').delete().eq('id', s.id).select('id');
      if (r.isEmpty) throw Exception();
      widget.onChange?.call();
    } catch (_) {
      dit('Suppression impossible pour le moment.');
    }
  }

  void quiVote() => showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (c) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * .7),
            child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 0, 20, 20), children: [
              Text(s.question, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 20)),
              for (var i = 0; i < s.choix.length; i++) ...[
                const SizedBox(height: 14),
                Text('${s.choix[i]} : ${s.votes[i].length}', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17, color: kYellow)),
                Text(s.votes[i].isEmpty ? 'Personne pour l\u2019instant' : [for (final u in s.votes[i]) people[u]?.full ?? 'Ancien membre'].join(', '), style: const TextStyle(fontSize: 16, height: 1.4)),
              ],
            ]),
          ),
        ),
      );

  Widget reponse(int i) {
    final n = s.votes[i].length, total = s.votants.length, moi = s.votes[i].contains(me?.id);
    final gagne = !s.ouvert && s.tete.contains(i);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: s.ouvert && !busy ? () => vote(i) : null,
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: moi || gagne ? kYellow : const Color(0x558E9197), width: moi || gagne ? 2 : 1.2)),
          child: Stack(children: [
            Positioned.fill(
              child: AnimatedFractionallySizedBox(
                duration: const Duration(milliseconds: 350),
                curve: Curves.easeOut,
                alignment: Alignment.centerLeft,
                widthFactor: total == 0 ? 0 : n / total,
                child: ColoredBox(color: kYellow.withValues(alpha: .18)),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
              child: Row(children: [
                Icon(moi ? (s.plusieurs ? Icons.check_box : Icons.check_circle) : (s.plusieurs ? Icons.check_box_outline_blank : Icons.radio_button_unchecked), color: moi ? kYellow : kMuted, size: 24),
                const SizedBox(width: 10),
                Expanded(child: Text('${s.choix[i]}${gagne ? ' 🏆' : ''}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17))),
                Text('$n', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final u = people[s.userId], n = s.votants.length, moi = s.userId == me?.id;
    return Glass(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          if (u != null) Avatar(u, size: 40) else Icon(Icons.how_to_vote, color: kYellow, size: 34),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('📊 Sondage${u == null ? '' : ' de ${u.prenom}'}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
              Text(ago(s.at), style: const TextStyle(color: kMuted, fontSize: 13)),
            ]),
          ),
          if (moi || me?.admin == true) IconButton(tooltip: 'Supprimer le sondage', onPressed: supprimer, icon: const Icon(Icons.delete_outline, color: kMuted)),
        ]),
        const SizedBox(height: 10),
        Text(s.question, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 20, height: 1.25)),
        if (s.bienvenue) const Padding(padding: EdgeInsets.only(top: 4), child: Text('Tout le monde peut venir, même débutant. On part et on rentre ensemble 💛', style: TextStyle(fontSize: 15, height: 1.35))),
        const SizedBox(height: 4),
        for (var i = 0; i < s.choix.length; i++) reponse(i),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: Text(s.ouvert ? '${_reste(s.fin)}${s.plusieurs ? '\nPlusieurs réponses possibles' : ''}' : 'Sondage terminé', style: const TextStyle(color: kMuted, fontSize: 14, height: 1.3))),
          TextButton(onPressed: n == 0 ? null : quiVote, child: Text(n == 0 ? 'Aucun vote' : '$n votant${n > 1 ? 's' : ''}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15))),
        ]),
        if (moi && n > 0)
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(onPressed: () => ouvreProposition(context, true), icon: const Icon(Icons.event_available), label: const Text('Créer la sortie')),
          ),
      ]),
    );
  }
}

/// Sur l'accueil : le dernier sondage ouvert où je n'ai pas encore voté
class SondageAccueil extends StatefulWidget {
  const SondageAccueil({super.key});
  @override
  State<SondageAccueil> createState() => _SondageAccueilState();
}

class _SondageAccueilState extends State<SondageAccueil> {
  Sondage? s;
  @override
  void initState() {
    super.initState();
    charge();
  }

  Future<void> charge() async {
    try {
      final l = await chargeSondages();
      if (mounted) setState(() => s = l.where((x) => x.ouvert && x.mesVotes(me?.id).isEmpty).firstOrNull);
    } catch (_) {} // pas encore activé sur le serveur
  }

  @override
  Widget build(BuildContext context) => s == null ? const SizedBox.shrink() : Padding(padding: const EdgeInsets.only(top: 12), child: SondageCarte(s!, key: ValueKey(s!.id), onChange: charge));
}

/// Formulaire ; renvoie true si le sondage est parti
Future<bool> creerSondage(BuildContext context) async => await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => const SondagePage())) ?? false;

class SondagePage extends StatefulWidget {
  const SondagePage({super.key});
  @override
  State<SondagePage> createState() => _SondagePageState();
}

class _SondagePageState extends State<SondagePage> {
  final question = TextEditingController();
  final choix = [TextEditingController(), TextEditingController()];
  bool plusieurs = false, bienvenue = true, busy = false;
  int jours = 3;

  static const exemples = <(String, String, List<String>)>[
    ('🌙 Sortie nocturne', 'On prévoit une sortie nocturne : vous préférez quel jour ?', ['Samedi', 'Dimanche']),
    ('⏰ Quelle heure', 'Pour la prochaine sortie, vous préférez quelle heure ?', ['Le matin', 'L\u2019après-midi', 'Le soir']),
    ('📏 Quelle distance', 'Quelle distance pour la prochaine sortie ?', ['5 km', '8 km', '10 km']),
  ];

  @override
  void dispose() {
    question.dispose();
    for (final c in choix) {
      c.dispose();
    }
    super.dispose();
  }

  void remplit((String, String, List<String>) e) => setState(() {
        question.text = e.$2;
        while (choix.length < e.$3.length) {
          choix.add(TextEditingController());
        }
        while (choix.length > e.$3.length) {
          choix.removeLast();
        }
        for (var i = 0; i < choix.length; i++) {
          choix[i].text = e.$3[i];
        }
      });

  void dit(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  Future<void> envoyer() async {
    final q = question.text.trim();
    final c = [
      for (final x in choix)
        if (x.text.trim().isNotEmpty) x.text.trim()
    ];
    if (q.length < 3) return dit('Écris ta question.');
    if (c.length < 2) return dit('Il faut au moins deux réponses.');
    if ({for (final x in c) x.toLowerCase()}.length != c.length) return dit('Deux réponses sont identiques.');
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Envoyer à tout le monde ?'),
        content: Text('« $q »\n\n${c.join(' / ')}\n\nTous les membres reçoivent une notification.', style: const TextStyle(fontSize: 16, height: 1.35)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Modifier')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Envoyer')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => busy = true);
    try {
      await sb.from('polls').insert({'question': q, 'choix': c, 'plusieurs': plusieurs, 'bienvenue': bienvenue, 'fin': DateTime.now().add(Duration(days: jours)).toUtc().toIso8601String()}).timeout(const Duration(seconds: 15));
      if (!mounted) return;
      dit('Sondage envoyé à tout le monde 📊');
      Navigator.pop(context, true);
      return;
    } on PostgrestException catch (e) {
      if (mounted) {
        dit(e.message.contains('un_par_jour')
            ? 'Tu as déjà envoyé un sondage ces dernières 24 h. Réessaie demain.'
            : e.code == 'PGRST205' || e.code == '42P01'
                ? 'Les sondages ne sont pas encore activés sur le serveur.'
                : 'Envoi impossible (${e.code ?? e.message}).');
      }
    } catch (_) {
      if (mounted) dit('Envoi impossible : vérifie ta connexion. Ton texte est gardé.');
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Faire un sondage', style: TextStyle(fontWeight: FontWeight.w800))),
        body: ListView(padding: EdgeInsets.fromLTRB(16, 8, 16, 24 + MediaQuery.paddingOf(context).bottom), children: [
          const Text('Partir d\u2019un exemple', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: kMuted)),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 4, children: [for (final e in exemples) ActionChip(label: Text(e.$1), onPressed: () => remplit(e))]),
          const SizedBox(height: 16),
          TextField(
            controller: question,
            minLines: 2,
            maxLines: 4,
            maxLength: 200,
            textCapitalization: TextCapitalization.sentences,
            style: const TextStyle(fontSize: 18),
            decoration: InputDecoration(labelText: 'Ta question', border: OutlineInputBorder(borderRadius: BorderRadius.circular(16))),
          ),
          const SizedBox(height: 6),
          for (var i = 0; i < choix.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: TextField(
                key: ObjectKey(choix[i]),
                controller: choix[i],
                maxLength: 60,
                textCapitalization: TextCapitalization.sentences,
                style: const TextStyle(fontSize: 17),
                decoration: InputDecoration(
                  labelText: 'Réponse ${i + 1}',
                  counterText: '',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
                  suffixIcon: choix.length > 2 ? IconButton(tooltip: 'Enlever', icon: const Icon(Icons.close), onPressed: () => setState(() => choix.removeAt(i))) : null,
                ),
              ),
            ),
          if (choix.length < 6)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(onPressed: () => setState(() => choix.add(TextEditingController())), icon: const Icon(Icons.add), label: const Text('Ajouter une réponse', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
            ),
          const SizedBox(height: 10),
          const Text('Durée du vote', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
          const SizedBox(height: 6),
          Wrap(spacing: 8, children: [
            for (final (n, t) in const [(1, '1 jour'), (3, '3 jours'), (7, '1 semaine')]) ChoiceChip(label: Text(t), selected: jours == n, onSelected: (_) => setState(() => jours = n)),
          ]),
          const SizedBox(height: 10),
          SwitchListTile(
            tileColor: Colors.transparent,
            contentPadding: EdgeInsets.zero,
            activeTrackColor: kYellow,
            value: bienvenue,
            onChanged: (v) => setState(() => bienvenue = v),
            title: const Text('Rassurer les débutants', style: TextStyle(fontWeight: FontWeight.w700)),
            subtitle: const Text('Ajoute « Tout le monde peut venir, même débutant. On part et on rentre ensemble »'),
          ),
          SwitchListTile(
            tileColor: Colors.transparent,
            contentPadding: EdgeInsets.zero,
            activeTrackColor: kYellow,
            value: plusieurs,
            onChanged: (v) => setState(() => plusieurs = v),
            title: const Text('Plusieurs réponses possibles', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
          const SizedBox(height: 14),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: kYellow, foregroundColor: Colors.white, minimumSize: const Size(0, 56)),
            onPressed: busy ? null : envoyer,
            child: Text(busy ? 'Envoi…' : 'Envoyer à tout le monde', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
          ),
          const Padding(padding: EdgeInsets.only(top: 10), child: Text('Chacun voit qui a voté quoi. Un sondage par jour et par personne.', style: TextStyle(color: kMuted, fontSize: 14))),
        ]),
      );
}
