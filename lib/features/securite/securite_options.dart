// =============================================================================
//  Sécurité : créer / modifier / supprimer le mot de passe (Outils > Options)
// =============================================================================

import 'package:flutter/material.dart';

import 'package:gestock_pos/core/theme/app_colors.dart';
import 'package:gestock_pos/services/securite_service.dart';

/// Affiche le code de récupération une seule fois.
Future<void> afficherCodeRecuperation(BuildContext context, String code) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      title: const Text('Code de récupération'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Notez ce code sur papier et gardez-le en lieu sûr. '
              'Il permet de réinitialiser le mot de passe si vous l\'oubliez.'),
          const SizedBox(height: 12),
          Center(
            child: SelectableText(code,
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: 2)),
          ),
          const SizedBox(height: 12),
          const Text(
            'Ce code ne sera plus affiché. Sans le mot de passe ET sans ce code, l\'app ne pourra plus être ouverte.',
            style: TextStyle(color: AppColors.supprimer, fontWeight: FontWeight.w700),
          ),
        ],
      ),
      actions: [
        FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('J\'ai noté le code')),
      ],
    ),
  );
}

/// Menu Options : crée, modifie ou supprime le mot de passe.
Future<void> gererMotDePasse(BuildContext context) async {
  final s = SecuriteService.instance;
  final messenger = ScaffoldMessenger.of(context);

  if (!await s.actif) {
    if (!context.mounted) return;
    await _nouveauMotDePasse(context);
    return;
  }

  if (!context.mounted) return;
  final choix = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Mot de passe'),
      content: const Text('Un mot de passe est déjà défini.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, 'supprimer'),
          child: const Text('Supprimer', style: TextStyle(color: AppColors.supprimer)),
        ),
        TextButton(onPressed: () => Navigator.pop(ctx, 'modifier'), child: const Text('Modifier')),
      ],
    ),
  );
  if (choix == null || !context.mounted) return;

  final ancien = await _saisir(context, 'Mot de passe actuel');
  if (ancien == null || !context.mounted) return;
  if (!await s.verifierMotDePasse(ancien)) {
    messenger.showSnackBar(const SnackBar(content: Text('Mot de passe incorrect')));
    return;
  }

  if (choix == 'supprimer') {
    await s.supprimerMotDePasse();
    messenger.showSnackBar(const SnackBar(content: Text('Mot de passe supprimé')));
  } else if (context.mounted) {
    await _nouveauMotDePasse(context);
  }
}

Future<void> _nouveauMotDePasse(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);
  final nouveau = await _saisir(context, 'Nouveau mot de passe (4 caractères minimum)');
  if (nouveau == null || !context.mounted) return;
  if (nouveau.length < 4) {
    messenger.showSnackBar(const SnackBar(content: Text('4 caractères minimum')));
    return;
  }
  final confirme = await _saisir(context, 'Confirmez le mot de passe');
  if (confirme == null || !context.mounted) return;
  if (confirme != nouveau) {
    messenger.showSnackBar(const SnackBar(content: Text('Les deux mots de passe ne sont pas identiques')));
    return;
  }
  final code = await SecuriteService.instance.definirMotDePasse(nouveau);
  if (!context.mounted) return;
  await afficherCodeRecuperation(context, code);
  messenger.showSnackBar(const SnackBar(content: Text('Mot de passe enregistré')));
}

Future<String?> _saisir(BuildContext context, String titre) {
  final ctrl = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(titre),
      content: TextField(controller: ctrl, obscureText: true, autofocus: true),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
        FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('OK')),
      ],
    ),
  );
}
