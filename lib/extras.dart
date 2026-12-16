import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'data.dart';
import 'main.dart';
import 'social.dart' show me;

// ---------------------------------------------------------------------------
// Bons plans running (fichier mis à jour 3 fois par jour par le robot GitHub)
// ---------------------------------------------------------------------------

class Deal {
  const Deal(this.title, this.url, this.image, this.merchant, this.price, this.date, [this.old]);
  final String title, url;
  final String? image, merchant, price, old;
  final DateTime? date;
}

List<Deal>? _dealsCache;

Future<List<Deal>> fetchDeals() async {
  if (_dealsCache != null) return _dealsCache!;
  try {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    final req = await client.getUrl(Uri.parse('https://github.com/raphlermu/porcerun/releases/download/android-latest/deals.json'));
    final res = await req.close().timeout(const Duration(seconds: 12));
    final j = jsonDecode(await res.transform(utf8.decoder).join()) as Map<String, dynamic>;
    client.close();
    _dealsCache = [
      for (final d in (j['deals'] as List? ?? []))
        Deal('${d['title']}', '${d['url']}', d['image'] as String?, d['merchant'] as String?, d['price'] as String?, DateTime.tryParse('${d['date']}')?.toLocal(), d['old'] as String?),
    ];
    return _dealsCache!;
  } catch (_) {
    return [];
  }
}

String ago(DateTime? d) {
  if (d == null) return '';
  final m = DateTime.now().difference(d).inMinutes;
  if (m < 60) return 'il y a ${m < 1 ? 1 : m} min';
  if (m < 1440) return 'il y a ${m ~/ 60} h';
  final j = m ~/ 1440;
  return j == 1 ? 'hier' : 'il y a $j j';
}

Widget netImg(String? url, {double? w, double? h, BoxFit fit = BoxFit.cover, IconData fallback = Icons.local_offer}) {
  final ph = Container(width: w, height: h, color: const Color(0x22888888), alignment: Alignment.center, child: Icon(fallback, color: kMuted, size: 30));
  if (url == null || url.isEmpty) return ph;
  return Image.network(url, width: w, height: h, fit: fit, errorBuilder: (_, __, ___) => ph, loadingBuilder: (c, child, p) => p == null ? child : ph);
}

class DealsStrip extends StatefulWidget {
  const DealsStrip({super.key});
  @override
  State<DealsStrip> createState() => _DealsStripState();
}

class _DealsStripState extends State<DealsStrip> {
  List<Deal>? deals;
  @override
  void initState() {
    super.initState();
    fetchDeals().then((v) {
      if (mounted) setState(() => deals = v);
    });
  }

  @override
  Widget build(BuildContext context) {
    final d = deals;
    if (d == null || d.isEmpty) return const SizedBox();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SizedBox(height: 18),
      Row(children: [
        const Expanded(child: SectionTitle('Bons plans running', Icons.local_offer_outlined)),
        TextButton(onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => DealsPage(deals: d))), child: const Text('Voir tout', style: TextStyle(color: kYellow, fontWeight: FontWeight.w700))),
      ]),
      const SizedBox(height: 6),
      SizedBox(
        height: 228,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: d.length > 12 ? 12 : d.length,
          separatorBuilder: (_, __) => const SizedBox(width: 10),
          itemBuilder: (_, i) => DealCard(deal: d[i]),
        ),
      ),
    ]);
  }
}

