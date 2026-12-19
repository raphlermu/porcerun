import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'look.dart';
import 'main.dart';

/// Une paire de chaussures et ses kilomètres (gardés sur l'appareil)
class Shoe {
  Shoe({required this.id, required this.name, this.startKm = 0, this.km = 0, this.retired = false});
  final String id;
  String name;
  double startKm;
  double km;
  bool retired;
  double get total => startKm + km;

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'startKm': startKm, 'km': km, 'retired': retired};

  factory Shoe.fromJson(Map<String, dynamic> j) => Shoe(
        id: '${j['id']}',
        name: '${j['name']}',
        startKm: ((j['startKm'] ?? 0) as num).toDouble(),
        km: ((j['km'] ?? 0) as num).toDouble(),
        retired: j['retired'] == true,
      );
}

/// Kilométrage conseillé avant de changer de paire
const kShoeLife = 800.0;

final shoes = ValueNotifier<List<Shoe>>([]);
String? defaultShoeId;

/// Paire proposée par défaut après une sortie
Shoe? get defaultShoe {
  for (final s in shoes.value) {
    if (s.id == defaultShoeId && !s.retired) return s;
  }
  for (final s in shoes.value) {
    if (!s.retired) return s;
  }
  return null;
}

Future<void> loadShoes() async {
  try {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString('shoes');
    if (raw != null) {
      shoes.value = [for (final j in jsonDecode(raw) as List) Shoe.fromJson(Map<String, dynamic>.from(j as Map))];
    }
    defaultShoeId = p.getString('shoeDefault');
  } catch (_) {}
}

Future<void> saveShoes() async {
  shoes.value = List<Shoe>.from(shoes.value);
  try {
    final p = await SharedPreferences.getInstance();
    await p.setString('shoes', jsonEncode([for (final s in shoes.value) s.toJson()]));
    if (defaultShoeId == null) {
      await p.remove('shoeDefault');
    } else {
      await p.setString('shoeDefault', defaultShoeId!);
    }
  } catch (_) {}
}

/// Ajoute les kilomètres d'une sortie à une paire
Future<void> addKmToShoe(String? id, double km) async {
  if (id == null || km <= 0) return;
  for (final s in shoes.value) {
    if (s.id == id) {
      s.km += km;
      await saveShoes();
      return;
    }
  }
}

/// Paire choisie sur l'écran de résultat (null = aucune)
String? resultShoe;

class ShoePicker extends StatefulWidget {
  const ShoePicker({super.key});
  @override
  State<ShoePicker> createState() => _ShoePickerState();
}

class _ShoePickerState extends State<ShoePicker> {
  @override
  void initState() {
    super.initState();
    resultShoe = defaultShoe?.id;
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<Shoe>>(
      valueListenable: shoes,
      builder: (_, list, __) {
        final active = [for (final s in list) if (!s.retired) s];
        if (active.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(top: 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Chaussures portées', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Wrap(spacing: 8, runSpacing: 4, children: [
              for (final s in active)
                ChoiceChip(label: Text(s.name), selected: resultShoe == s.id, selectedColor: kYellow, onSelected: (_) => setState(() => resultShoe = s.id)),
              ChoiceChip(label: const Text('Aucune'), selected: resultShoe == null, selectedColor: kYellow, onSelected: (_) => setState(() => resultShoe = null)),
            ]),
          ]),
        );
      },
    );
  }
}

class ShoesPage extends StatelessWidget {
  const ShoesPage({super.key});

  Future<void> add(BuildContext context) async {
    final name = TextEditingController();
    final km = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Nouvelle paire'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: name, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(labelText: 'Nom (ex. Pegasus bleues)')),
          const SizedBox(height: 8),
          TextField(controller: km, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Km déjà courus (facultatif)')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Ajouter')),
        ],
      ),
    );
    if (ok != true || name.text.trim().isEmpty) return;
    final start = double.tryParse(km.text.trim().replaceAll(',', '.')) ?? 0;
    final s = Shoe(id: DateTime.now().millisecondsSinceEpoch.toString(), name: name.text.trim(), startKm: start);
    shoes.value.add(s);
    defaultShoeId ??= s.id;
    await saveShoes();
  }

  Future<void> choose(BuildContext context, Shoe s, String v) async {
    if (v == 'default') {
      defaultShoeId = s.id;
    } else if (v == 'retire') {
      s.retired = !s.retired;
      if (s.retired && defaultShoeId == s.id) defaultShoeId = null;
    } else if (v == 'delete') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text('Supprimer ${s.name} ?'),
          content: const Text('Ses kilomètres seront perdus.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Supprimer')),
          ],
        ),
      );
      if (ok != true) return;
      shoes.value.removeWhere((x) => x.id == s.id);
      if (defaultShoeId == s.id) defaultShoeId = null;
    }
    await saveShoes();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Mes chaussures', style: TextStyle(fontWeight: FontWeight.w800))),
      body: ValueListenableBuilder<List<Shoe>>(
        valueListenable: shoes,
        builder: (_, list, __) => ListView(padding: const EdgeInsets.all(16), children: [
          if (list.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 30),
              child: Text('Ajoute tes paires pour suivre les kilomètres de chacune. Après chaque sortie, tu choisis celle que tu portais.', textAlign: TextAlign.center, style: TextStyle(color: kMuted)),
            ),
          for (final s in list)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Glass(
                child: Opacity(
                  opacity: s.retired ? .5 : 1,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Icon(Icons.hiking, color: kYellow),
                      const SizedBox(width: 10),
                      Expanded(child: Text(s.name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17))),
                      if (s.id == defaultShoe?.id) const Padding(padding: EdgeInsets.only(right: 4), child: Text('par défaut', style: TextStyle(fontSize: 12, color: kMuted))),
                      PopupMenuButton<String>(
                        onSelected: (v) => choose(context, s, v),
                        itemBuilder: (_) => [
                          if (!s.retired) const PopupMenuItem(value: 'default', child: Text('Utiliser par défaut')),
                          PopupMenuItem(value: 'retire', child: Text(s.retired ? 'Remettre en service' : 'Mettre à la retraite')),
                          const PopupMenuItem(value: 'delete', child: Text('Supprimer')),
                        ],
                      ),
                    ]),
                    const SizedBox(height: 6),
                    Text('${km1(s.total)} km', style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 6),
                    ClipRRect(borderRadius: BorderRadius.circular(6), child: LinearProgressIndicator(value: (s.total / kShoeLife).clamp(0.0, 1.0), minHeight: 8, color: s.total >= kShoeLife ? kOrange : kYellow, backgroundColor: Colors.black12)),
                    const SizedBox(height: 4),
                    Text(s.total >= kShoeLife ? 'Elle a bien servi : pense à la changer.' : 'À changer vers ${kShoeLife.round()} km', style: const TextStyle(fontSize: 12, color: kMuted)),
                  ]),
                ),
              ),
            ),
          const SizedBox(height: 6),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: kYellow, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 14)),
            onPressed: () => add(context),
            icon: const Icon(Icons.add),
            label: const Text('Ajouter une paire', style: TextStyle(fontWeight: FontWeight.w800)),
          ),
        ]),
      ),
    );
  }
}
