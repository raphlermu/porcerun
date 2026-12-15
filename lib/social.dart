import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'data.dart';
import 'main.dart';

const kAvatarColors = [kYellow, Color(0xFF6BA5D6), Color(0xFF8FBF7F), Color(0xFFE08A6B), Color(0xFFB59AD6)];

class Profile {
  Profile({required this.id, required this.prenom, required this.nom, required this.age, required this.niveau, this.color = kYellow, this.admin = false, this.telephone, this.ville, this.club, this.bio, this.photo});
  final String id;
  final bool admin;
  String? telephone, ville, club, bio, photo;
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
    );
  }
}

// Profil de l'utilisateur connecté
Profile? me;
// Les autres coureurs
final List<Profile> crew = [];

class ChatMsg {
  ChatMsg(this.text, this.mine);
  final String text;
  final bool mine;
}

class Avatar extends StatelessWidget {
  const Avatar(this.p, {super.key, this.size = 44});
  final Profile p;
  final double size;
  @override
  Widget build(BuildContext context) {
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
  int colorIdx = 0;
  bool login = false;
  bool busy = false;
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
    if (!mail.contains('@') || pass.text.length < 6) {
      setState(() => error = 'Entre un e-mail valide et un mot de passe de 6 caractères minimum.');
      return;
    }
    final a = int.tryParse(age.text.trim());
    if (!login && (prenom.text.trim().isEmpty || nom.text.trim().isEmpty || (age.text.trim().isNotEmpty && (a == null || a < 10 || a > 99)))) {
      setState(() => error = 'Vérifie ton prénom et ton nom (l\u2019âge est facultatif).');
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
        final row = <String, dynamic>{'id': u.id, 'prenom': prenom.text.trim(), 'nom': nom.text.trim(), 'age': a, 'niveau': niveau, 'avatar_color': '$colorIdx'};
        if (tel.text.trim().isNotEmpty) row['telephone'] = tel.text.trim();
        if (ville.text.trim().isNotEmpty) row['ville'] = ville.text.trim();
        await sb.from('profiles').insert(row);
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
          Text(login ? 'Content de te revoir !' : 'Crée ton profil pour t’inscrire aux courses du village.', style: const TextStyle(color: kMuted)),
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
          TextField(controller: pass, obscureText: true, decoration: deco('Mot de passe (6 caractères minimum)')),
          if (!login) ...[
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: TextField(controller: prenom, textCapitalization: TextCapitalization.words, decoration: deco('Prénom'), onChanged: (_) => setState(() {}))),
              const SizedBox(width: 10),
              Expanded(child: TextField(controller: nom, textCapitalization: TextCapitalization.words, decoration: deco('Nom'), onChanged: (_) => setState(() {}))),
            ]),
            const SizedBox(height: 10),
            TextField(controller: age, keyboardType: TextInputType.number, decoration: deco('Âge (facultatif)')),
            const SizedBox(height: 10),
            TextField(controller: tel, keyboardType: TextInputType.phone, decoration: deco('Téléphone (facultatif)')),
            const SizedBox(height: 10),
            TextField(controller: ville, textCapitalization: TextCapitalization.words, decoration: deco('Ville ou quartier (facultatif)')),
            const SizedBox(height: 16),
            const Text('Ton niveau', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Wrap(spacing: 8, children: [
              for (final n in const ['Tranquille', 'Régulier', 'Rapide'])
                ChoiceChip(label: Text(n), selected: niveau == n, selectedColor: kYellow, onSelected: (_) => setState(() => niveau = n)),
            ]),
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

class MessagesPage extends StatefulWidget {
  const MessagesPage({super.key, required this.onReset});
  final VoidCallback onReset;
  @override
  State<MessagesPage> createState() => _MessagesPageState();
}

class _MessagesPageState extends State<MessagesPage> {
  String q = '';

  @override
  Widget build(BuildContext context) {
    return ListView(padding: const EdgeInsets.all(20), children: [
      Container(width: 48, height: 6, decoration: BoxDecoration(color: kYellow, borderRadius: BorderRadius.circular(3))),
      const SizedBox(height: 12),
      const Text('Messages', style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800)),
      const Text('Écris en privé aux autres coureurs', style: TextStyle(color: kMuted)),
      const SizedBox(height: 14),
      const SizedBox(height: 14),
      TextField(
        onChanged: (v) => setState(() => q = v.trim().toLowerCase()),
        decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: 'Rechercher un coureur', border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none)),
      ),
      const SizedBox(height: 10),
      if (crew.isEmpty) const Padding(padding: EdgeInsets.only(top: 30), child: Center(child: Text('Aucun autre coureur inscrit pour le moment.', style: TextStyle(color: kMuted)))),
      for (final c in crew.where((c) => q.isEmpty || c.full.toLowerCase().contains(q)))
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Glass(
          padding: EdgeInsets.zero,
          child: ListTile(
            leading: Avatar(c),
            title: Text(c.full, style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(c.niveau),
            trailing: const Icon(Icons.chat_bubble_outline),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ChatScreen(who: c))),
          ),
        ),
        ),
    ]);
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
  Timer? poll;
  List<ChatMsg> msgs = [];

  @override
  void initState() {
    super.initState();
    load();
    poll = Timer.periodic(const Duration(seconds: 3), (_) => load());
  }

  Future<void> load() async {
    final mine = me?.id;
    if (mine == null) return;
    final other = widget.who.id;
    try {
      final rows = await sb.from('messages').select().or('and(from_id.eq.$mine,to_id.eq.$other),and(from_id.eq.$other,to_id.eq.$mine)').order('created_at');
      final list = <ChatMsg>[];
      for (final r in rows) {
        list.add(ChatMsg(r['body'] as String, r['from_id'] == mine));
      }
      if (mounted) setState(() => msgs = list);
    } catch (_) {}
  }

  Future<void> send() async {
    final t = ctrl.text.trim();
    if (t.isEmpty) return;
    ctrl.clear();
    setState(() => msgs = [...msgs, ChatMsg(t, true)]);
    try {
      await sb.from('messages').insert({'to_id': widget.who.id, 'body': t});
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Message non envoyé.')));
    }
  }

  @override
  void dispose() {
    poll?.cancel();
    ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: GestureDetector(onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => PersonPage(p: widget.who))), child: Row(children: [Avatar(widget.who, size: 34), const SizedBox(width: 10), Text(widget.who.prenom, style: const TextStyle(fontWeight: FontWeight.w700))]))),
      body: Column(children: [
        Expanded(
          child: msgs.isEmpty
              ? const Center(child: Text('Dis bonjour 👋', style: TextStyle(color: kMuted)))
              : ListView(padding: const EdgeInsets.all(16), children: [
                  for (final m in msgs)
                    Align(
                      alignment: m.mine ? Alignment.centerRight : Alignment.centerLeft,
                      child: Container(
                        margin: const EdgeInsets.symmetric(vertical: 3),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * .75),
                        decoration: BoxDecoration(color: m.mine ? kYellow : cardColor(context), borderRadius: BorderRadius.circular(18), boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 8, offset: Offset(0, 3))]),
                        child: Text(m.text, style: TextStyle(color: m.mine ? kAsphalt : null)),
                      ),
                    ),
                ]),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
            child: Row(children: [
              Expanded(child: TextField(controller: ctrl, onSubmitted: (_) => send(), decoration: InputDecoration(hintText: 'Message privé…', border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none)))),
              const SizedBox(width: 8),
              IconButton.filled(style: IconButton.styleFrom(backgroundColor: kYellow, foregroundColor: kAsphalt), onPressed: send, icon: const Icon(Icons.send)),
            ]),
          ),
        ),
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
      Text(v, style: const TextStyle(color: kYellow, fontSize: 20, fontWeight: FontWeight.w800)),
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
  int colorIdx = math.max(0, kAvatarColors.indexOf(me?.color ?? kYellow));
  bool saving = false;
  bool uploading = false;
  String? photo = me?.photo;
  String? msg;

  Future<void> pickPhoto(ImageSource src) async {
    try {
      final x = await ImagePicker().pickImage(source: src, maxWidth: 600, maxHeight: 600, imageQuality: 82);
      if (x == null) return;
      setState(() => uploading = true);
      final bytes = await x.readAsBytes();
      final path = '${me!.id}/${DateTime.now().millisecondsSinceEpoch}.jpg';
      await sb.storage.from('avatars').uploadBinary(path, bytes, fileOptions: const FileOptions(contentType: 'image/jpeg', upsert: true));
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

  @override
  void dispose() {
    for (final c in [prenom, nom, age, tel, ville, club, bio]) {
      c.dispose();
    }
    super.dispose();
  }

  String? opt(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();

  Future<void> save() async {
    final a = int.tryParse(age.text.trim());
    if (prenom.text.trim().isEmpty || nom.text.trim().isEmpty || (age.text.trim().isNotEmpty && (a == null || a < 10 || a > 99))) {
      setState(() => msg = 'Vérifie ton prénom, ton nom et ton âge.');
      return;
    }
    setState(() {
      saving = true;
      msg = null;
    });
    try {
      await sb.from('profiles').update({
        'prenom': prenom.text.trim(),
        'nom': nom.text.trim(),
        'age': a,
        'niveau': niveau,
        'avatar_color': '$colorIdx',
        'telephone': opt(tel),
        'ville': opt(ville),
        'club': opt(club),
        'bio': opt(bio),
      }).eq('id', me!.id);
      await loadAll();
      msg = 'Profil enregistré';
    } catch (e) {
      msg = 'Erreur : $e';
    }
    if (mounted) setState(() => saving = false);
  }

  InputDecoration deco(String l) => InputDecoration(labelText: l, border: UnderlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none), contentPadding: const EdgeInsets.fromLTRB(16, 14, 16, 12));

  @override
  Widget build(BuildContext context) {
    final p = me;
    if (p == null) return const SizedBox();
    final preview = Profile(id: '', prenom: prenom.text.isEmpty ? '?' : prenom.text, nom: nom.text, age: 0, niveau: niveau, color: kAvatarColors[colorIdx], photo: photo);
    return ListView(padding: const EdgeInsets.all(20), children: [
      Container(width: 48, height: 6, decoration: BoxDecoration(color: kYellow, borderRadius: BorderRadius.circular(3))),
      const SizedBox(height: 12),
      const Text('Mon profil', style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800)),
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
      const SizedBox(height: 6),
      const Center(child: Text('Touche ta pastille pour ajouter une photo', style: TextStyle(fontSize: 12, color: kMuted))),
      const SizedBox(height: 16),
      const StatsCard(),
      const SizedBox(height: 18),
      Row(children: [
        Expanded(child: TextField(controller: prenom, textCapitalization: TextCapitalization.words, decoration: deco('Prénom'), onChanged: (_) => setState(() {}))),
        const SizedBox(width: 10),
        Expanded(child: TextField(controller: nom, textCapitalization: TextCapitalization.words, decoration: deco('Nom'), onChanged: (_) => setState(() {}))),
      ]),
      const SizedBox(height: 10),
      TextField(controller: age, keyboardType: TextInputType.number, decoration: deco('Âge (facultatif)')),
      const SizedBox(height: 14),
      const Text('Niveau', style: TextStyle(fontWeight: FontWeight.w700)),
      const SizedBox(height: 6),
      Wrap(spacing: 8, children: [
        for (final n in const ['Tranquille', 'Régulier', 'Rapide'])
          ChoiceChip(label: Text(n), selected: niveau == n, selectedColor: kYellow, onSelected: (_) => setState(() => niveau = n)),
      ]),
      const SizedBox(height: 16),
      const Text('Pour te contacter (facultatif)', style: TextStyle(fontWeight: FontWeight.w700)),
      const Text('Visible par les autres coureurs inscrits.', style: TextStyle(fontSize: 12, color: kMuted)),
      const SizedBox(height: 8),
      TextField(controller: tel, keyboardType: TextInputType.phone, decoration: deco('Téléphone')),
      const SizedBox(height: 10),
      TextField(controller: ville, textCapitalization: TextCapitalization.words, decoration: deco('Ville ou quartier')),
      const SizedBox(height: 10),
      TextField(controller: club, decoration: deco('Club ou groupe de course')),
      const SizedBox(height: 10),
      TextField(controller: bio, maxLines: 3, decoration: deco('Présentation')),
      if (msg != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(msg!, style: TextStyle(color: msg == 'Profil enregistré' || msg == 'Photo enregistrée' ? Colors.green.shade700 : kOrange))),
      const SizedBox(height: 18),
      FilledButton(
        style: FilledButton.styleFrom(backgroundColor: kYellow, foregroundColor: const Color(0xFF1B1B1B), padding: const EdgeInsets.symmetric(vertical: 16), elevation: 6, shadowColor: const Color(0x66F5C518), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
        onPressed: saving ? null : save,
        child: saving ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Enregistrer', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
      ),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        style: OutlinedButton.styleFrom(foregroundColor: kOrange, side: const BorderSide(color: kOrange), padding: const EdgeInsets.symmetric(vertical: 14), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
        onPressed: () async {
          await sb.auth.signOut();
          me = null;
          widget.onReset();
        },
        icon: const Icon(Icons.logout),
        label: const Text('Me déconnecter'),
      ),
    ]);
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
        Center(child: Text(p.full, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800))),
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

  @override
  void initState() {
    super.initState();
    myStats().then((v) {
      if (mounted) setState(() {
        st = v;
        loading = false;
      });
    }).catchError((_) {
      if (mounted) setState(() => loading = false);
    });
  }

  Widget cell(String v, String l) => Expanded(
        child: Column(children: [
          Text(v, style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)),
          Text(l, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white60, fontSize: 11)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final x = st;
    final has = x != null && x.count > 0;
    String endurance = '—';
    if (has) {
      endurance = x.longestKm >= 15 ? 'Excellente' : x.longestKm >= 10 ? 'Très bonne' : x.longestKm >= 6 ? 'Bonne' : x.longestKm >= 3 ? 'En progrès' : 'Débutant';
    }
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF3A3E46), Color(0xFF1C1E22)]),
        borderRadius: BorderRadius.circular(24),
        boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 20, offset: Offset(0, 10))],
      ),
      child: loading
          ? const Center(child: Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator(color: kYellow)))
          : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('MES STATISTIQUES', style: TextStyle(color: kYellow, fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 1.2)),
              const SizedBox(height: 10),
              if (!has)
                const Text('Fais ta première sortie avec « Courir seul » ou une course du village : tes statistiques se calculeront automatiquement.', style: TextStyle(color: Colors.white70))
              else ...[
                Row(children: [cell('${x.count}', 'sorties'), cell(km1(x.totalKm), 'km au total'), cell(fmtTime(x.totalSec), 'temps total')]),
                const SizedBox(height: 14),
                Row(children: [
                  cell(x.recentPace > 0 ? fmtPace(x.recentPace) : '—', 'allure moyenne\n(5 dernières)'),
                  cell(x.bestPace > 0 ? fmtPace(x.bestPace) : '—', 'meilleure\nallure /km'),
                  cell(km1(x.weekKm), 'km cette\nsemaine'),
                ]),
                const SizedBox(height: 14),
                Row(children: [
                  cell(km1(x.longestKm), 'plus longue\nsortie (km)'),
                  cell(endurance, 'endurance'),
                  cell(x.recentPace > 0 ? levelFromPace(x.recentPace) : '—', 'niveau calculé'),
                ]),
              ],
            ]),
    );
  }
}
