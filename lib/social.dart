import 'package:url_launcher/url_launcher.dart';
import 'dart:io';
import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'look.dart';
import 'sante.dart';
import 'fichiers.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:share_plus/share_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'data.dart';
import 'securite.dart';
import 'vocal.dart';
import 'push.dart';
import 'bilan.dart';
import 'ciel.dart';
import 'main.dart';
import 'village.dart';
import 'glucose.dart';
import 'update.dart';
import 'guard.dart';
import 'account.dart';
import 'shoes.dart';
import 'cockpit.dart';
import 'prefs.dart';
import 'store.dart';

final kAvatarColors = [kYellow, Color(0xFF6BA5D6), Color(0xFF8FBF7F), Color(0xFFE08A6B), Color(0xFFB59AD6)];

class Profile {
  Profile({required this.id, required this.prenom, required this.nom, required this.age, required this.niveau, this.color = const Color(0xFFFF5A1F), this.admin = false, this.telephone, this.ville, this.club, this.bio, this.photo, this.genre, this.seen, this.platform, this.appBuild});
  DateTime? seen;
  String? platform;
  int? appBuild;
  bool get online => seen != null && DateTime.now().difference(seen!).inSeconds < 150;
  String get seenText {
    if (online) return 'En ligne';
    if (seen == null) return niveau;
    final d = DateTime.now().difference(seen!);
    if (d.inMinutes < 60) return 'Actif il y a ${d.inMinutes} min';
    if (d.inHours < 24) return 'Actif il y a ${d.inHours} h';
    return 'Actif il y a ${d.inDays} j';
  }
  final String id;
  final bool admin;
  String? telephone, ville, club, bio, photo, genre;
  String prenom, nom, niveau;
  int age;
  Color color;
  String get full => '$prenom $nom';
  String get initials => '${prenom.isEmpty ? '' : prenom[0]}${nom.isEmpty ? '' : nom[0]}'.toUpperCase();

  factory Profile.fromRow(Map<String, dynamic> r) {
    final ci = int.tryParse('${r['avatar_color'] ?? 0}') ?? 0;
    return Profile(
      id: r['id'] as String,
      prenom: (r['prenom'] ?? '') as String,
      nom: (r['nom'] ?? '') as String,
      age: ((r['age'] ?? 0) as num).toInt(),
      niveau: (r['niveau'] ?? 'Régulier') as String,
      color: kAvatarColors[ci.abs() % kAvatarColors.length],
      admin: r['admin'] == true,
      telephone: r['telephone'] as String?,
      ville: r['ville'] as String?,
      club: r['club'] as String?,
      bio: r['bio'] as String?,
      photo: r['avatar_url'] as String?,
      genre: r['genre'] as String?,
      seen: DateTime.tryParse('${r['last_seen'] ?? ''}')?.toLocal(),
      platform: r['platform'] as String?,
      appBuild: (r['app_build'] as num?)?.toInt(),
    );
  }
}

// Profil de l'utilisateur connecté
Profile? me;
// Les autres coureurs
final List<Profile> crew = [];


class Avatar extends StatelessWidget {
  const Avatar(this.p, {super.key, this.size = 44});
  final Profile p;
  final double size;
  @override
  Widget build(BuildContext context) {
    final circle = _circle();
    if (!p.online || size < 26 || p.id == me?.id) return circle;
    final d = (size * .28).clamp(10.0, 18.0);
    return SizedBox(
      width: size,
      height: size,
      child: Stack(clipBehavior: Clip.none, children: [
        circle,
        Positioned(right: 0, bottom: 0, child: Container(width: d, height: d, decoration: BoxDecoration(color: const Color(0xFF38E08C), shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2.5)))),
      ]),
    );
  }

  Widget _circle() {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: p.color, shape: BoxShape.circle),
      child: p.photo != null && p.photo!.isNotEmpty
          ? Image.network(p.photo!, width: size, height: size, fit: BoxFit.cover, errorBuilder: (_, __, ___) => Text(p.initials, style: TextStyle(fontWeight: FontWeight.w800, color: kAsphalt, fontSize: size * .38)))
          : Text(p.initials, style: TextStyle(fontWeight: FontWeight.w800, color: kAsphalt, fontSize: size * .38)),
    );
  }
}

class SignupScreen extends StatefulWidget {
  const SignupScreen({super.key, required this.onDone});
  final VoidCallback onDone;
  @override
  State<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends State<SignupScreen> {
  final email = TextEditingController();
  final pass = TextEditingController();
  final prenom = TextEditingController();
  final nom = TextEditingController();
  final age = TextEditingController();
  final tel = TextEditingController();
  final ville = TextEditingController();
  String niveau = 'Régulier';
  String? genre;
  int colorIdx = 0;
  bool login = false;
  bool busy = false;
  bool accepte = false;
  String? error;

  @override
  void dispose() {
    email.dispose();
    pass.dispose();
    prenom.dispose();
    nom.dispose();
    age.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    setState(() => error = null);
    final mail = email.text.trim();
    if (!mail.contains('@') || pass.text.length < (login ? 6 : 10)) {
      setState(() => error = login ? 'Vérifie ton e-mail et ton mot de passe.' : 'Entre un e-mail valide et un mot de passe de 10 caractères minimum.');
      return;
    }
    final a = int.tryParse(age.text.trim());
    if (!login && (prenom.text.trim().isEmpty || nom.text.trim().isEmpty || (age.text.trim().isNotEmpty && (a == null || a < 10 || a > 99)))) {
      setState(() => error = 'Vérifie ton prénom et ton nom (l\u2019âge est facultatif).');
      return;
    }
    if (!login && !accepte) {
      setState(() => error = 'Lis et accepte le règlement pour créer ton compte.');
      return;
    }
    setState(() => busy = true);
    try {
      if (login) {
        await sb.auth.signInWithPassword(email: mail, password: pass.text);
      } else {
        final res = await sb.auth.signUp(email: mail, password: pass.text);
        final u = res.user;
        if (u == null || res.session == null) {
          setState(() {
            error = 'Ce compte existe peut-être déjà : touche « J’ai déjà un compte ».';
            busy = false;
          });
          return;
        }
        final row = <String, dynamic>{'id': u.id, 'prenom': prenom.text.trim(), 'nom': nom.text.trim(), 'niveau': niveau, 'avatar_color': '$colorIdx'};
        if (ville.text.trim().isNotEmpty) row['ville'] = ville.text.trim();
        if (genre != null) row['genre'] = genre;
        await sb.from('profiles').insert(row);
        await accepteReglement();
        // âge et téléphone restent privés (table à part)
        if (a != null || tel.text.trim().isNotEmpty) {
          try {
            await savePrivate(u.id, a, tel.text.trim().isEmpty ? null : tel.text.trim());
          } catch (_) {}
        }
      }
      await loadAll();
      if (me == null) {
        setState(() => error = 'Profil introuvable : crée un compte.');
      } else {
        widget.onDone();
        return;
      }
    } on AuthException catch (e) {
      setState(() => error = e.message);
    } catch (e) {
      setState(() => error = 'Erreur : $e');
    }
    if (mounted) setState(() => busy = false);
  }

  InputDecoration deco(String l) => InputDecoration(labelText: l, border: UnderlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none), contentPadding: const EdgeInsets.fromLTRB(16, 14, 16, 12));

  @override
  Widget build(BuildContext context) {
    final preview = Profile(id: '', prenom: prenom.text.isEmpty ? '?' : prenom.text, nom: nom.text, age: 0, niveau: niveau, color: kAvatarColors[colorIdx]);
    return Scaffold(
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.all(22), children: [
          Container(width: 48, height: 6, decoration: BoxDecoration(color: kYellow, borderRadius: BorderRadius.circular(3))),
          const SizedBox(height: 12),
          const Text('Porce’run', style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(login ? 'Content de te revoir !' : 'Crée ton profil pour t’inscrire aux sorties du village.', style: const TextStyle(color: kMuted)),
          const SizedBox(height: 20),
          if (!login) ...[
            Center(
              child: GestureDetector(
                onTap: () => setState(() => colorIdx = (colorIdx + 1) % kAvatarColors.length),
                child: Stack(children: [
                  Avatar(preview, size: 96),
                  const Positioned(right: 0, bottom: 0, child: CircleAvatar(radius: 16, backgroundColor: kAsphalt, child: Icon(Icons.photo_camera, size: 16, color: Colors.white))),
                ]),
              ),
            ),
            const SizedBox(height: 6),
            const Center(child: Text('Tu pourras ajouter ta photo dans l\u2019onglet Profil', style: TextStyle(fontSize: 12, color: kMuted))),
            const SizedBox(height: 16),
          ],
          TextField(controller: email, keyboardType: TextInputType.emailAddress, autocorrect: false, decoration: deco('Adresse e-mail')),
          const SizedBox(height: 10),
          TextField(controller: pass, obscureText: true, decoration: deco(login ? 'Mot de passe' : 'Mot de passe (10 caractères minimum)')),
          if (!login) ...[
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: TextField(controller: prenom, textCapitalization: TextCapitalization.words, decoration: deco('Prénom'), onChanged: (_) => setState(() {}))),
              const SizedBox(width: 10),
              Expanded(child: TextField(controller: nom, textCapitalization: TextCapitalization.words, decoration: deco('Nom'), onChanged: (_) => setState(() {}))),
            ]),
            const SizedBox(height: 10),
            TextField(controller: age, keyboardType: TextInputType.number, decoration: deco('Âge (facultatif, privé)')),
            const SizedBox(height: 10),
            TextField(controller: tel, keyboardType: TextInputType.phone, decoration: deco('Téléphone (facultatif, privé)')),
            const SizedBox(height: 10),
            TextField(controller: ville, textCapitalization: TextCapitalization.words, decoration: deco('Ville ou quartier (facultatif)')),
            const SizedBox(height: 16),
            const Text('Genre (facultatif)', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            GenreChoice(value: genre, onChanged: (v) => setState(() => genre = v)),
            const SizedBox(height: 14),
            const Text('Ton niveau', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Wrap(spacing: 8, children: [
              for (final n in const ['Tranquille', 'Régulier', 'Rapide'])
                ChoiceChip(label: Text(n), selected: niveau == n, selectedColor: kYellow, onSelected: (_) => setState(() => niveau = n)),
            ]),
            const SizedBox(height: 6),
            Text(const {
              'Tranquille': 'Allure plus lente que 6\'30 /km (moins de 9,2 km/h).',
              'Régulier': 'Allure entre 5\'30 et 6\'30 /km (9,2 à 10,9 km/h).',
              'Rapide': 'Allure plus rapide que 5\'30 /km (plus de 10,9 km/h).',
            }[niveau] ?? '', style: const TextStyle(fontSize: 13, color: kMuted)),
          ],
          if (!login) ...[
            const SizedBox(height: 10),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: accepte,
              onChanged: (v) => setState(() => accepte = v ?? false),
              title: const Text('J\u2019ai lu et j\u2019accepte le règlement. J\u2019ai 15 ans ou plus, ou l\u2019accord d\u2019un parent.', style: TextStyle(fontSize: 15)),
            ),
            TextButton(onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ReglementPage())), child: const Text('Lire le règlement')),
          ],
          if (error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(error!, style: const TextStyle(color: kOrange))),
          const SizedBox(height: 20),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: kYellow, foregroundColor: const Color(0xFF1B1B1B), padding: const EdgeInsets.symmetric(vertical: 16), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
            onPressed: busy ? null : submit,
            child: busy ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2)) : Text(login ? 'Me connecter' : 'Créer mon profil', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          ),
          TextButton(onPressed: () => setState(() => login = !login), child: Text(login ? 'Créer un compte' : 'J’ai déjà un compte', style: const TextStyle(color: kOrange))),
        ]),
      ),
    );
  }
}