class DealCard extends StatelessWidget {
  const DealCard({super.key, required this.deal, this.wide = false});
  final Deal deal;
  final bool wide;
  @override
  Widget build(BuildContext context) {
    return Bounce(
      onTap: () {},
      child: GestureDetector(
        onTap: () => launchUrl(Uri.parse(deal.url), mode: LaunchMode.externalApplication),
        child: SizedBox(
          width: wide ? double.infinity : 158,
          child: Glass(
            padding: EdgeInsets.zero,
            radius: 18,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              ClipRRect(
                borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
                child: Container(color: Colors.white, child: netImg(deal.image, w: wide ? double.infinity : 158, h: wide ? 170 : 112, fit: BoxFit.contain)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(deal.title, maxLines: wide ? 3 : 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, height: 1.25)),
                  const SizedBox(height: 6),
                  Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 6, children: [
                    if (deal.old != null) Text(deal.old!, style: const TextStyle(color: kMuted, fontSize: 12.5, decoration: TextDecoration.lineThrough)),
                    if (deal.price != null) Text(deal.price!, style: const TextStyle(color: kYellow, fontWeight: FontWeight.w800, fontSize: 15)),
                    if (dealPct(deal) != null)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(color: const Color(0xFFD94B3B), borderRadius: BorderRadius.circular(8)),
                        child: Text('-${dealPct(deal)} %', style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800)),
                      ),
                  ]),
                  Text([if (deal.merchant != null) deal.merchant!, ago(deal.date)].where((e) => e.isNotEmpty).join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: kMuted)),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

class DealsPage extends StatelessWidget {
  const DealsPage({super.key, required this.deals});
  final List<Deal> deals;
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Bons plans running', style: TextStyle(fontWeight: FontWeight.w700))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        for (final d in deals) Padding(padding: const EdgeInsets.only(bottom: 12), child: DealCard(deal: d, wide: true)),
        const Text('Offres repérées sur Dealabs. Prix et disponibilité à vérifier sur le site du marchand.', style: TextStyle(fontSize: 12, color: kMuted)),
      ]),
    );
  }
}

// ---------------------------------------------------------------------------
// Courses officielles à la une (lien + image officielle + nom + date)
// ---------------------------------------------------------------------------

class OfficialRace {
  const OfficialRace(this.id, this.url, this.titre, this.date, this.image, this.addedBy);
  final int id;
  final String url, titre;
  final DateTime date;
  final String? image, addedBy;
}

Future<List<OfficialRace>> fetchOfficial() async {
  try {
    final today = DateTime.now();
    final d = '${today.year}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}';
    final rows = await sb.from('official_races').select().gte('date_course', d).order('date_course', ascending: true);
    return [for (final r in rows) OfficialRace((r['id'] as num).toInt(), '${r['url']}', '${r['titre']}', DateTime.parse('${r['date_course']}'), r['image_url'] as String?, r['added_by'] as String?)];
  } catch (_) {
    return [];
  }
}

