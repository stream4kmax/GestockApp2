// =============================================================================
//  Tâche 3 — Alerte de sécurité « vente à perte »
// =============================================================================
//  Compare un prix de vente HT (après remise) au prix d'achat HT de l'article
//  (dernier prix d'achat, mis à jour à chaque bon de réception / facture
//  d'achat). S'il est inférieur, une boîte d'avertissement s'affiche :
//    [Annuler]  [Continuer quand même]
//  Renvoie true si la saisie peut être enregistrée.
//  Aucune requête SQL : le prix d'achat est déjà chargé avec l'article.
// =============================================================================

import 'package:flutter/material.dart';

import 'package:gestock_pos/core/theme/app_colors.dart';
import 'package:gestock_pos/core/utils/formatters.dart';

/// Une vérification à faire : un libellé (ex. « Prix de détail ») et son prix.
class PrixAVerifier {
  const PrixAVerifier(this.libelle, this.prixVenteHt);
  final String libelle;
  final double prixVenteHt;
}

/// Vrai si au moins un prix est sous le prix d'achat (au centime près).
bool estAPerte(double prixVenteHt, double prixAchatHt) =>
    prixAchatHt > 0 && round2(prixVenteHt) < round2(prixAchatHt);

/// Affiche l'alerte si nécessaire. Renvoie true = continuer, false = annuler.
Future<bool> confirmerPrixVente(
  BuildContext context, {
  required String designation,
  required double prixAchatHt,
  required List<PrixAVerifier> prix,
}) async {
  final pertes = prix.where((p) => estAPerte(p.prixVenteHt, prixAchatHt)).toList();
  if (pertes.isEmpty) return true;

  final ok = await showDialog<bool>(
    context: context,
    barrierDismissible: false, // il faut choisir explicitement
    builder: (ctx) => AlertDialog(
      icon: const Icon(Icons.warning_amber_rounded, color: AppColors.supprimer, size: 52),
      title: const Text('Attention, vous vendez à perte !', textAlign: TextAlign.center),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(designation, style: const TextStyle(fontWeight: FontWeight.w800), textAlign: TextAlign.center),
          const SizedBox(height: 10),
          Text('Prix d\'achat HT : ${fmtMonnaie(prixAchatHt)}', textAlign: TextAlign.center),
          const SizedBox(height: 6),
          for (final p in pertes)
            Text(
              '${p.libelle} : ${fmtMonnaie(p.prixVenteHt)}  →  perte ${fmtMonnaie(round2(prixAchatHt - p.prixVenteHt))} / unité',
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.supprimer, fontWeight: FontWeight.w700),
            ),
        ]),
      ),
      actionsAlignment: MainAxisAlignment.spaceBetween,
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.supprimer),
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Continuer quand même'),
        ),
      ],
    ),
  );
  return ok ?? false;
}