String shortTime(DateTime t) {
  final now = DateTime.now();
  final d = DateTime(now.year, now.month, now.day).difference(DateTime(t.year, t.month, t.day)).inDays;
  if (d == 0) return '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  if (d == 1) return 'Hier';
  if (d < 7) return const ['lun.', 'mar.', 'mer.', 'jeu.', 'ven.', 'sam.', 'dim.'][t.weekday - 1];
  return '${t.day}/${t.month}';
}

class MessagesPage extends StatefulWidget {
  const MessagesPage({super.key, required this.onReset, this.members = false});
  final bool members;
  final VoidCallback onReset;
  @override
  State<MessagesPage> createState() => _MessagesPageState();
}

class _MessagesPageState extends State<MessagesPage> {
  String q = '';
  String? g;
  late bool members = widget.members;
  bool showSearch = Prefs.nouvelleVue.value;
  bool okG(Profile? p) => g == null || p?.genre == g;
  Timer? poll;

  Map<String, int> latest = {};
  Set<String>? active;

  Future<void> remindSante(Profile p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Relancer ${p.prenom} ?'),
        content: const Text('Il recevra un message avec un bouton « Importer mes sorties » pour relier sa montre (Garmin, Apple Watch…) ou Strava via Santé.'),
        actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Non')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Envoyer'))],
      ),
    );
    if (ok != true) return;
    try {
      await sb.from('messages').insert({'from_id': me!.id, 'to_id': p.id, 'body': '📲 On ne voit pas encore tes sorties sur Porce\u2019run ! Touche le bouton ci-dessous pour importer tes sorties (montre Garmin, Apple Watch, Strava… via ${p.platform == 'android' ? 'Health Connect' : 'Santé'}).'});
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Relance envoyée à ${p.prenom}')));
    } catch (_) {}
  }

  Future<void> remind(Profile p) async {
    try {
      await sb.from('messages').insert({'from_id': me!.id, 'to_id': p.id, 'body': '🔔 Une nouvelle version de Porce\u2019run est dispo ! Pense à la mettre à jour (${kStore ? 'dans ton magasin d\u2019applis' : p.platform == 'ios' ? 'dans TestFlight' : 'en ouvrant l\u2019appli'}) 🙂'});
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Rappel envoyé à ${p.prenom}')));
    } catch (_) {}
  }

  @override
  void initState() {
    super.initState();
    refresh();
    if (me?.admin ?? false) {
      latestBuilds().then((v) { if (mounted) setState(() => latest = v); });
      final since = DateTime.now().subtract(const Duration(days: 14)).toUtc().toIso8601String();
      sb.from('activities').select('user_id').gte('created_at', since).then((r) {
        if (mounted) setState(() => active = {for (final x in r) '${x['user_id']}'});
      }).catchError((_) {});
    }
    poll = Timer.periodic(const Duration(seconds: 4), (_) => refresh());
  }

  Future<void> refresh() async {
    await loadConvs();
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    poll?.cancel();
    super.dispose();
  }

  Future<void> openConv(Conv c) async {
    await markRead(c.key);
    if (!mounted) return;
    if (c.person != null) {
      await Navigator.push(context, MaterialPageRoute(builder: (_) => ChatScreen(who: c.person!)));
    } else if (c.runId != null) {
      Run? r;
      for (final x in [...runs, ...pastRuns]) {
        if (x.id == c.runId) r = x;
      }
      if (r != null) await Navigator.push(context, MaterialPageRoute(builder: (_) => RunChatScreen(run: r!)));
    }
    refresh();
  }

  void newMessage() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (c) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: .75,
        builder: (_, sc) => _PeoplePicker(controller: sc, onPick: (p) {
          Navigator.pop(c);
          Navigator.push(context, MaterialPageRoute(builder: (_) => ChatScreen(who: p))).then((_) => refresh());
        }),
      ),
    );
  }

  Future<void> removeMember(Profile p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Es-tu sûr de vouloir supprimer ${p.full} ?'),
        content: const Text('Son compte, son profil, ses messages et ses inscriptions seront supprimés définitivement.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Non')),
          FilledButton(style: FilledButton.styleFrom(backgroundColor: Colors.red), onPressed: () => Navigator.pop(c, true), child: const Text('Oui, supprimer')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await sb.rpc('delete_member', params: {'uid': p.id});
      people.remove(p.id);
      crew.removeWhere((x) => x.id == p.id);
      if (mounted) {
        setState(() {});
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${p.prenom} a été retiré.')));
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Suppression impossible : $e')));
    }
  }

  List<Widget> memberList() {
    final all = people.values.where((p) => okG(p) && (q.isEmpty || p.full.toLowerCase().contains(q))).toList()
      ..sort((a, b) {
        if (a.online != b.online) return a.online ? -1 : 1;
        return (b.seen ?? DateTime(2000)).compareTo(a.seen ?? DateTime(2000));
      });
    final on = people.values.where((p) => p.online).length;
    return [
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: surDecor(context, Row(children: [
          const Icon(Icons.circle, size: 10, color: Color(0xFF38E08C)),
          const SizedBox(width: 6),
          Expanded(child: Text('${people.length} membre${people.length > 1 ? 's' : ''}${on > 0 ? ' · $on en ligne' : ''}', style: const TextStyle(fontWeight: FontWeight.w700))),
          if (me?.admin ?? false) const Text('appui long = retirer', style: TextStyle(fontSize: 12, color: kMuted)),
        ])),
      ),
      for (final p in all)
        InkWell(
          onTap: p.id == me?.id ? null : () => Navigator.push(context, MaterialPageRoute(builder: (_) => MemberPage(p: p))).then((_) => refresh()),
          onLongPress: (me?.admin ?? false) && p.id != me?.id ? () => removeMember(p) : null,
          child: Container(
            decoration: ligneListe(context),
            margin: margeListe(),
            padding: EdgeInsets.symmetric(vertical: 10, horizontal: themeIdx.value == 1 ? 12 : 4),
            child: Row(children: [
              Avatar(p, size: 48),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                PName(p, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                if (me?.admin ?? false)
                  Wrap(children: [
                    if (p.age > 0) Text('${p.age} ans  ', style: const TextStyle(fontSize: 13, color: kMuted)),
                    if (active != null && !active!.contains(p.id) && p.id != me?.id)
                      GestureDetector(onTap: () => remindSante(p), child: const Text('aucune sortie 📲', style: TextStyle(fontSize: 12, color: Color(0xFFE08A1E), fontWeight: FontWeight.w700))),
                  ]),
                Text(p.id == me?.id ? 'Toi' : p.seenText, style: TextStyle(fontSize: 13, color: p.online ? const Color(0xFF1E9E5A) : kMuted, fontWeight: p.online ? FontWeight.w700 : FontWeight.w400)),
              ])),
              if ((me?.admin ?? false) && latest.isNotEmpty && p.id != me?.id)
                Builder(builder: (_) {
                  final l = latest[p.platform ?? ''] ?? 0;
                  final ok = p.appBuild != null && l > 0 && p.appBuild! >= l;
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ok
                        ? const Tooltip(message: 'À jour', child: Icon(Icons.verified, size: 20, color: Color(0xFF1E9E5A)))
                        : IconButton(tooltip: 'Ancienne version : envoyer un rappel', icon: const Icon(Icons.system_update, size: 20, color: Color(0xFFE08A1E)), onPressed: () => remind(p)),
                  );
                }),
              if ((me?.admin ?? false) && p.platform != null)
                Padding(padding: const EdgeInsets.only(right: 10), child: Icon(p.platform == 'ios' ? Icons.apple : Icons.android, size: 20, color: p.platform == 'ios' ? (isDark(context) ? Colors.white70 : Colors.black87) : const Color(0xFF3DDC84))),
              if (p.id != me?.id) IconButton(icon: const Icon(Icons.chat_bubble_outline, size: 20, color: kMuted), onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ChatScreen(who: p))).then((_) => refresh())),
            ]),
          ),
        ),
    ];
  }

  Widget convTile(Conv c) {
    final bold = c.unread;
    Widget avatar;
    if (c.person != null) {
      avatar = Avatar(c.person!, size: 54);
    } else {
      avatar = Container(
        width: 54,
        height: 54,
        decoration: BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: [kYellow, Color(0xFFF59E0B)])),
        child: const Icon(Icons.directions_run, color: kAsphalt, size: 28),
      );
    }
    String who = '';
    if (c.lastFromMe) {
      who = 'Toi : ';
    } else if (c.runId != null && c.lastSender != null) {
      who = '${people[c.lastSender]?.prenom ?? 'Quelqu\u2019un'} : ';
    }
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => openConv(c),
      child: Container(
        decoration: ligneListe(context),
            margin: margeListe(),
        padding: EdgeInsets.symmetric(vertical: 10, horizontal: themeIdx.value == 1 ? 12 : 4),
        child: Row(children: [
          avatar,
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(c.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, fontWeight: bold ? FontWeight.w800 : FontWeight.w600)),
              const SizedBox(height: 2),
              Row(children: [
                Flexible(child: Text('$who${apercu(c.last)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: bold ? null : kMuted, fontWeight: bold ? FontWeight.w700 : FontWeight.w400))),
                Text(' · ${shortTime(c.at)}', style: const TextStyle(color: kMuted, fontSize: 13)),
              ]),
            ]),
          ),
          if (bold) Container(width: 12, height: 12, margin: const EdgeInsets.only(left: 8), decoration: const BoxDecoration(color: kOrange, shape: BoxShape.circle)),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final list = convs.where((c) => (q.isEmpty || c.title.toLowerCase().contains(q)) && (g == null || okG(c.person))).toList();
    final others = crew.where((c) => (q.isNotEmpty || g != null) && (q.isEmpty || c.full.toLowerCase().contains(q)) && okG(c) && !convs.any((v) => v.person?.id == c.id)).toList();
    return ListView(padding: EdgeInsets.fromLTRB(16, 20, 16, 20 + MediaQuery.paddingOf(context).bottom), children: [
      Row(children: [
        Expanded(child: Text('Messages', style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800))),
        if (!Prefs.nouvelleVue.value) IconButton(
          tooltip: 'Rechercher',
          onPressed: () => setState(() {
            showSearch = !showSearch;
            if (!showSearch) {
              q = '';
              g = null;
            }
          }),
          icon: Icon(showSearch ? Icons.search_off : Icons.search),
        ),
        IconButton.filled(
          style: IconButton.styleFrom(backgroundColor: kYellow, foregroundColor: kAsphalt),
          onPressed: newMessage,
          icon: const Icon(Icons.edit_square),
          tooltip: 'Nouveau message',
        ),
      ]),
      const SizedBox(height: 10),
      SegmentedButton<bool>(
        showSelectedIcon: false,
        style: SegmentedButton.styleFrom(selectedBackgroundColor: kYellow, selectedForegroundColor: Colors.white),
        segments: [
          ButtonSegment(value: false, icon: const Icon(Icons.forum_outlined), label: Text(Prefs.nouvelleVue.value ? 'Discussions (${convs.length})' : 'Discussions')),
          ButtonSegment(value: true, icon: const Icon(Icons.groups_outlined), label: Text('Membres (${people.length})')),
        ],
        selected: {members},
        onSelectionChanged: (v) => setState(() => members = v.first),
      ),
      if (showSearch) ...[
      const SizedBox(height: 10),
      TextField(
        autofocus: !Prefs.nouvelleVue.value,
        onChanged: (v) => setState(() => q = v.trim().toLowerCase()),
        decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: 'Rechercher', contentPadding: const EdgeInsets.symmetric(vertical: 10), border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none)),
      ),
      if (me?.admin ?? false) ...[
      const SizedBox(height: 8),
      Wrap(spacing: 8, children: [
        ChoiceChip(label: const Text('Tous'), selected: g == null, onSelected: (_) => setState(() => g = null)),
        ChoiceChip(avatar: const Icon(Icons.male, size: 18, color: Color(0xFF378ADD)), label: const Text('Hommes'), selected: g == 'H', onSelected: (_) => setState(() => g = 'H')),
        ChoiceChip(avatar: const Icon(Icons.female, size: 18, color: Color(0xFFD4537E)), label: const Text('Femmes'), selected: g == 'F', onSelected: (_) => setState(() => g = 'F')),
      ]),
      ],
      ],
      const SizedBox(height: 10),
      if (members) ...memberList(),
      if (!members && crew.isNotEmpty && q.isEmpty)
        SizedBox(
          height: 86,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            for (final c in crew.where(okG))
              GestureDetector(
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ChatScreen(who: c))).then((_) => refresh()),
                child: Container(
                  width: 70,
                  margin: const EdgeInsets.only(right: 6),
                  child: Column(children: [
                    Avatar(c, size: 56),
                    const SizedBox(height: 4),
                    Container(padding: const EdgeInsets.symmetric(horizontal: 6), decoration: BoxDecoration(color: fondLisible(context), borderRadius: BorderRadius.circular(8)), child: Text(c.prenom, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, height: 1.3, fontWeight: FontWeight.w600))),
                  ]),
                ),
              ),
          ]),
        ),
      const SizedBox(height: 6),
      if (!members && list.isEmpty && others.isEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 40),
          child: Column(children: [
            const Icon(Icons.forum_outlined, size: 48, color: kMuted),
            const SizedBox(height: 10),
            const Text('Aucune discussion pour le moment', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            const Text('Touche un coureur ci-dessus ou le crayon pour écrire.', textAlign: TextAlign.center, style: TextStyle(color: kMuted)),
          ]),
        ),
      if (!members) for (final c in list) convTile(c),
      if (!members) for (final p in others)
        ListTile(contentPadding: const EdgeInsets.symmetric(horizontal: 4), leading: Avatar(p, size: 54), title: PName(p, style: const TextStyle(fontWeight: FontWeight.w600)), subtitle: const Text('Nouvelle discussion'), tileColor: fondLisible(context) ?? Colors.transparent, onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ChatScreen(who: p))).then((_) => refresh())),
    ]);
  }
}