// Aperçu d'une page (image et titre prévus pour le partage)
Future<(String?, String?)> linkPreview(String url) async {
  try {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    final req = await client.getUrl(Uri.parse(url));
    req.headers.set('User-Agent', 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1');
    final res = await req.close().timeout(const Duration(seconds: 12));
    final html = await res.transform(const Utf8Decoder(allowMalformed: true)).join();
    client.close();
    String? meta(String p) {
      final a = RegExp("<meta[^>]+(?:property|name)=[\"']$p[\"'][^>]+content=[\"']([^\"']+)", caseSensitive: false).firstMatch(html);
      final b = RegExp("<meta[^>]+content=[\"']([^\"']+)[\"'][^>]+(?:property|name)=[\"']$p[\"']", caseSensitive: false).firstMatch(html);
      return (a ?? b)?.group(1);
    }

    var title = meta('og:title') ?? RegExp(r'<title>([^<]+)</title>', caseSensitive: false).firstMatch(html)?.group(1);
    title = title?.replaceAll('&amp;', '&').replaceAll('&#39;', '’').replaceAll('&quot;', '"').trim();
    var img = meta('og:image') ?? meta('twitter:image');
    if (img != null && img.startsWith('/')) img = Uri.parse(url).resolve(img).toString();
    return (title, img);
  } catch (_) {
    return (null, null);
  }
}

const _mois = ['janv.', 'févr.', 'mars', 'avr.', 'mai', 'juin', 'juil.', 'août', 'sept.', 'oct.', 'nov.', 'déc.'];
const _jours = ['Lun.', 'Mar.', 'Mer.', 'Jeu.', 'Ven.', 'Sam.', 'Dim.'];
String niceDate(DateTime d) => '${_jours[d.weekday - 1]} ${d.day} ${_mois[d.month - 1]} ${d.year}';

class OfficialSection extends StatefulWidget {
  const OfficialSection({super.key});
  @override
  State<OfficialSection> createState() => _OfficialSectionState();
}

class _OfficialSectionState extends State<OfficialSection> {
  List<OfficialRace> list = [];
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final v = await fetchOfficial();
    if (mounted) setState(() => list = v);
  }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SizedBox(height: 18),
      Row(children: [
        const Expanded(child: SectionTitle('Courses officielles', Icons.emoji_events_outlined)),
        IconButton(
          tooltip: 'Ajouter une course officielle',
          onPressed: () async {
            final ok = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => const AddOfficialPage()));
            if (ok == true) load();
          },
          icon: const Icon(Icons.add_circle, color: kYellow, size: 28),
        ),
      ]),
      const SizedBox(height: 6),
      for (final r in list) Padding(padding: const EdgeInsets.only(bottom: 12), child: OfficialCard(race: r, onRemoved: load)),
      if (list.isEmpty)
        const Padding(
          padding: EdgeInsets.only(bottom: 10),
          child: Text('Touche ⊕ pour mettre une course officielle à la une (colle simplement son lien).', style: TextStyle(color: kMuted)),
        ),
    ]);
  }
}

