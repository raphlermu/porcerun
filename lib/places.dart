import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'weather.dart' show wLat, wLon;

// Champ d'adresse avec suggestions (comme un GPS), via Photon / OpenStreetMap
class PlaceField extends StatefulWidget {
  const PlaceField({super.key, required this.controller, required this.label});
  final TextEditingController controller;
  final String label;
  @override
  State<PlaceField> createState() => _PlaceFieldState();
}

class _PlaceFieldState extends State<PlaceField> {
  Timer? deb;
  List<String> sugg = [];
  int req = 0;

  void changed(String v) {
    deb?.cancel();
    if (v.trim().length < 3) {
      setState(() => sugg = []);
      return;
    }
    deb = Timer(const Duration(milliseconds: 350), () => search(v.trim()));
  }

  Future<void> search(String q) async {
    final my = ++req;
    try {
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
      final uri = Uri.https('photon.komoot.io', '/api/', {'q': q, 'lat': '$wLat', 'lon': '$wLon', 'limit': '6', 'lang': 'fr'});
      final r = await client.getUrl(uri);
      r.headers.set('User-Agent', 'Porcerun/1.0 (fr.raphael.runapp)');
      final res = await r.close().timeout(const Duration(seconds: 8));
      final j = jsonDecode(await res.transform(utf8.decoder).join()) as Map<String, dynamic>;
      client.close();
      final out = <String>[];
      for (final f in (j['features'] as List? ?? [])) {
        final p = (f as Map<String, dynamic>)['properties'] as Map<String, dynamic>? ?? {};
        final parts = <String>[];
        final name = p['name'] as String?;
        final street = p['street'] as String?;
        final hn = p['housenumber'] as String?;
        final city = (p['city'] ?? p['town'] ?? p['village'] ?? p['locality']) as String?;
        if (name != null) parts.add(name);
        if (street != null && street != name) parts.add(hn != null ? '$hn $street' : street);
        if (city != null && city != name) parts.add(city);
        final s = parts.join(', ');
        if (s.isNotEmpty && !out.contains(s)) out.add(s);
      }
      if (mounted && my == req) setState(() => sugg = out);
    } catch (_) {}
  }

  @override
  void dispose() {
    deb?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(
        controller: widget.controller,
        onChanged: changed,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(
          prefixIcon: const Icon(Icons.place_outlined, color: Color(0xFFB8400F)),
          labelText: widget.label,
          border: UnderlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
          contentPadding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
        ),
      ),
      if (sugg.isNotEmpty)
        Container(
          margin: const EdgeInsets.only(top: 4),
          decoration: BoxDecoration(color: dark ? const Color(0xFF26292F) : Colors.white, borderRadius: BorderRadius.circular(14), boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 12, offset: Offset(0, 4))]),
          child: Column(children: [
            for (final s in sugg)
              ListTile(
                dense: true,
                tileColor: Colors.transparent,
                leading: const Icon(Icons.location_on_outlined, size: 20),
                title: Text(s, maxLines: 2, overflow: TextOverflow.ellipsis),
                onTap: () {
                  widget.controller.text = s;
                  widget.controller.selection = TextSelection.collapsed(offset: s.length);
                  FocusScope.of(context).unfocus();
                  setState(() => sugg = []);
                },
              ),
            const Padding(padding: EdgeInsets.only(bottom: 6), child: Text('Adresses © OpenStreetMap', style: TextStyle(fontSize: 10, color: Color(0xFF8E9197)))),
          ]),
        ),
    ]);
  }
}


// Coordonnées d'une adresse (lieu de rendez-vous), null si introuvable
Future<(double, double)?> geocodePlace(String q) async {
  if (q.trim().isEmpty) return null;
  try {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    final r = await client.getUrl(Uri.https('photon.komoot.io', '/api/', {'q': q, 'lat': '$wLat', 'lon': '$wLon', 'limit': '1', 'lang': 'fr'}));
    r.headers.set('User-Agent', 'Porcerun/1.0 (fr.raphael.runapp)');
    final res = await r.close().timeout(const Duration(seconds: 8));
    final j = jsonDecode(await res.transform(utf8.decoder).join()) as Map<String, dynamic>;
    client.close();
    final f = (j['features'] as List?)?.firstOrNull as Map<String, dynamic>?;
    final c = (f?['geometry'] as Map<String, dynamic>?)?['coordinates'] as List?;
    if (c == null || c.length < 2) return null;
    return ((c[1] as num).toDouble(), (c[0] as num).toDouble());
  } catch (_) {
    return null;
  }
}