class _PeoplePicker extends StatefulWidget {
  const _PeoplePicker({required this.controller, required this.onPick});
  final ScrollController controller;
  final void Function(Profile) onPick;
  @override
  State<_PeoplePicker> createState() => _PeoplePickerState();
}

class _PeoplePickerState extends State<_PeoplePicker> {
  String q = '';
  @override
  Widget build(BuildContext context) {
    final list = crew.where((c) => q.isEmpty || c.full.toLowerCase().contains(q)).toList();
    return ListView(controller: widget.controller, padding: const EdgeInsets.all(16), children: [
      Center(child: Container(width: 40, height: 5, decoration: BoxDecoration(color: kMuted, borderRadius: BorderRadius.circular(3)))),
      const SizedBox(height: 12),
      const Text('Nouveau message', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
      const SizedBox(height: 10),
      TextField(
        autofocus: true,
        onChanged: (v) => setState(() => q = v.trim().toLowerCase()),
        decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: 'À : nom du coureur', border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none)),
      ),
      const SizedBox(height: 8),
      if (list.isEmpty) const Padding(padding: EdgeInsets.all(20), child: Center(child: Text('Aucun coureur trouvé', style: TextStyle(color: kMuted)))),
      for (final p in list)
        ListTile(tileColor: Colors.transparent, leading: Avatar(p, size: 46), title: PName(p, style: const TextStyle(fontWeight: FontWeight.w600)), subtitle: Text(p.niveau), onTap: () => widget.onPick(p)),
    ]);
  }
}

// Bulles façon Messenger : moi à droite (jaune), les autres à gauche avec leur photo
class Bubble {
  const Bubble({required this.text, required this.mine, required this.at, this.sender, this.readAt, this.receipt = false, this.dbId});
  final String? dbId;
  final DateTime? readAt;
  final bool receipt;
  final String text;
  final bool mine;
  final DateTime at;
  final Profile? sender;
}

class BubbleList extends StatelessWidget {
  const BubbleList({super.key, required this.items, required this.controller, this.showNames = false});
  final List<Bubble> items;
  final ScrollController controller;
  final bool showNames;

