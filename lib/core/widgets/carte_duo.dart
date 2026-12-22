// =============================================================================
//  CarteDuo — carte à deux colonnes : « Ventes totales » et « Encaissé »
// =============================================================================
//  • Ligne « Total » = somme des deux colonnes.
//  • Montants cachés si [visible] est faux (••••••).
//  • Utilisée sur l'accueil (tableau de bord) et sur la fiche client.
// =============================================================================

import 'package:flutter/material.dart';

import 'package:gestock_pos/core/theme/app_colors.dart';
import 'package:gestock_pos/core/utils/formatters.dart';
import 'package:gestock_pos/core/widgets/relief_3d.dart';

class CarteDuo extends StatelessWidget {
  const CarteDuo({
    super.key,
    required this.titre,
    required this.icone,
    required this.couleur,
    required this.ventesTotales,
    required this.encaisse,
    required this.visible,
    required this.pied,
  });
  final String titre;
  final IconData icone;
  final Color couleur;
  final double ventesTotales;
  final double encaisse;
  final bool visible;
  final String pied;

  Widget _colonne(String libelle, double montant) => Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(libelle, style: const TextStyle(fontSize: 12, color: AppColors.texteSecondaire)),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(visible ? fmtMonnaie(montant) : '••••••',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: couleur)),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Relief3D(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(color: couleur.withValues(alpha: 0.12), shape: BoxShape.circle),
              child: Icon(icone, size: 18, color: couleur),
            ),
            const SizedBox(width: 8),
            Text(titre, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.texte)),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            _colonne('Ventes totales', ventesTotales),
            const SizedBox(width: 10),
            _colonne('Encaissé', encaisse),
          ]),
          const Divider(height: 14),
          // Total : somme des deux colonnes
          Row(children: [
            const Expanded(
              child: Text('Total',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.texteSecondaire)),
            ),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(visible ? fmtMonnaie(ventesTotales + encaisse) : '••••••',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: couleur)),
              ),
            ),
          ]),
          const SizedBox(height: 4),
          Text(pied, style: const TextStyle(fontSize: 11, color: AppColors.texteSecondaire)),
        ],
      ),
    );
  }
}