class OfficialCard extends StatelessWidget {
  const OfficialCard({super.key, required this.race, required this.onRemoved});
  final OfficialRace race;
  final VoidCallback onRemoved;
  @override
  Widget build(BuildContext context) {
    final days = DateTime(race.date.year, race.date.month, race.date.day).difference(DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day)).inDays;
    return Bounce(
      onTap: () {},
      child: GestureDetector(
        onTap: () => launchUrl(Uri.parse(race.url), mode: LaunchMode.externalApplication),
        onLongPress: race.addedBy == me?.id
            ? () async {
                final yes = await showDialog<bool>(
                  context: context,
                  builder: (c) => AlertDialog(title: const Text('Retirer cette course de la une ?'), actions: [
                    TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')),
                    FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Retirer')),
                  ]),
                );
                if (yes == true) {
                  try {
                    await sb.from('official_races').delete().eq('id', race.id);
                  } catch (_) {}
                  onRemoved();
                }
              }
            : null,
        child: Container(
          height: 190,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(22), boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 18, offset: Offset(0, 8))]),
          child: Stack(fit: StackFit.expand, children: [
            netImg(race.image, fallback: Icons.emoji_events),
            const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x10000000), Color(0xD9000000)]))),
            Positioned(
              left: 14,
              top: 12,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(color: kYellow, borderRadius: BorderRadius.circular(20)),
                child: Text(days == 0 ? 'Aujourd’hui' : days == 1 ? 'Demain' : 'Dans $days jours', style: const TextStyle(color: kAsphalt, fontWeight: FontWeight.w800, fontSize: 12)),
              ),
            ),
            Positioned(
              left: 14,
              right: 14,
              bottom: 12,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(race.titre, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w800, height: 1.15)),
                const SizedBox(height: 4),
                Row(children: [
                  const Icon(Icons.event, size: 15, color: kYellow),
                  const SizedBox(width: 5),
                  Text(niceDate(race.date), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                  const Spacer(),
                  const Icon(Icons.open_in_new, size: 16, color: Colors.white70),
                ]),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class AddOfficialPage extends StatefulWidget {
  const AddOfficialPage({super.key});
  @override
  State<AddOfficialPage> createState() => _AddOfficialPageState();
}

class _AddOfficialPageState extends State<AddOfficialPage> {
  final url = TextEditingController();
  final titre = TextEditingController();
  DateTime? date;
  String? image;
  bool loading = false;
  bool saving = false;
  String? error;

  Future<void> preview() async {
    final u = url.text.trim();
    if (!u.startsWith('http')) {
      setState(() => error = 'Colle un lien qui commence par https://');
      return;
    }
    setState(() {
      loading = true;
      error = null;
    });
    final (t, img) = await linkPreview(u);
    if (!mounted) return;
    setState(() {
      loading = false;
      if (t != null && titre.text.isEmpty) titre.text = t;
      image = img;
      if (t == null && img == null) error = 'Aperçu introuvable : écris le nom de la course toi-même.';
    });
  }

  Future<void> save() async {
    if (!url.text.trim().startsWith('http') || titre.text.trim().isEmpty || date == null) {
      setState(() => error = 'Il faut le lien, le nom et la date de la course.');
      return;
    }
    setState(() => saving = true);
    try {
      final d = date!;
      await sb.from('official_races').insert({
        'url': url.text.trim(),
        'titre': titre.text.trim(),
        'date_course': '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}',
        'image_url': image,
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() {
        saving = false;
        error = 'Enregistrement impossible : $e';
      });
    }
  }

  @override
  void dispose() {
    url.dispose();
    titre.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Course officielle', style: TextStyle(fontWeight: FontWeight.w700))),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        const Text('Colle le lien de la page de la course (Miles Republic, site de l’organisateur, Facebook…).', style: TextStyle(color: kMuted)),
        const SizedBox(height: 12),
        TextField(
          controller: url,
          keyboardType: TextInputType.url,
          autocorrect: false,
          onSubmitted: (_) => preview(),
          decoration: InputDecoration(
            labelText: 'Lien de la course',
            prefixIcon: const Icon(Icons.link),
            suffixIcon: IconButton(icon: const Icon(Icons.download), tooltip: 'Récupérer l’aperçu', onPressed: preview),
            border: UnderlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
          ),
        ),
        if (loading) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator(color: kYellow))),
        if (image != null) ...[
          const SizedBox(height: 12),
          ClipRRect(borderRadius: BorderRadius.circular(18), child: netImg(image, h: 180, w: double.infinity)),
        ],
        const SizedBox(height: 12),
        TextField(controller: titre, textCapitalization: TextCapitalization.sentences, decoration: InputDecoration(labelText: 'Nom de la course', prefixIcon: const Icon(Icons.emoji_events_outlined), border: UnderlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none))),
        const SizedBox(height: 12),
        Glass(
          padding: EdgeInsets.zero,
          child: ListTile(
            tileColor: Colors.transparent,
            leading: const Icon(Icons.event, color: kOrange),
            title: Text(date == null ? 'Choisir la date de la course' : niceDate(date!), style: const TextStyle(fontWeight: FontWeight.w700)),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              final d = await pickDate(context, date ?? DateTime.now().add(const Duration(days: 14)));
              if (d != null) setState(() => date = d);
            },
          ),
        ),
        if (error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(error!, style: const TextStyle(color: kOrange))),
        const SizedBox(height: 20),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: kYellow, foregroundColor: const Color(0xFF1B1B1B), padding: const EdgeInsets.symmetric(vertical: 16), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
          onPressed: saving ? null : save,
          child: const Text('Mettre à la une', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        ),
        const SizedBox(height: 8),
        const Text('Elle disparaîtra automatiquement après la date. Appui long sur la carte pour la retirer.', style: TextStyle(fontSize: 12, color: kMuted)),
      ]),
    );
  }
}


int? dealPct(Deal d) {
  double? n(String? s) => s == null ? null : double.tryParse(s.replaceAll(RegExp(r'[^0-9,.]'), '').replaceAll(',', '.'));
  final a = n(d.old), b = n(d.price);
  if (a == null || b == null || a <= b || a == 0) return null;
  return ((1 - b / a) * 100).round();
}