  @override
  Widget build(BuildContext context) {
    final maxW = MediaQuery.of(context).size.width * .72;
    final children = <Widget>[];
    for (var i = 0; i < items.length; i++) {
      final m = items[i];
      final prev = i > 0 ? items[i - 1] : null;
      final next = i < items.length - 1 ? items[i + 1] : null;
      bool same(Bubble? a) => a != null && a.mine == m.mine && a.sender?.id == m.sender?.id && m.at.difference(a.at).inMinutes.abs() < 10;
      final first = !same(prev);
      final last = !(next != null && next.mine == m.mine && next.sender?.id == m.sender?.id && next.at.difference(m.at).inMinutes.abs() < 10);
      if (prev == null || m.at.difference(prev.at).inMinutes > 30) {
        children.add(Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Center(child: Text('${shortTime(m.at) == '${m.at.hour.toString().padLeft(2, '0')}:${m.at.minute.toString().padLeft(2, '0')}' ? 'Aujourd\u2019hui' : shortTime(m.at)} · ${m.at.hour.toString().padLeft(2, '0')}:${m.at.minute.toString().padLeft(2, '0')}', style: const TextStyle(fontSize: 12, color: kMuted))),
        ));
      }
      const r = Radius.circular(20);
      const s = Radius.circular(5);
      final radius = m.mine
          ? BorderRadius.only(topLeft: r, bottomLeft: r, topRight: first ? r : s, bottomRight: last ? r : s)
          : BorderRadius.only(topRight: r, bottomRight: r, topLeft: first ? r : s, bottomLeft: last ? r : s);
      children.add(Padding(
        padding: EdgeInsets.only(top: first ? 6 : 1.5),
        child: Row(mainAxisAlignment: m.mine ? MainAxisAlignment.end : MainAxisAlignment.start, crossAxisAlignment: CrossAxisAlignment.end, children: [
          if (!m.mine) SizedBox(width: 34, child: last && m.sender != null ? Avatar(m.sender!, size: 28) : null),
          Column(crossAxisAlignment: m.mine ? CrossAxisAlignment.end : CrossAxisAlignment.start, children: [
            if (!m.mine && showNames && first && m.sender != null) Padding(padding: const EdgeInsets.only(left: 12, bottom: 2), child: Text(m.sender!.prenom, style: const TextStyle(fontSize: 12, color: kMuted))),
            if (m.text.startsWith('[img]'))
              GestureDetector(
                onTap: () => showPhoto(context, m.text.substring(5)),
                child: ClipRRect(
                  borderRadius: radius,
                  child: Image.network(m.text.substring(5), width: maxW * .8, fit: BoxFit.cover, errorBuilder: (_, __, ___) => Container(width: maxW * .8, height: 120, color: cardColor(context), alignment: Alignment.center, child: const Icon(Icons.broken_image_outlined, color: kMuted))),
                ),
              )
            else if (estVocal(m.text))
              Container(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8), decoration: BoxDecoration(color: m.mine ? kYellow : cardColor(context), borderRadius: radius), child: VocalPlayer(url: urlVocal(m.text), color: m.mine ? kAsphalt : kYellow))
            else
            GestureDetector(
              onLongPress: () async {
                final canDel = m.mine && m.receipt && m.readAt == null && m.dbId != null;
                if (!canDel) {
                  Clipboard.setData(ClipboardData(text: m.text));
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Message copié ✅'), duration: Duration(seconds: 1)));
                  return;
                }
                final c = await showModalBottomSheet<int>(
                  context: context,
                  builder: (c) => SafeArea(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      ListTile(leading: const Icon(Icons.copy), title: const Text('Copier'), onTap: () => Navigator.pop(c, 0)),
                      ListTile(leading: const Icon(Icons.delete_outline, color: kOrange), title: const Text('Supprimer (pas encore lu)', style: TextStyle(color: kOrange)), onTap: () => Navigator.pop(c, 1)),
                    ]),
                  ),
                );
                if (c == 0) {
                  Clipboard.setData(ClipboardData(text: m.text));
                } else if (c == 1) {
                  try {
                    final r = await sb.from('messages').delete().eq('id', m.dbId!).isFilter('read_at', null).select();
                    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(r.isEmpty ? 'Trop tard, le message a déjà été lu.' : 'Message supprimé 🗑️')));
                  } catch (_) {}
                }
              },
              child: Container(
              constraints: BoxConstraints(maxWidth: maxW),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              decoration: BoxDecoration(color: m.mine ? kYellow : cardColor(context), borderRadius: radius),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(m.text, style: TextStyle(fontSize: 15.5, color: m.mine ? kAsphalt : null)),
                if (!m.mine && (m.text.startsWith('📲 ') || m.text.startsWith('🔔 Une nouvelle version')))
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: kYellow),
                      onPressed: () async {
                        if (m.text.startsWith('📲 ')) {
                          final r = await importSante().catchError((e) => 'Erreur : $e');
                          if (context.mounted) await showSanteResult(context, r);
                        } else {
                          await launchUrl(Uri.parse(kStore ? lienStore : Platform.isIOS ? 'itms-beta://' : kApkUrl), mode: LaunchMode.externalApplication);
                        }
                      },
                      icon: Icon(m.text.startsWith('📲 ') ? Icons.favorite : Icons.system_update),
                      label: Text(m.text.startsWith('📲 ') ? 'Importer mes sorties' : 'Mettre à jour'),
                    ),
                  ),
              ]),
            )),
          ]),
        ]),
      ));
    }
    // « Vu à … » sous le dernier message envoyé (messages privés)
    if (items.isNotEmpty && items.last.mine && items.last.receipt) {
      final r = items.last.readAt;
      children.add(Padding(
        padding: const EdgeInsets.only(top: 2, right: 6),
        child: Text(r == null ? 'Envoyé' : 'Vu à ${r.hour.toString().padLeft(2, '0')}:${r.minute.toString().padLeft(2, '0')}', textAlign: TextAlign.right, style: TextStyle(fontSize: 12, color: r == null ? kMuted : kYellow, fontWeight: FontWeight.w600)),
      ));
    }
    return ListView(controller: controller, reverse: false, padding: const EdgeInsets.fromLTRB(12, 8, 12, 12), children: children);
  }
}

class Composer extends StatelessWidget {
  const Composer({super.key, required this.ctrl, required this.onSend, this.hint = 'Message…', this.onPhoto});
  final TextEditingController ctrl;
  final void Function(String) onSend;
  final VoidCallback? onPhoto;
  final String hint;
  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          if (onPhoto != null) IconButton(tooltip: 'Envoyer une photo', onPressed: onPhoto, icon: Icon(Icons.photo_camera_rounded, color: kYellow)),
          Expanded(
            child: TextField(
              controller: ctrl,
              minLines: 1,
              maxLines: 5,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(hintText: hint, contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10), border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none)),
            ),
          ),
          const SizedBox(width: 8),
          IconButton.filled(style: IconButton.styleFrom(backgroundColor: kYellow, foregroundColor: kAsphalt), onPressed: () => onSend(ctrl.text), icon: const Icon(Icons.send_rounded)),
        ]),
      ),
    );
  }
}

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, required this.who});
  final Profile who;
  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final ctrl = TextEditingController();
  final scroll = ScrollController();
  Timer? poll;
  List<Bubble> msgs = [];
  bool typing = false;
  DateTime? _sentTyping;
  String get key => 'dm:${widget.who.id}';

  @override
  void initState() {
    super.initState();
    openChat = key;
    load();
    poll = Timer.periodic(const Duration(seconds: 3), (_) => load());
    ctrl.addListener(onType);
  }

  // Signale « en train d'écrire » (au plus toutes les 3 s)
  void onType() {
    final uid = me?.id;
    if (uid == null || ctrl.text.trim().isEmpty) return;
    final now = DateTime.now();
    if (_sentTyping != null && now.difference(_sentTyping!).inSeconds < 3) return;
    _sentTyping = now;
    sb.from('profiles').update({'typing_to': widget.who.id, 'typing_at': now.toUtc().toIso8601String()}).eq('id', uid).then((_) {}, onError: (_) {});
  }

  void toBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (scroll.hasClients) scroll.animateTo(scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    });
  }

  Future<void> load() async {
    final mine = me?.id;
    if (mine == null) return;
    final other = widget.who.id;
    try {
      final t = await sb.from('profiles').select('typing_to,typing_at,last_seen').eq('id', other).maybeSingle();
      final at = DateTime.tryParse('${t?['typing_at'] ?? ''}');
      final isTyping = t?['typing_to'] == mine && at != null && DateTime.now().toUtc().difference(at.toUtc()).inSeconds < 7;
      widget.who.seen = DateTime.tryParse('${t?['last_seen'] ?? ''}')?.toLocal() ?? widget.who.seen;
      if (mounted && isTyping != typing) setState(() => typing = isTyping);
      if (isTyping) toBottom();
    } catch (_) {}
    try {
      final rows = await sb.from('messages').select().or('and(from_id.eq.$mine,to_id.eq.$other),and(from_id.eq.$other,to_id.eq.$mine)').order('created_at', ascending: true);
      final list = <Bubble>[
        for (final r in rows) Bubble(text: '${r['body']}', mine: r['from_id'] == mine, at: DateTime.parse('${r['created_at']}').toLocal(), sender: r['from_id'] == mine ? me : widget.who, readAt: DateTime.tryParse('${r['read_at'] ?? ''}')?.toLocal(), receipt: true, dbId: '${r['id']}'),
      ];
      if (rows.any((r) => r['to_id'] == mine && r['from_id'] == other && r['read_at'] == null)) {
        sb.from('messages').update({'read_at': DateTime.now().toUtc().toIso8601String()}).eq('to_id', mine).eq('from_id', other).isFilter('read_at', null).then((_) {}).catchError((_) {});
      }
      final grew = list.length != msgs.length;
      if (grew && msgs.isNotEmpty && list.isNotEmpty && !list.last.mine) HapticFeedback.mediumImpact();
      if (mounted) setState(() => msgs = list);
      if (grew) toBottom();
      markRead(key);
    } catch (_) {}
  }

  Future<void> send(String t) async {
    t = t.trim();
    if (t.isEmpty) return;
    ctrl.clear();
    setState(() => msgs = [...msgs, Bubble(text: t, mine: true, at: DateTime.now(), sender: me)]);
    toBottom();
    try {
      await sb.from('messages').insert({'to_id': widget.who.id, 'body': t});
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Message non envoyé.')));
    }
  }

  @override
  void dispose() {
    if (openChat == key) openChat = null;
    poll?.cancel();
    ctrl.dispose();
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: GestureDetector(
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => PersonPage(p: widget.who))),
          child: Row(children: [
            Avatar(widget.who, size: 38),
            const SizedBox(width: 10),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [PName(widget.who, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17)), Text(widget.who.seenText, style: TextStyle(fontSize: 12, color: widget.who.online ? const Color(0xFF38E08C) : kMuted, fontWeight: widget.who.online ? FontWeight.w700 : FontWeight.w400))])),
          ]),
        ),
        actions: [MenuMembre(userId: widget.who.id, genre: 'message', extrait: msgs.where((m) => !m.mine).lastOrNull?.text, onChange: () => Navigator.maybePop(context))],
      ),
      body: Column(children: [
        Expanded(
          child: msgs.isEmpty
              ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Avatar(widget.who, size: 80), const SizedBox(height: 10), PName(widget.who, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)), const SizedBox(height: 4), const Text('Dis bonjour 👋', style: TextStyle(color: kMuted))]))
              : BubbleList(items: msgs, controller: scroll),
        ),
        if (typing)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Row(children: [
              Avatar(widget.who, size: 24),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(color: const Color(0xFFE6E6E2), borderRadius: BorderRadius.circular(18)),
                child: const TypingDots(),
              ),
              const SizedBox(width: 8),
              Text('${widget.who.prenom} écrit…', style: const TextStyle(fontSize: 12, color: kMuted)),
            ]),
          ),
        Composer(ctrl: ctrl, onSend: send, onPhoto: () async {
          final u = await pickChatPhoto(context);
          if (u != null) send(u);
        }),
      ]),
    );
  }
}

