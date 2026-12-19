import 'package:flutter/material.dart';

/// Vrai tant que le profil a des modifications non enregistrées (onglet Profil)
final profileDirty = ValueNotifier<bool>(false);

/// Enregistre le profil ; renvoie true si c'est fait
Future<bool> Function()? profileSaveHook;

/// « Enregistrer les modifications ? » : renvoie true si on peut quitter la page
Future<bool> confirmLeave(BuildContext context, {required Future<bool> Function() onSave}) async {
  final r = await showDialog<int>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Enregistrer les modifications ?'),
      content: const Text('Tu as modifié cette page sans l\u2019enregistrer.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, 0), child: const Text('Annuler')),
        TextButton(onPressed: () => Navigator.pop(c, 1), child: const Text('Ne pas enregistrer')),
        FilledButton(onPressed: () => Navigator.pop(c, 2), child: const Text('Enregistrer')),
      ],
    ),
  );
  if (r == 1) return true;
  if (r == 2) return await onSave();
  return false;
}

/// Entoure une page de modification : si on la quitte avec des changements, on demande quoi faire
class UnsavedGuard extends StatelessWidget {
  const UnsavedGuard({super.key, required this.dirty, required this.onSave, required this.child});
  final bool Function() dirty;
  final Future<bool> Function() onSave;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        if (!dirty()) {
          Navigator.of(context).pop();
          return;
        }
        final ok = await confirmLeave(context, onSave: onSave);
        if (ok && context.mounted) Navigator.of(context).pop();
      },
      child: child,
    );
  }
}
