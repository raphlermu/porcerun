import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'data.dart';
import 'look.dart';
import 'main.dart';
import 'social.dart';
import 'store.dart';

// Règlement, signalement, blocage et tracés privés (voir supabase/securite-2.sql)

/// Membres que j'ai bloqués : leurs messages et publications ne s'affichent plus
Set<String> bloques = {};

Future<void> chargeBlocages() async {
  final uid = sb.auth.currentUser?.id;
  if (uid == null) {
    bloques = {};
    return;
  }
  try {
    bloques = {for (final r in await sb.from('blocages').select('bloque').eq('user_id', uid)) '${r['bloque']}'};
  } catch (_) {} // pas encore activé sur le serveur, ou pas de réseau : on garde la dernière liste
}

/// Suite impossible à deviner, pour que l'adresse d'une photo ne puisse pas être retrouvée au hasard
String alea() {
  final r = math.Random.secure();
  return [for (var i = 0; i < 24; i++) 'abcdefghijklmnopqrstuvwxyz0123456789'[r.nextInt(36)]].join();
}

/// Mes tracés complets : les autres ne reçoivent que la version sans départ ni arrivée
Future<Map<String, List>> mesTraces([String? id]) async {
  final uid = sb.auth.currentUser?.id;
  if (uid == null) return const {};
  try {
    final q = sb.from('traces_privees').select('activity_id,trace').eq('user_id', uid);
    return {for (final r in await (id == null ? q : q.eq('activity_id', id))) if (r['trace'] is List) '${r['activity_id']}': r['trace'] as List};
  } catch (_) {
    return const {};
  }
}

// ---------------------------------------------------------------------------
// Règlement
// ---------------------------------------------------------------------------

/// À augmenter si le règlement change : il sera alors proposé à nouveau
const kReglement = 1;

const _reglement = <(String, String)>[
  ('Le respect d\u2019abord', 'Pas d\u2019insultes, de moqueries, de harcèlement, de propos haineux ni de contenu choquant ou sexuel. Aucune tolérance : le contenu est retiré et le compte peut être supprimé.'),
  ('Les photos des autres', 'Publie une photo ou une vidéo de quelqu\u2019un seulement s\u2019il est d\u2019accord. Pour un enfant, il faut l\u2019accord de ses parents.'),
  ('Un problème ? Dis-le', 'Chaque profil, message et publication a un bouton « Signaler ». L\u2019organisateur regarde sous 24 h. Tu peux aussi bloquer quelqu\u2019un : il ne peut plus t\u2019écrire et tu ne vois plus ce qu\u2019il publie.'),
  ('Ta sécurité', 'Tu cours sous ta responsabilité, à ton rythme. Respecte le code de la route, reste visible la nuit, et garde au moins une oreille libre. En cas de doute sur ta santé, demande d\u2019abord l\u2019avis d\u2019un médecin. En cas d\u2019urgence, appelle le 112.'),
  ('Ce que l\u2019appli ne remplace pas', 'Le coach, les allures et le cardio${kStore ? '' : ', comme la glycémie,'} sont indicatifs. Ils ne remplacent ni un médecin, ni l\u2019appli de ton capteur, ni ses alarmes.'),
  ('À partir de 15 ans', 'Avant 15 ans, il faut l\u2019accord d\u2019un parent pour créer un compte.'),
];

const _donnees = <(String, String)>[
  ('Ce qui est enregistré', 'Ton adresse e-mail, ton profil, tes sorties (distance, temps, tracé, et cardio si tu relies une montre), tes messages et tes publications. L\u2019âge et le téléphone sont facultatifs.'),
  ('Qui voit quoi', 'Les membres voient ton nom, ton profil, tes sorties et tes publications. Le départ et l\u2019arrivée de tes sorties (200 m) sont cachés, sauf si tu choisis de les montrer. Une sortie privée n\u2019est visible que par toi. Ton âge et ton téléphone ne sont visibles que par toi et l\u2019organisateur.'),
  ('Ta position', 'Elle est utilisée pendant ta sortie, même écran verrouillé, pour mesurer les km. Pendant une sortie de groupe, les participants peuvent voir où tu es.'),
  ('Ta santé', 'Les données de ta montre servent seulement à tes statistiques. Elles ne sont ni vendues, ni utilisées pour de la publicité.${kStore ? '' : ' Tes identifiants Dexcom restent sur ton téléphone.'}'),
  ('Où c\u2019est rangé', 'Chez Supabase (base de données) et Google Firebase (notifications). Les photos des villes viennent de Wikimedia, les cartes d\u2019Esri et d\u2019OpenStreetMap.'),
  ('Tes droits', 'Tu peux corriger ton profil, supprimer une sortie, ou effacer ton compte et tes données dans Préférences. Pour toute question, écris à l\u2019organisateur depuis Messages. Tu peux aussi saisir la CNIL.'),
];