// Aperçu de ce qui s'affichera sur l'écran verrouillé (Live Activity iOS, version réelle)
void showLockPreview(BuildContext context, double km, int sec, double pace, double total) {
  final remaining = pace > 0 ? ((total - km) * pace).round() : 0;
  final turnIn = ((1 - (km % 1)) * 1000).round();
  final left = km.floor().isEven;
  showModalBottomSheet(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (_) => Container(
      margin: const EdgeInsets.all(16),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: const Color(0xFF1C1D21), borderRadius: BorderRadius.circular(28)),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Aperçu écran verrouillé', style: TextStyle(color: Colors.white54, fontSize: 12)),
        const SizedBox(height: 10),
        Row(children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(color: kYellow, borderRadius: BorderRadius.circular(18)),
            child: Icon(left ? Icons.turn_left : Icons.turn_right, size: 40, color: kAsphalt),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Dans $turnIn m · ${left ? 'à gauche' : 'à droite'}', style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
              Text(pace > 0 ? 'soit ${fmtTime((turnIn / 1000 * pace).round())} à ton allure' : '', style: const TextStyle(color: Colors.white70)),
            ]),
          ),
        ]),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(child: _lockStat('${km2(km)} km', 'Distance')),
          Expanded(child: _lockStat(fmtTime(sec), 'Temps')),
          Expanded(child: _lockStat(pace > 0 ? fmtTime(remaining) : '--', 'Reste estimé')),
        ]),
      ]),
    ),
  );
}

Widget _lockStat(String v, String l) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(v, style: TextStyle(color: kYellow, fontSize: 20, fontWeight: FontWeight.w800)),
      Text(l, style: const TextStyle(color: Colors.white60, fontSize: 11)),
    ]);


