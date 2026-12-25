// Tout ce qu'il faut pour rouvrir une vente déjà validée dans l'écran
// « Modifier la vente ». Rien n'est écrit en base tant que l'on n'enregistre pas.

import 'package:gestock_pos/core/constants/mode_paiement.dart';
import 'package:gestock_pos/core/constants/type_document.dart';
import 'package:gestock_pos/core/constants/type_tarif.dart';
import 'package:gestock_pos/data/models/client.dart';
import 'package:gestock_pos/data/models/ligne_panier.dart';

class VenteAModifier {
  const VenteAModifier({
    required this.documentId,
    required this.numero,
    required this.type,
    required this.date,
    required this.client,
    required this.tarif,
    required this.lignes,
    required this.remiseGlobalePct,
    required this.totalTtc,
    required this.dejaPaye,
    required this.payeAvecVente,
    required this.mode,
  });

  final String documentId;
  final String numero;
  final TypeDocument type;
  final DateTime date;
  final Client client;
  final TypeTarif tarif;
  final List<LignePanier> lignes; // prix, TVA et prix d'achat d'ORIGINE
  final double remiseGlobalePct;
  final double totalTtc;
  final double dejaPaye;

  /// Part payée avec CETTE vente (hors règlements libres du client).
  final double payeAvecVente;
  final ModePaiement mode;

  /// Une vente à crédit réglée ensuite l'a été en espèces, faute d'autre précision.
  ModePaiement get modeEffectif => mode == ModePaiement.credit ? ModePaiement.especes : mode;

  /// Déjà payé si la vente est (ou passe) au nom de [c]. Un règlement libre
  /// appartient à l'ancien client : il ne suit pas la vente.
  double payePour(Client c) => c.id == client.id ? dejaPaye : payeAvecVente;
}
