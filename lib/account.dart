import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SignOutScope;
import 'data.dart';
import 'securite.dart';
import 'look.dart';
import 'ciel.dart';
import 'intro.dart';
import 'main.dart';
import 'nav.dart';
import 'prefs.dart';
import 'radio.dart';
import 'push.dart';
import 'social.dart';
import 'robot.dart';

/// Préférences : thème, carte, voix, badges, confidentialité, compte
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.onReset});
  final VoidCallback onReset;

  Widget sw(String title, String sub, String key, ValueNotifier<bool> n) => ValueListenableBuilder<bool>(
        valueListenable: n,
        builder: (_, v, __) => SwitchListTile(
          tileColor: Colors.transparent,
          title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(sub, style: const TextStyle(fontSize: 12)),
          value: v,
          onChanged: (x) => Prefs.set(key, n, x),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Préférences', style: TextStyle(fontWeight: FontWeight.w800))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const SectionTitle('Présentation', Icons.dashboard_outlined),
        const SizedBox(height: 8),
        Glass(padding: EdgeInsets.zero, child: sw('Nouvelle présentation', 'Accueil « cockpit », onglet Courir et fond nuit. Désactive pour retrouver l\u2019ancienne', 'pf_vue2', Prefs.nouvelleVue)),
        const SizedBox(height: 16),
        const SectionTitle('Sortie', Icons.directions_run),
        const SizedBox(height: 8),
        Glass(
          padding: EdgeInsets.zero,
          child: Column(children: [
            sw('Guidage vocal', 'Annonce les kilomètres, les virages et les montées, par-dessus ta musique', 'pf_voice', Prefs.voice),
            ListTile(
              tileColor: Colors.transparent,
              title: const Text('Tester la voix', style: TextStyle(fontWeight: FontWeight.w700)),
              subtitle: const Text('Lance ta musique, reviens ici et appuie : elle doit baisser pendant que je parle'),
              trailing: Icon(Icons.play_circle_fill, color: kYellow, size: 34),
              onTap: () => Voice().say('C\u2019est moi, ta voix Porce-run ! Ta musique baisse quand je parle, et elle remonte juste après. Dans 150 mètres, ça monte. Petites foulées !'),
            ),
            sw('Pause automatique', 'Le chrono se met en pause quand tu t\u2019arrêtes (feu rouge, lacet…) et repart quand tu reprends', 'pf_autopause', Prefs.autoPause),
            sw('Carte satellite', 'Sinon, plan clair façon Plans', 'pf_sat', Prefs.satellite),
            sw('Économie de batterie', 'GPS moins précis et moins fréquent : la distance peut être un peu moins exacte', 'pf_saver', Prefs.batterySaver),
            sw('Partager ma position en direct', 'Les autres inscrits te voient avancer. Désactivé : mode fantôme', 'pf_live', Prefs.liveShare),
          ]),
        ),
        const SizedBox(height: 16),
        const SectionTitle('Vie privée', Icons.shield_outlined),
        const SizedBox(height: 8),
        Glass(
          padding: EdgeInsets.zero,
          child: Column(children: [
            sw('Flouter départ et arrivée', 'Les autres ne voient pas tes 200 premiers et derniers mètres (ton domicile). Désactive pour un départ public, comme le parking.', 'pf_blur', Prefs.blurEnds),
          ]),
        ),
        const SizedBox(height: 16),
        const SectionTitle('Radio', Icons.radio_outlined),
        const SizedBox(height: 8),
        Glass(
          padding: EdgeInsets.zero,
          child: Column(children: [
            sw('Proposer la radio au départ', 'Te demande si tu veux une radio (ou ta propre musique) en lançant une sortie', 'pf_radio_auto', Prefs.radioAuto),
            ListTile(
              leading: const Icon(Icons.radio, color: kOrange),
              title: const Text('Choisir ma radio', style: TextStyle(fontWeight: FontWeight.w700)),
              subtitle: const Text('Fun Radio, Skyrock, Chérie FM, Mouv\u2019 ou une autre'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => showRadioSheet(context),
            ),
          ]),
        ),
        const SizedBox(height: 16),
        const SectionTitle('Après la sortie', Icons.emoji_events_outlined),
        const SizedBox(height: 8),
        Glass(
          padding: EdgeInsets.zero,
          child: Column(children: [
            sw('Pop-up des badges', 'Une animation quand tu débloques un badge', 'pf_badges', Prefs.badgePopup),
            sw('Confettis', 'Des étincelles autour du badge', 'pf_confetti', Prefs.confetti),
            sw('Badges humoristiques', 'Boulangerie ouverte, Messe du dimanche…', 'pf_humor', Prefs.humorBadges),
            sw('Retour tactile', 'Une vibration quand tu débloques un badge', 'pf_haptics', Prefs.haptics),
            sw('Son', 'Un petit son à l\u2019arrivée d\u2019un badge', 'pf_sound', Prefs.sound),
            sw('Photo de groupe', 'Proposée après une sortie à plusieurs', 'pf_group', Prefs.groupPhoto),
          ]),
        ),
        const SizedBox(height: 16),
        const SectionTitle('Thème', Icons.palette_outlined),
        const SizedBox(height: 8),
        Glass(
          child: ValueListenableBuilder<int>(
            valueListenable: Prefs.darkMode,
            builder: (_, m, __) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('🌙 Apparence', style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 6, children: [
                for (final (i, t) in [(0, 'Auto (nuit le soir)'), (1, 'Comme le téléphone'), (2, 'Clair'), (3, 'Sombre')])
                  ChoiceChip(
                    label: Text(t),
                    selected: m == i,
                    onSelected: (_) async {
                      Prefs.darkMode.value = i;
                      try {
                        (await SharedPreferences.getInstance()).setInt('pf_dark', i);
                      } catch (_) {}
                    },
                  ),
              ]),
              if (m == 0) Padding(padding: EdgeInsets.only(top: 6), child: Text(Prefs.nouvelleVue.value ? 'Avec la nouvelle présentation : toujours sombre.' : 'Sombre de 19 h à 7 h, clair le reste du temps.', style: TextStyle(color: kMuted, fontSize: 12.5))),
            ]),
          ),
        ),
        const SizedBox(height: 10),
        Glass(
          child: ValueListenableBuilder<int>(
            valueListenable: themeIdx,
            builder: (_, cur, __) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('🎨 Fond de l\u2019appli', style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 6, children: [
                for (final (i, t) in [(0, 'Standard'), (1, 'Météo en live')]) ChoiceChip(label: Text(t), selected: cur == i, onSelected: (_) => setTheme(i)),
              ]),
              if (cur == 1) const Padding(padding: EdgeInsets.only(top: 6), child: Text('Clair le jour, sombre la nuit, d\u2019après le lever et le coucher du soleil.', style: TextStyle(color: kMuted, fontSize: 13.5))),
              Wrap(spacing: 8, children: [
                TextButton.icon(onPressed: () => ouvreChoixTheme(context), icon: const Icon(Icons.water_drop), label: const Text('Essayer les météos', style: TextStyle(fontWeight: FontWeight.w800))),
                TextButton.icon(onPressed: () => showMeteoVideo(context), icon: const Icon(Icons.play_circle), label: const Text('Voir la vidéo', style: TextStyle(fontWeight: FontWeight.w800))),
              ]),
            ]),
          ),
        ),
        const SizedBox(height: 16),
        const SectionTitle('Mon robot', Icons.smart_toy_outlined),
        const SizedBox(height: 8),
        const ReglagesRobot(),
        const SizedBox(height: 16),
        const SectionTitle('Confidentialité', Icons.lock_outline),
        const SizedBox(height: 8),
        const Glass(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Les 200 premiers et derniers mètres de tes sorties sont masqués aux autres coureurs : ton domicile reste discret.', style: TextStyle(height: 1.3)),
            SizedBox(height: 10),
            Text('Ton âge et ton téléphone ne sont visibles que par toi et l\u2019organisateur.', style: TextStyle(height: 1.3)),
          ]),
        ),
        const SizedBox(height: 16),
        for (final (ic, t, p) in const [(Icons.gavel, 'Règlement et données', ReglementPage()), (Icons.block, 'Membres bloqués', BloquesPage())])
          ListTile(leading: Icon(ic, color: kYellow), title: Text(t, style: const TextStyle(fontWeight: FontWeight.w700)), trailing: const Icon(Icons.chevron_right), onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => p))),
        const SizedBox(height: 16),
        const SectionTitle('Compte', Icons.person_outline),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(foregroundColor: Colors.red, side: const BorderSide(color: Colors.red), padding: const EdgeInsets.symmetric(vertical: 14), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
          onPressed: () => deleteAccount(context, onReset),
          icon: const Icon(Icons.delete_forever),
          label: const Text('Supprimer mon compte', style: TextStyle(fontWeight: FontWeight.w800)),
        ),
        const SizedBox(height: 30),
      ]),
    );
  }
}