// ---------------------------------------------------------------------------
// Mon profil (modifiable) et fiche d'un coureur
// ---------------------------------------------------------------------------

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key, required this.onReset});
  final VoidCallback onReset;
  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  final prenom = TextEditingController(text: me?.prenom ?? '');
  final nom = TextEditingController(text: me?.nom ?? '');
  final age = TextEditingController(text: (me?.age ?? 0) > 0 ? '${me!.age}' : '');
  final tel = TextEditingController(text: me?.telephone ?? '');
  final ville = TextEditingController(text: me?.ville ?? '');
  final club = TextEditingController(text: me?.club ?? '');
  final bio = TextEditingController(text: me?.bio ?? '');
  String niveau = me?.niveau ?? 'Régulier';
  String? genre = me?.genre;
  int colorIdx = math.max(0, kAvatarColors.indexOf(me?.color ?? kYellow));
  bool saving = false;
  bool uploading = false;
  String? photo = me?.photo;
  String? msg;

  Future<void> pickPhoto(ImageSource src) async {
    try {
      final x = await ImagePicker().pickImage(source: src, maxWidth: 1600, maxHeight: 1600, imageQuality: 90);
      if (x == null) return;
      setState(() => uploading = true);
      final raw = await x.readAsBytes();
      if (!mounted) return;
      final bytes = await Navigator.push<Uint8List>(context, MaterialPageRoute(builder: (_) => CropScreen(bytes: raw)));
      if (bytes == null) {
        setState(() => uploading = false);
        return;
      }
      final path = '${me!.id}/${DateTime.now().millisecondsSinceEpoch}.png';
      await sb.storage.from('avatars').uploadBinary(path, bytes, fileOptions: const FileOptions(contentType: 'image/png', upsert: true));
      final url = sb.storage.from('avatars').getPublicUrl(path);
      await sb.from('profiles').update({'avatar_url': url}).eq('id', me!.id);
      await loadAll();
      if (mounted) setState(() {
        photo = url;
        msg = 'Photo enregistrée';
      });
    } catch (e) {
      if (mounted) setState(() => msg = 'Photo non enregistrée : $e');
    }
    if (mounted) setState(() => uploading = false);
  }

  Future<void> removePhoto() async {
    try {
      await sb.from('profiles').update({'avatar_url': null}).eq('id', me!.id);
      await loadAll();
      if (mounted) setState(() => photo = null);
    } catch (_) {}
  }

  void photoMenu() {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.photo_library_outlined), title: const Text('Choisir dans mes photos'), onTap: () {
            Navigator.pop(c);
            pickPhoto(ImageSource.gallery);
          }),
          ListTile(leading: const Icon(Icons.photo_camera_outlined), title: const Text('Prendre une photo'), onTap: () {
            Navigator.pop(c);
            pickPhoto(ImageSource.camera);
          }),
          ListTile(leading: const Icon(Icons.palette_outlined), title: const Text('Changer la couleur'), onTap: () {
            Navigator.pop(c);
            setState(() => colorIdx = (colorIdx + 1) % kAvatarColors.length);
          }),
          if (photo != null)
            ListTile(leading: const Icon(Icons.delete_outline, color: kOrange), title: const Text('Retirer la photo', style: TextStyle(color: kOrange)), onTap: () {
              Navigator.pop(c);
              removePhoto();
            }),
        ]),
      ),
    );
  }

  bool isDirty() {
    final p = me;
    if (p == null) return false;
    return prenom.text.trim() != p.prenom ||
        nom.text.trim() != p.nom ||
        age.text.trim() != (p.age > 0 ? '${p.age}' : '') ||
        tel.text.trim() != (p.telephone ?? '') ||
        ville.text.trim() != (p.ville ?? '') ||
        club.text.trim() != (p.club ?? '') ||
        bio.text.trim() != (p.bio ?? '') ||
        niveau != p.niveau ||
        genre != p.genre ||
        colorIdx != math.max(0, kAvatarColors.indexOf(p.color));
  }

  void _markDirty() => profileDirty.value = isDirty();

  @override
  void initState() {
    super.initState();
    for (final c in [prenom, nom, age, tel, ville, club, bio]) {
      c.addListener(_markDirty);
    }
    profileSaveHook = save;
    profileDirty.value = false;
  }

  @override
  void dispose() {
    profileSaveHook = null;
    profileDirty.value = false;
    for (final c in [prenom, nom, age, tel, ville, club, bio]) {
      c.dispose();
    }
    super.dispose();
  }

  String? opt(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();

  Future<bool> save() async {
    final a = int.tryParse(age.text.trim());
    if (prenom.text.trim().isEmpty || nom.text.trim().isEmpty || (age.text.trim().isNotEmpty && (a == null || a < 10 || a > 99))) {
      setState(() => msg = 'Vérifie ton prénom, ton nom et ton âge.');
      return false;
    }
    setState(() {
      saving = true;
      msg = null;
    });
    var ok = false;
    try {
      await sb.from('profiles').update({
        'prenom': prenom.text.trim(),
        'nom': nom.text.trim(),
        'niveau': niveau,
        'avatar_color': '$colorIdx',
        'ville': opt(ville),
        'club': opt(club),
        'bio': opt(bio),
        'genre': genre,
      }).eq('id', me!.id);
      // âge et téléphone : table privée
      await savePrivate(me!.id, a, opt(tel));
      await loadAll();
      msg = 'Profil enregistré';
      ok = true;
    } catch (e) {
      msg = 'Erreur : $e';
    }
    if (mounted) setState(() => saving = false);
    _markDirty();
    return ok;
  }

  InputDecoration deco(String l) => InputDecoration(labelText: l, border: UnderlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none), contentPadding: const EdgeInsets.fromLTRB(16, 14, 16, 12));

  @override
  Widget build(BuildContext context) {
    final p = me;
    if (p == null) return const SizedBox();
    final preview = Profile(id: '', prenom: prenom.text.isEmpty ? '?' : prenom.text, nom: nom.text, age: 0, niveau: niveau, color: kAvatarColors[colorIdx], photo: photo);
    final neuf = Prefs.nouvelleVue.value;
    final formulaire = <Widget>[
      Row(children: [
        Expanded(child: TextField(controller: prenom, textCapitalization: TextCapitalization.words, decoration: deco('Prénom'), onChanged: (_) => setState(() {}))),
        const SizedBox(width: 10),
        Expanded(child: TextField(controller: nom, textCapitalization: TextCapitalization.words, decoration: deco('Nom'), onChanged: (_) => setState(() {}))),
      ]),
      const SizedBox(height: 10),
      TextField(controller: age, keyboardType: TextInputType.number, decoration: deco('Âge (facultatif, privé)')),
      const SizedBox(height: 14),
      const Text('Niveau', style: TextStyle(fontWeight: FontWeight.w700)),
      const SizedBox(height: 6),
      Wrap(spacing: 8, children: [
        for (final n in const ['Tranquille', 'Régulier', 'Rapide'])
          ChoiceChip(label: Text(n), selected: niveau == n, selectedColor: kYellow, onSelected: (_) => setState(() => niveau = n)),
      ]),
            const SizedBox(height: 6),
            Text(const {
              'Tranquille': 'Allure plus lente que 6\'30 /km (moins de 9,2 km/h).',
              'Régulier': 'Allure entre 5\'30 et 6\'30 /km (9,2 à 10,9 km/h).',
              'Rapide': 'Allure plus rapide que 5\'30 /km (plus de 10,9 km/h).',
            }[niveau] ?? '', style: const TextStyle(fontSize: 13, color: kMuted)),
      const SizedBox(height: 14),
      const Text('Genre (facultatif)', style: TextStyle(fontWeight: FontWeight.w700)),
      const SizedBox(height: 6),
      GenreChoice(value: genre, onChanged: (v) => setState(() => genre = v)),
      const SizedBox(height: 16),
      const Text('Pour te contacter (facultatif)', style: TextStyle(fontWeight: FontWeight.w700)),
      const Text('Ton téléphone reste privé : toi seul le vois. La ville, le club et la présentation sont visibles par les autres coureurs.', style: TextStyle(fontSize: 12, color: kMuted)),
      const SizedBox(height: 8),
      TextField(controller: tel, keyboardType: TextInputType.phone, decoration: deco('Téléphone (privé)')),
      const SizedBox(height: 10),
      TextField(controller: ville, textCapitalization: TextCapitalization.words, decoration: deco('Ville ou quartier')),
      const SizedBox(height: 10),
      TextField(controller: club, decoration: deco('Club ou groupe de sortie')),
      const SizedBox(height: 10),
      TextField(controller: bio, maxLines: 3, decoration: deco('Présentation')),
      if (msg != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(msg!, style: TextStyle(color: msg == 'Profil enregistré' || msg == 'Photo enregistrée' ? Colors.green.shade700 : kOrange))),
      const SizedBox(height: 18),
      FilledButton(
        style: FilledButton.styleFrom(backgroundColor: kYellow, foregroundColor: const Color(0xFF1B1B1B), padding: const EdgeInsets.symmetric(vertical: 16), elevation: 6, shadowColor: const Color(0x66F5C518), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
        onPressed: saving ? null : save,
        child: saving ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Enregistrer', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
      ),
    ];
    // tous les blocs restent ouverts : sinon ils se rechargent en défilant et la page saute
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + MediaQuery.paddingOf(context).bottom),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (!neuf) ...[
        Container(width: 48, height: 6, decoration: BoxDecoration(color: kYellow, borderRadius: BorderRadius.circular(3))),
        const SizedBox(height: 12),
      ],
      Row(children: [
        const Expanded(child: Text('Mon profil', style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800))),
        if (neuf) IconButton(tooltip: 'Préférences', icon: Icon(Icons.settings_outlined, color: kYellow, size: 28), onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => SettingsPage(onReset: widget.onReset)))),
      ]),
      const SizedBox(height: 16),
      Center(
        child: GestureDetector(
          onTap: uploading ? null : photoMenu,
          child: Stack(children: [
            Container(
              decoration: const BoxDecoration(shape: BoxShape.circle, boxShadow: [BoxShadow(color: Color(0x33000000), blurRadius: 20, offset: Offset(0, 8))]),
              child: Avatar(preview, size: 110),
            ),
            Positioned(
              right: 0,
              bottom: 0,
              child: CircleAvatar(radius: 18, backgroundColor: kYellow, child: uploading ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: kAsphalt)) : const Icon(Icons.photo_camera, size: 18, color: kAsphalt)),
            ),
          ]),
        ),
      ),
      if (photo == null || '$photo'.isEmpty) ...[
        const SizedBox(height: 6),
        const Center(child: Text('Touche ta pastille pour ajouter une photo', style: TextStyle(fontSize: 12, color: kMuted))),
      ],
      const SizedBox(height: 16),
      if (neuf) ...[const IdentiteProfil(), const SizedBox(height: 16)],
      const StatsCard(),
      const BadgesRow(),
      const SizedBox(height: 10),
      if (neuf) ...[const ChaussuresCarte(), const Connectes(), const SizedBox(height: 4)],
      const SanteTile(),
      const FichiersTile(),
      if (!kStore) const Glass(padding: EdgeInsets.zero, child: GlucoseTile()),
      const SizedBox(height: 10),
      if (!neuf) Glass(
        padding: EdgeInsets.zero,
        child: ListTile(
          tileColor: Colors.transparent,
          leading: Icon(Icons.hiking, color: kYellow),
          title: const Text('Mes chaussures', style: TextStyle(fontWeight: FontWeight.w700)),
          subtitle: const Text('Les kilomètres de chaque paire'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ShoesPage())),
        ),
      ),
      const SizedBox(height: 10),
      Glass(
        padding: EdgeInsets.zero,
        child: ListTile(
          tileColor: Colors.transparent,
          leading: Icon(Icons.tune, color: kYellow),
          title: const Text('Préférences', style: TextStyle(fontWeight: FontWeight.w700)),
          subtitle: const Text('Thème, carte, voix, badges, compte'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => SettingsPage(onReset: widget.onReset))),
        ),
      ),
      const SizedBox(height: 10),
      Glass(
        padding: EdgeInsets.zero,
        child: ListTile(
          tileColor: Colors.transparent,
          leading: Icon(Icons.share, color: kYellow),
          title: const Text('Inviter des amis', style: TextStyle(fontWeight: FontWeight.w700)),
          subtitle: const Text('Envoie le lien pour installer Porce\u2019run'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => invite(context),
        ),
      ),
      const SizedBox(height: 10),
      Glass(
        padding: EdgeInsets.zero,
        child: ListTile(
          tileColor: Colors.transparent,
          leading: Icon(Icons.lightbulb_outline, color: kYellow),
          title: const Text('Idées et suggestions', style: TextStyle(fontWeight: FontWeight.w700)),
          subtitle: const Text('Une idée, un bug ? Écris directement au créateur de l\u2019appli'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () {
            Profile? boss;
            for (final p in people.values) {
              if (p.prenom == 'Raphaël' && p.nom.toLowerCase().startsWith('muller')) boss = p;
            }
            if (boss == null || boss.id == me?.id) {
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('C\u2019est toi le créateur 😉 Les idées arriveront dans tes messages.')));
              return;
            }
            final b = boss;
            Navigator.push(context, MaterialPageRoute(builder: (_) => ChatScreen(who: b)));
          },
        ),
      ),
      const SizedBox(height: 10),
      ValueListenableBuilder<String>(
        valueListenable: pushStatus,
        builder: (_, v, __) => Row(children: [
          Icon(v.contains('✅') ? Icons.notifications_active : Icons.notifications_off_outlined, size: 18, color: v.contains('✅') ? const Color(0xFF38E08C) : kMuted),
          const SizedBox(width: 8),
          Expanded(child: Text(v, style: const TextStyle(fontSize: 13, color: kMuted))),
          if (!v.contains('✅')) TextButton(onPressed: registerPush, child: const Text('Réessayer')),
        ]),
      ),
      const SizedBox(height: 18),
      if (neuf)
        Glass(
          padding: EdgeInsets.zero,
          child: Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              leading: Icon(Icons.badge_outlined, color: kYellow),
              title: const Text('Modifier mes informations', style: TextStyle(fontWeight: FontWeight.w700)),
              subtitle: const Text('Nom, âge, téléphone, présentation'),
              expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
              childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              children: formulaire,
            ),
          ),
        )
      else
        ...formulaire,
      const SizedBox(height: 8),
      OutlinedButton.icon(
        style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
        onPressed: () async {
          await unregisterPush();
          await sb.auth.signOut();
          me = null;
          widget.onReset();
        },
        icon: const Icon(Icons.logout),
        label: const Text('Me déconnecter'),
      ),
    ]));
  }
}

class PersonPage extends StatelessWidget {
  const PersonPage({super.key, required this.p});
  final Profile p;

  Widget line(IconData i, String label, String? v) {
    if (v == null || v.isEmpty) return const SizedBox();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Glass(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(children: [
          Icon(i, color: kOrange),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(label, style: const TextStyle(fontSize: 12, color: kMuted)), SelectableText(v, style: const TextStyle(fontWeight: FontWeight.w600))])),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        Center(child: Container(decoration: const BoxDecoration(shape: BoxShape.circle, boxShadow: [BoxShadow(color: Color(0x33000000), blurRadius: 20, offset: Offset(0, 8))]), child: Avatar(p, size: 100))),
        const SizedBox(height: 12),
        Center(child: PName(p, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800))),
        Center(child: Text(p.age > 0 ? '${p.age} ans · ${p.niveau}' : p.niveau, style: const TextStyle(color: kMuted))),
        const SizedBox(height: 18),
        line(Icons.phone, 'Téléphone', p.telephone),
        line(Icons.place, 'Ville', p.ville),
        line(Icons.groups, 'Club', p.club),
        line(Icons.person, 'Présentation', p.bio),
        const SizedBox(height: 8),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: kYellow, foregroundColor: const Color(0xFF1B1B1B), padding: const EdgeInsets.symmetric(vertical: 16), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ChatScreen(who: p))),
          icon: const Icon(Icons.chat_bubble_outline),
          label: const Text('Envoyer un message', style: TextStyle(fontWeight: FontWeight.w800)),
        ),
      ]),
    );
  }
}