class ReglementPage extends StatelessWidget {
  const ReglementPage({super.key});

  @override
  Widget build(BuildContext context) {
    Widget bloc(List<(String, String)> l) => Glass(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final (i, (t, x)) in l.indexed) ...[
              if (i > 0) const SizedBox(height: 16),
              Text(t, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text(x, style: const TextStyle(fontSize: 16, height: 1.4)),
            ],
          ]),
        );
    return Scaffold(
      appBar: AppBar(title: const Text('Règlement', style: TextStyle(fontWeight: FontWeight.w800))),
      body: ListView(padding: EdgeInsets.fromLTRB(16, 8, 16, 24 + MediaQuery.paddingOf(context).bottom), children: [
        bloc(_reglement),
        const SizedBox(height: 20),
        const Text('Tes données', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
        const SizedBox(height: 8),
        bloc(_donnees),
        const SizedBox(height: 16),
        for (final (ic, t, u) in const [(Icons.privacy_tip_outlined, 'Politique de confidentialité', kConfidentialite), (Icons.help_outline, 'Aide et contact', kAssistance)])
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: ListTile(leading: Icon(ic, color: kYellow), title: Text(t, style: const TextStyle(fontWeight: FontWeight.w700)), trailing: const Icon(Icons.open_in_new, size: 20), onTap: () => launchUrl(Uri.parse(u), mode: LaunchMode.externalApplication)),
          ),
      ]),
    );
  }
}

Future<void> accepteReglement() async {
  final p = await SharedPreferences.getInstance();
  await p.setInt('reglement', kReglement);
  try {
    await sb.from('reglement_accepte').insert({'version': kReglement});
  } catch (_) {} // déjà noté, ou pas encore activé sur le serveur
}

/// Membres déjà inscrits : le règlement est proposé une fois
Future<void> reglementOnce(BuildContext context) async {
  final p = await SharedPreferences.getInstance();
  if ((p.getInt('reglement') ?? 0) >= kReglement || !context.mounted) return;
  final ok = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (c) => AlertDialog(
      title: const Text('Le règlement de Porce\u2019run'),
      content: const Text('Du respect entre nous, l\u2019accord des gens avant de publier leur photo, et chacun court à son rythme. Tu peux signaler ou bloquer quelqu\u2019un à tout moment.'),
      actions: [
        TextButton(onPressed: () => Navigator.push(c, MaterialPageRoute(builder: (_) => const ReglementPage())), child: const Text('Tout lire')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('J\u2019accepte')),
      ],
    ),
  );
  if (ok == true) await accepteReglement();
}

// ---------------------------------------------------------------------------
// Signaler et bloquer
// ---------------------------------------------------------------------------

/// Trois points « Signaler / Bloquer » (rien sur ce qui est à moi)
class MenuMembre extends StatelessWidget {
  const MenuMembre({super.key, required this.userId, required this.genre, this.cible, this.extrait, this.onChange, this.couleur});
  final String userId, genre;
  final String? cible, extrait;
  final VoidCallback? onChange;
  final Color? couleur;