/// Photos, vidéos et vocaux envoyés par ce compte
Future<void> effaceFichiers(String uid) async {
  for (final b in ['posts', 'chat', 'avatars']) {
    try {
      for (var i = 0; i < 50; i++) {
        final l = await sb.storage.from(b).list(path: uid);
        if (l.isEmpty) break;
        final r = await sb.storage.from(b).remove([for (final f in l) '$uid/${f.name}']);
        if (r.isEmpty) break; // effacement non autorisé : on n'insiste pas
      }
    } catch (_) {}
  }
}

/// Suppression définitive du compte et des données (fonction delete_my_account côté Supabase)
Future<void> deleteAccount(BuildContext context, VoidCallback onReset) async {
  final first = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Supprimer mon compte ?'),
      content: const Text('Ton profil, tes sorties, tes messages et tes inscriptions seront effacés définitivement. Impossible de revenir en arrière.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')),
        FilledButton(style: FilledButton.styleFrom(backgroundColor: Colors.red), onPressed: () => Navigator.pop(c, true), child: const Text('Continuer')),
      ],
    ),
  );
  if (first != true || !context.mounted) return;
  final ctl = TextEditingController();
  final second = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Dernière confirmation'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        const Text('Écris SUPPRIMER pour confirmer.'),
        const SizedBox(height: 10),
        TextField(controller: ctl, autocorrect: false, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(hintText: 'SUPPRIMER')),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')),
        FilledButton(style: FilledButton.styleFrom(backgroundColor: Colors.red), onPressed: () => Navigator.pop(c, true), child: const Text('Supprimer pour toujours')),
      ],
    ),
  );
  if (!context.mounted) return;
  if (second != true || ctl.text.trim().toUpperCase() != 'SUPPRIMER') {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Suppression annulée.')));
    return;
  }
  final nav = Navigator.of(context);
  try {
    await unregisterPush();
  } catch (_) {}
  final uid = sb.auth.currentUser?.id;
  try {
    await sb.rpc('delete_my_account');
  } catch (e) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Suppression impossible pour le moment : $e')));
    return;
  }
  if (uid != null) await effaceFichiers(uid);
  try {
    await sb.auth.signOut(scope: SignOutScope.local);
  } catch (_) {}
  me = null;
  people = {};
  runs.clear();
  pastRuns.clear();
  convs = [];
  nav.popUntil((r) => r.isFirst);
  onReset();
}