class StatsCard extends StatefulWidget {
  const StatsCard({super.key});
  @override
  State<StatsCard> createState() => _StatsCardState();
}

class _StatsCardState extends State<StatsCard> {
  Stats? st;
  bool loading = true;

  int period = 3;
  static const periods = ['Semaine', 'Mois', 'Année', 'Tout'];

  /// 0 : période en cours, -1 : la précédente…
  int recul = 0;
  int demande = 0;

  (DateTime, DateTime)? bornes([int? r]) {
    final n = DateTime.now(), k = r ?? recul;
    return switch (period) {
      0 => (DateTime(n.year, n.month, n.day - n.weekday + 1 + 7 * k), DateTime(n.year, n.month, n.day - n.weekday + 8 + 7 * k)),
      1 => (DateTime(n.year, n.month + k), DateTime(n.year, n.month + k + 1)),
      2 => (DateTime(n.year + k), DateTime(n.year + k + 1)),
      _ => null,
    };
  }

  /// « Janvier 2027 », « 2026 », « Du 28 décembre au 3 janvier »
  String nomPeriode() {
    final b = bornes();
    if (b == null) return '';
    final (a, z) = b;
    if (period == 1) return '${kMonthsLong[a.month - 1][0].toUpperCase()}${kMonthsLong[a.month - 1].substring(1)} ${a.year}';
    if (period == 2) return '${a.year}';
    final d = DateTime(z.year, z.month, z.day - 1);
    return 'Du ${a.day}${a.month == d.month ? '' : ' ${kMonthsLong[a.month - 1]}'} au ${d.day} ${kMonthsLong[d.month - 1]}${d.year == DateTime.now().year ? '' : ' ${d.year}'}';
  }

  /// Inutile de reculer avant la toute première sortie
  bool get reculPossible {
    final b = bornes(), p = premiere;
    return b != null && p != null && p.isBefore(b.$1);
  }

  DateTime? premiere;

  void reload() {
    final n = ++demande, b = bornes();
    setState(() => calcul = true);
    myStats(since: b?.$1, until: b?.$2).then((v) {
      if (!mounted || n != demande) return; // on a changé de période entre-temps
      setState(() {
        st = v;
        premiere = v?.premiere ?? premiere;
        loading = calcul = false;
      });
    }).catchError((_) {
      if (mounted && n == demande) setState(() => loading = calcul = false);
    });
  }

  bool calcul = false;

  void bouge(int d) {
    recul += d;
    reload();
  }

  @override
  void initState() {
    super.initState();
    reload();
  }

  Widget cell(String v, String l) => Expanded(
        child: Column(children: [
          Text(v, style: TextStyle(color: isDark(context) ? Colors.white : const Color(0xFF2A2D32), fontSize: 20, fontWeight: FontWeight.w800)),
          Text(l, textAlign: TextAlign.center, style: const TextStyle(color: kMuted, fontSize: 11)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final x = st;
    final has = x != null && x.count > 0;
    String endurance = '—';
    if (has) {
      endurance = x.longestKm >= 21 ? 'Semi' : x.longestKm >= 15 ? '15 km' : x.longestKm >= 10 ? '10 km' : x.longestKm >= 5 ? '5 km' : '< 5 km';
    }
    return Glass(
      child: loading
          ? Center(child: Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator(color: kYellow)))
          : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('MES STATISTIQUES', style: TextStyle(color: kYellow, fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 1.2)),
              const SizedBox(height: 10),
              Row(children: [
                for (var i = 0; i < periods.length; i++)
                  Expanded(
                    child: GestureDetector(
                      onTap: () {
                        period = i;
                        recul = 0;
                        reload();
                      },
                      child: Container(
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        padding: const EdgeInsets.symmetric(vertical: 7),
                        decoration: BoxDecoration(color: period == i ? kYellow : (isDark(context) ? Colors.white10 : const Color(0x14000000)), borderRadius: BorderRadius.circular(20)),
                        child: Text(periods[i], textAlign: TextAlign.center, style: TextStyle(color: period == i ? Colors.white : (isDark(context) ? Colors.white : const Color(0xFF2A2D32)), fontSize: 12, fontWeight: period == i ? FontWeight.w800 : FontWeight.w500)),
                      ),
                    ),
                  ),
              ]),
              if (period < 3)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(children: [
                    IconButton(tooltip: 'Période précédente', onPressed: reculPossible ? () => bouge(-1) : null, icon: Icon(Icons.chevron_left, size: 32, color: reculPossible ? kYellow : kMuted.withValues(alpha: .35))),
                    Expanded(child: FittedBox(fit: BoxFit.scaleDown, child: Text(nomPeriode(), maxLines: 1, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)))),
                    IconButton(tooltip: 'Période suivante', onPressed: recul < 0 ? () => bouge(1) : null, icon: Icon(Icons.chevron_right, size: 32, color: recul < 0 ? kYellow : kMuted.withValues(alpha: .35))),
                  ]),
                ),
              SizedBox(height: 14, child: calcul ? Center(child: LinearProgressIndicator(minHeight: 2, color: kYellow)) : null),
              if (!has && period < 3 && premiere != null)
                const Padding(padding: EdgeInsets.symmetric(vertical: 10), child: Text('Aucune sortie sur cette période.', style: TextStyle(color: kMuted, fontSize: 16)))
              else if (!has)
                const Text('Fais ta première sortie avec « Courir seul » ou une sortie du village : tes statistiques se calculeront automatiquement.', style: TextStyle(color: kMuted))
              else ...[
                Row(children: [cell('${x.count}', x.count > 1 ? 'sorties' : 'sortie'), cell(km1(x.totalKm), 'km au total'), cell(fmtTime(x.totalSec), 'temps total')]),
                const SizedBox(height: 14),
                Row(children: [
                  // sur une période, la moyenne de toute la période ; au total, la forme du moment
                  period < 3 ? cell(x.totalKm > 0 ? fmtPace(x.totalSec / x.totalKm) : '—', 'allure\nmoyenne') : cell(x.recentPace > 0 ? fmtPace(x.recentPace) : '—', 'allure moyenne\n(5 dernières)'),
                  cell(x.bestPace > 0 ? fmtPace(x.bestPace) : '—', 'meilleure\nallure /km'),
                  period < 3 ? cell(km1(x.totalKm / x.count), 'km par sortie\nen moyenne') : cell(km1(x.weekKm), 'km cette\nsemaine'),
                ]),
                const SizedBox(height: 14),
                Row(children: [
                  cell(km1(x.longestKm), 'plus longue\nsortie (km)'),
                  cell(endurance, 'distance\nmaîtrisée'),
                  cell(x.recentPace > 0 ? niveauAllure(x.recentPace) : '—', 'ton niveau'),
                ]),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 13)),
                    onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => BilanPage(mois: period == 1 ? bornes()!.$1 : null))),
                    icon: const Icon(Icons.auto_awesome),
                    label: const Text('Mon bilan du mois en image', style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
              ],
            ]),
    );
  }
}


// Recadrage de la photo : on zoome / déplace avec les doigts dans le cercle, puis « Valider »
class CropScreen extends StatefulWidget {
  const CropScreen({super.key, required this.bytes, this.aspect = 1});
  final Uint8List bytes;
  final double aspect;
  @override
  State<CropScreen> createState() => _CropScreenState();
}

class _CropScreenState extends State<CropScreen> {
  final key = GlobalKey();
  bool busy = false;

  Future<void> done() async {
    setState(() => busy = true);
    try {
      final b = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final size = b.size.width;
      final img = await b.toImage(pixelRatio: (widget.aspect == 1 ? 512 : 1200) / size);
      final data = await img.toByteData(format: ui.ImageByteFormat.png);
      if (!mounted) return;
      Navigator.pop(context, data!.buffer.asUint8List());
    } catch (_) {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final side = MediaQuery.of(context).size.width - 48;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white, title: const Text('Recadrer ta photo')),
      body: Column(children: [
        const SizedBox(height: 20),
        const Text('Pince pour zoomer, glisse pour déplacer', style: TextStyle(color: Colors.white70)),
        const SizedBox(height: 20),
        Center(
          child: SizedBox(
            width: side,
            height: side / widget.aspect,
            child: Stack(children: [
              RepaintBoundary(
                key: key,
                child: ClipRect(
                  child: InteractiveViewer(
                    minScale: 1,
                    maxScale: 6,
                    boundaryMargin: EdgeInsets.zero,
                    constrained: true,
                    child: SizedBox(width: side, height: side / widget.aspect, child: Image.memory(widget.bytes, fit: BoxFit.cover)),
                  ),
                ),
              ),
              if (widget.aspect == 1) IgnorePointer(child: CustomPaint(size: Size(side, side), painter: _RingPainter())),
            ]),
          ),
        ),
        const Spacer(),
        Padding(
          padding: const EdgeInsets.all(24),
          child: Row(children: [
            Expanded(child: OutlinedButton(style: OutlinedButton.styleFrom(foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 16)), onPressed: () => Navigator.pop(context), child: const Text('Annuler'))),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton(
                style: FilledButton.styleFrom(backgroundColor: kYellow, foregroundColor: kAsphalt, padding: const EdgeInsets.symmetric(vertical: 16)),
                onPressed: busy ? null : done,
                child: busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: kAsphalt)) : const Text('Valider', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ),
          ]),
        ),
      ]),
    );
  }
}