  @override
  Widget build(BuildContext context) {
    if (userId == me?.id) return const SizedBox.shrink();
    final b = bloques.contains(userId), nom = people[userId]?.prenom ?? 'ce membre';
    return PopupMenuButton<int>(
      tooltip: 'Signaler ou bloquer',
      icon: Icon(Icons.more_vert, color: couleur),
      onSelected: (v) async {
        if (v == 0) {
          await signaler(context, userId, genre, cible: cible, extrait: extrait);
        } else if (await bloquer(context, userId, !b)) {
          onChange?.call();
        }
      },
      itemBuilder: (_) => [
        const PopupMenuItem(value: 0, child: ListTile(contentPadding: EdgeInsets.zero, leading: Icon(Icons.flag_outlined), title: Text('Signaler'))),
        PopupMenuItem(value: 1, child: ListTile(contentPadding: EdgeInsets.zero, leading: Icon(b ? Icons.lock_open : Icons.block), title: Text(b ? 'Débloquer $nom' : 'Bloquer $nom'))),
      ],
    );
  }
}

Future<void> signaler(BuildContext context, String userId, String genre, {String? cible, String? extrait}) async {
  final messager = ScaffoldMessenger.of(context);
  final motif = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (c) => SafeArea(
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const ListTile(title: Text('Pourquoi signaler ?', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)), subtitle: Text('L\u2019organisateur reçoit ton signalement et ton nom. La personne signalée n\u2019est pas prévenue.')),
          for (final m in const ['Insultes ou harcèlement', 'Contenu choquant ou sexuel', 'Photo publiée sans accord', 'Danger pour quelqu\u2019un', 'Faux compte ou publicité', 'Autre problème'])
            ListTile(title: Text(m, style: const TextStyle(fontSize: 17)), trailing: const Icon(Icons.chevron_right), onTap: () => Navigator.pop(c, m)),
        ]),
      ),
    ),
  );
  if (motif == null) return;
  String? court(String? t, int n) => t == null || t.isEmpty ? null : String.fromCharCodes(t.runes.take(n));
  try {
    await sb.from('signalements').insert({'vise': userId, 'genre': genre, 'cible': court(cible, 80), 'motif': motif, 'extrait': court(extrait, 300)});
    messager.showSnackBar(const SnackBar(content: Text('Merci, l\u2019organisateur est prévenu.')));
  } catch (_) {
    messager.showSnackBar(const SnackBar(content: Text('Signalement non envoyé. Réessaie, ou écris à l\u2019organisateur.')));
  }
}

/// Vrai si le changement est enregistré
Future<bool> bloquer(BuildContext context, String userId, bool oui) async {
  final messager = ScaffoldMessenger.of(context), nom = people[userId]?.prenom ?? 'Ce membre';
  if (oui) {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Bloquer $nom ?'),
        content: const Text('Cette personne ne pourra plus t\u2019écrire, et tu ne verras plus ses messages ni ses publications. Elle n\u2019est pas prévenue.'),
        actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Bloquer'))],
      ),
    );
    if (ok != true) return false;
  }
  try {
    if (oui) {
      await sb.from('blocages').upsert({'bloque': userId}, ignoreDuplicates: true);
      bloques = {...bloques, userId};
    } else {
      await sb.from('blocages').delete().eq('user_id', sb.auth.currentUser!.id).eq('bloque', userId);
      bloques = {...bloques}..remove(userId);
    }
    messager.showSnackBar(SnackBar(content: Text(oui ? '$nom est bloqué.' : '$nom est débloqué.')));
    return true;
  } catch (_) {
    messager.showSnackBar(const SnackBar(content: Text('Impossible pour le moment. Réessaie plus tard.')));
    return false;
  }
}

class BloquesPage extends StatefulWidget {
  const BloquesPage({super.key});
  @override
  State<BloquesPage> createState() => _BloquesPageState();
}

class _BloquesPageState extends State<BloquesPage> {
  @override
  void initState() {
    super.initState();
    chargeBlocages().then((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Membres bloqués', style: TextStyle(fontWeight: FontWeight.w800))),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          if (bloques.isEmpty) const Glass(child: Text('Tu n\u2019as bloqué personne.', style: TextStyle(fontSize: 16))),
          for (final id in bloques)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Glass(
                child: Row(children: [
                  Expanded(child: Text(people[id]?.full ?? 'Ancien membre', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700))),
                  TextButton(
                    onPressed: () async {
                      if (await bloquer(context, id, false) && mounted) setState(() {});
                    },
                    child: const Text('Débloquer'),
                  ),
                ]),
              ),
            ),
        ]),
      );
}