class _RingPainter extends CustomPainter {
  @override
  void paint(Canvas c, Size s) {
    final r = Rect.fromLTWH(0, 0, s.width, s.height);
    final path = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(r)
      ..addOval(r.deflate(2));
    c.drawPath(path, Paint()..color = const Color(0xAA000000));
    c.drawOval(r.deflate(2), Paint()..style = PaintingStyle.stroke..strokeWidth = 2..color = Colors.white);
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}


// Nom + petit symbole ♂ / ♀ (si la personne l'a précisé)
class PName extends StatelessWidget {
  const PName(this.p, {super.key, this.style});
  final Profile p;
  final TextStyle? style;
  @override
  Widget build(BuildContext context) {
    final g = p.genre;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Flexible(child: Text(p.full, style: style, maxLines: 1, overflow: TextOverflow.ellipsis)),
      if (g == 'H') const Padding(padding: EdgeInsets.only(left: 5), child: Icon(Icons.male, size: 18, color: Color(0xFF378ADD))),
      if (g == 'F') const Padding(padding: EdgeInsets.only(left: 5), child: Icon(Icons.female, size: 18, color: Color(0xFFD4537E))),
    ]);
  }
}

class GenreChoice extends StatelessWidget {
  const GenreChoice({super.key, required this.value, required this.onChanged});
  final String? value;
  final void Function(String?) onChanged;
  @override
  Widget build(BuildContext context) {
    return Wrap(spacing: 8, children: [
      ChoiceChip(avatar: const Icon(Icons.male, size: 18, color: Color(0xFF378ADD)), label: const Text('Homme'), selected: value == 'H', onSelected: (_) => onChanged('H')),
      ChoiceChip(avatar: const Icon(Icons.female, size: 18, color: Color(0xFFD4537E)), label: const Text('Femme'), selected: value == 'F', onSelected: (_) => onChanged('F')),
      ChoiceChip(label: const Text('Ne pas préciser'), selected: value == null, onSelected: (_) => onChanged(null)),
    ]);
  }
}


// ---------------------------------------------------------------------------
// Photos dans les discussions
// ---------------------------------------------------------------------------

Future<String?> pickChatPhoto(BuildContext context) async {
  final src = await showModalBottomSheet<ImageSource>(
    context: context,
    builder: (c) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(leading: const Icon(Icons.photo_camera_rounded), title: const Text('Prendre une photo'), onTap: () => Navigator.pop(c, ImageSource.camera)),
        ListTile(leading: const Icon(Icons.photo_library_rounded), title: const Text('Choisir dans mes photos'), onTap: () => Navigator.pop(c, ImageSource.gallery)),
      ]),
    ),
  );
  if (src == null) return null;
  try {
    final x = await ImagePicker().pickImage(source: src, maxWidth: 1280, maxHeight: 1280, imageQuality: 70);
    if (x == null) return null;
    final bytes = await x.readAsBytes();
    final uid = sb.auth.currentUser?.id;
    if (uid == null) return null;
    final path = '$uid/${DateTime.now().millisecondsSinceEpoch}_${alea()}.jpg';
    await sb.storage.from('chat').uploadBinary(path, bytes, fileOptions: const FileOptions(contentType: 'image/jpeg'));
    return '[img]${sb.storage.from('chat').getPublicUrl(path)}';
  } catch (_) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Photo non envoyée.')));
    return null;
  }
}

void showPhoto(BuildContext context, String url) {
  Navigator.push(context, MaterialPageRoute(builder: (_) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white),
    body: Center(child: InteractiveViewer(maxScale: 5, child: Image.network(url))),
  )));
}


// Trois points animés « en train d'écrire »
class TypingDots extends StatefulWidget {
  const TypingDots({super.key});
  @override
  State<TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<TypingDots> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat();
  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: c,
      builder: (_, __) => Row(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 0; i < 3; i++)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Transform.translate(
              offset: Offset(0, -3 * math.sin(((c.value + i / 3) % 1) * math.pi)),
              child: Container(width: 7, height: 7, decoration: const BoxDecoration(color: Color(0xFF8E9197), shape: BoxShape.circle)),
            ),
          ),
      ]),
    );
  }
}


/// Partage du lien d'installation (iPhone ou Android)
Future<void> invite(BuildContext context) async {
  const text = kStore
      ? "🏃 Sorties course à Porcelette et alentours, tous niveaux : inscrivez-vous sur l\u2019appli gratuite Porce\u2019run pour être informés !\n\n🍎 iPhone : $kAppStore\n\n🤖 Android : $kPlayStore"
      : "🏃 Sorties course à Porcelette et alentours, tous niveaux : inscrivez-vous sur l\u2019appli gratuite Porce\u2019run pour être informés !\n\n🍎 iPhone (avec TestFlight) : https://testflight.apple.com/join/SZtgeNuT\n\n🤖 Android (acceptez l\u2019installation si on vous le demande) : https://github.com/raphlermu/porcerun/releases/download/android-latest/porcerun.apk";
  await Clipboard.setData(ClipboardData(text: text));
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Lien copié ✅ Colle-le dans un message (SMS, WhatsApp, Messenger…)')));
  }
  try {
    final box = context.findRenderObject() as RenderBox?;
    await Share.share(text, sharePositionOrigin: box == null ? null : box.localToGlobal(Offset.zero) & box.size);
  } catch (_) {}
}


/// Message de bienvenue (une seule fois) avec invitation à partager
Future<void> askInviteOnce(BuildContext context) async {
  final p = await SharedPreferences.getInstance();
  if (p.getBool('welcomeShown') == true) return;
  await p.setBool('welcomeShown', true);
  if (!context.mounted) return;
  final h = DateTime.now().hour;
  final hello = h >= 18 || h < 5 ? 'Bonsoir' : 'Bonjour';
  final name = me?.prenom ?? '';
  final yes = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text('$hello${name.isEmpty ? '' : ' $name'} 👋'),
      content: const Text('Merci d\u2019avoir téléchargé Porce\u2019run, bienvenue dans la bande !\n\n'
          'L\u2019appli est toute neuve : le temps de son lancement, il faudra sans doute quelques semaines avant qu\u2019il y ait du monde à chaque sortie.\n\n'
          'Pour aller plus vite, n\u2019hésite pas à la partager à tes amis coureurs. Plus on est nombreux, plus c\u2019est motivant ! 🏃\n\n'
          'Tu retrouves le partage dans Profil › Inviter des amis.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Plus tard')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Partager')),
      ],
    ),
  );
  if (yes == true && context.mounted) await invite(context);
}


/// Fiche d'un membre
class MemberPage extends StatefulWidget {
  const MemberPage({super.key, required this.p});
  final Profile p;
  @override
  State<MemberPage> createState() => _MemberPageState();
}

class _MemberPageState extends State<MemberPage> {
  int? sorties;
  double? km;
  List<Map<String, dynamic>> acts = [];

  @override
  void initState() {
    super.initState();
    sb.from('activities').select().eq('user_id', widget.p.id).order('created_at', ascending: false).limit(200).then((rows) {
      if (!mounted) return;
      final l = [for (final r in dedupeActs(rows)) if (r['sport'] != 'marche') r];
      setState(() {
        acts = l;
        sorties = l.length;
        km = l.fold<double>(0, (a, r) => a + ((r['km'] as num?)?.toDouble() ?? 0));
      });
    }).catchError((_) {});
  }

  Widget line(IconData i, String t) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(children: [Icon(i, size: 20, color: kYellow), const SizedBox(width: 12), Expanded(child: Text(t, style: const TextStyle(fontSize: 16)))]),
      );

  @override
  Widget build(BuildContext context) {
    final p = widget.p;
    final admin = me?.admin ?? false;
    return Scaffold(
      appBar: AppBar(actions: [MenuMembre(userId: p.id, genre: 'membre', onChange: () => setState(() {}))]),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 30), children: [
        Center(child: Avatar(p, size: 110)),
        const SizedBox(height: 12),
        Center(child: PName(p, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800))),
        const SizedBox(height: 4),
        Center(child: Text(p.seenText, style: TextStyle(color: p.online ? const Color(0xFF1E9E5A) : kMuted, fontWeight: FontWeight.w600))),
        const SizedBox(height: 18),
        if (sorties != null && sorties! > 0)
          Glass(
            child: Row(children: [
              Expanded(child: Column(children: [Text('$sorties', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)), const Text('sorties', style: TextStyle(color: kMuted))])),
              Expanded(child: Column(children: [Text(km1(km ?? 0), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)), const Text('km au total', style: TextStyle(color: kMuted))])),
            ]),
          ),
        const SizedBox(height: 14),
        Glass(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            line(Icons.speed, 'Niveau : ${p.niveau}'),
            if (p.age > 0) line(Icons.cake_outlined, '${p.age} ans'),
            if ((p.ville ?? '').isNotEmpty) line(Icons.place_outlined, p.ville!),
            if ((p.club ?? '').isNotEmpty) line(Icons.groups_outlined, p.club!),
            if ((p.bio ?? '').isNotEmpty) line(Icons.format_quote, p.bio!),
            if (admin && p.platform != null) line(p.platform == 'ios' ? Icons.apple : Icons.android, p.platform == 'ios' ? 'iPhone' : 'Android'),
          ]),
        ),
        const SizedBox(height: 18),
        if (acts.isNotEmpty) ...[
          const SizedBox(height: 18),
          Text('Sorties de ${p.prenom}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          for (final a in acts.where((r) => r['private'] != true || r['user_id'] == me?.id).take(30)) Padding(padding: const EdgeInsets.only(bottom: 12), child: ActivityCard(a: a)),
        ],
        const SizedBox(height: 8),
        if (p.id != me?.id)
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: kYellow, padding: const EdgeInsets.symmetric(vertical: 14)),
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ChatScreen(who: p))),
          icon: const Icon(Icons.chat_bubble_outline),
          label: Text('Envoyer un message à ${p.prenom}', style: const TextStyle(fontWeight: FontWeight.w700)),
        ),
      ]),
    );
  }
}
