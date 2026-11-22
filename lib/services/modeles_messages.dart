// =============================================================================
//  Tâche 5 — Modèles de messages personnalisables (WhatsApp / SMS)
// =============================================================================
//  Chaque modèle est un texte libre avec des BALISES entre crochets, remplacées
//  au moment de l'envoi par les vraies données :
//     "Bonjour [Nom_Client], il reste [Reste_A_Payer] à régler."
//   → "Bonjour Ahmed, il reste 2 500,00 DA à régler."
//
//  Stockage : table existante `parametres` (clé « msg_<modèle> ») — aucune
//  modification de la structure de la base. Un modèle jamais modifié utilise
//  le texte par défaut ci-dessous. Chargés UNE fois au démarrage (main.dart),
//  puis lus en mémoire (aucune requête au moment de l'envoi).
// =============================================================================

import 'package:sqflite/sqflite.dart';

import 'package:gestock_pos/core/database/database_helper.dart';

/// Description d'une balise (pour l'aide et les boutons d'insertion).
class Balise {
  const Balise(this.code, this.description, this.exemple);
  final String code;        // ex. [Nom_Client]
  final String description;
  final String exemple;     // valeur fictive pour l'aperçu
}

/// Description d'un modèle de message.
class DefinitionModele {
  const DefinitionModele({
    required this.cle,
    required this.titre,
    required this.description,
    required this.destinataire,
    required this.defaut,
    required this.balises,
  });
  final String cle;
  final String titre;
  final String description;
  final String destinataire; // 'Client' ou 'Fournisseur'
  final String defaut;
  final List<Balise> balises;
}

// ------------------------------------------------------------------ Balises
const _bNomClient = Balise('[Nom_Client]', 'Nom du client', 'Ahmed Benali');
const _bNom = Balise('[Nom]', 'Nom du client ou du fournisseur', 'Ahmed Benali');
const _bNomFournisseur = Balise('[Nom_Fournisseur]', 'Nom du fournisseur', 'Grossiste El Baraka');
const _bSociete = Balise('[Societe]', 'Raison sociale (Paramètres > Société)', 'Ma Société SARL');
const _bDateJour = Balise('[Date_Jour]', 'Date d\'aujourd\'hui', '22/11/2026');
const _bType = Balise('[Type_Document]', 'Type : facture, bon de livraison…', 'facture');
const _bNumero = Balise('[Numero]', 'Numéro du document', 'FV-PV1-2026-00042');
const _bDate = Balise('[Date]', 'Date du document', '22/11/2026 10:30');
const _bLignes = Balise('[Lignes]', 'Liste des articles (une ligne par article)',
    '• Huile 1 L × 2 = 1 308,00 DA\n• Sucre 1 kg × 3 = 310,65 DA');
const _bHt = Balise('[Total_HT]', 'Total hors taxes', '1 485,00 DA');
const _bTva = Balise('[TVA]', 'Montant de la TVA', '133,65 DA');
const _bTotal = Balise('[Montant_Total]', 'Total TTC', '1 618,65 DA');
const _bPaye = Balise('[Montant_Paye]', 'Montant déjà payé', '1 000,00 DA');
const _bReste = Balise('[Reste_A_Payer]', 'Reste à payer (document) ou solde (relance)', '618,65 DA');
const _bLigneReste = Balise('[Ligne_Reste]', 'Phrase « Reste à payer : … » seulement s\'il reste quelque chose',
    'Reste à payer : 618,65 DA');
const _bSolde = Balise('[Solde]', 'Solde total du client', '2 500,00 DA');

class ModelesMessages {
  ModelesMessages._();
  static final ModelesMessages instance = ModelesMessages._();

  static const String _prefixe = 'msg_';

  static const List<DefinitionModele> definitions = [
    DefinitionModele(
      cle: 'facture',
      titre: 'Facture / récapitulatif de vente',
      description: 'Envoyé après une vente ou depuis la fiche d\'un document',
      destinataire: 'Client',
      defaut: 'Bonjour [Nom_Client],\n\n'
          'Voici le récapitulatif de votre [Type_Document] N° [Numero] du [Date] :\n\n'
          '[Lignes]\n\n'
          'Total HT : [Total_HT]\n'
          'TVA : [TVA]\n'
          '*Total TTC : [Montant_Total]*\n'
          'Payé : [Montant_Paye]\n'
          '[Ligne_Reste]\n\n'
          'Merci pour votre confiance.\n'
          '[Societe]',
      balises: [_bNomClient, _bType, _bNumero, _bDate, _bLignes, _bHt, _bTva, _bTotal, _bPaye, _bReste, _bLigneReste, _bSociete, _bDateJour],
    ),
    DefinitionModele(
      cle: 'relance',
      titre: 'Relance de paiement',
      description: 'Fiche client, Règlement client, Relance client',
      destinataire: 'Client',
      defaut: 'Bonjour [Nom_Client],\n\n'
          'Sauf erreur de notre part, votre compte présente un solde de [Solde] restant à régler.\n'
          'Merci de bien vouloir procéder au règlement dès que possible.\n\n'
          'Cordialement,\n[Societe]',
      balises: [_bNomClient, _bSolde, _bReste, _bSociete, _bDateJour],
    ),
    DefinitionModele(
      cle: 'promo',
      titre: 'Promotion',
      description: 'Fiche client > WhatsApp / SMS > Promotion',
      destinataire: 'Client',
      defaut: 'Bonjour [Nom_Client],\n\n'
          'Profitez de nos nouvelles offres cette semaine chez [Societe] ! '
          'Passez nous voir ou répondez à ce message pour commander.\n\n'
          'À bientôt !',
      balises: [_bNomClient, _bSociete, _bDateJour],
    ),
    DefinitionModele(
      cle: 'libre',
      titre: 'Message libre (début)',
      description: 'Texte de départ du « Message libre » (clients et fournisseurs)',
      destinataire: 'Client / Fournisseur',
      defaut: 'Bonjour [Nom],\n\n',
      balises: [_bNom, _bSociete, _bDateJour],
    ),
    DefinitionModele(
      cle: 'commande',
      titre: 'Commande fournisseur',
      description: 'Bon de commande et réapprovisionnement',
      destinataire: 'Fournisseur',
      defaut: 'Bonjour [Nom_Fournisseur],\n\n'
          'Merci de nous préparer la commande suivante :\n\n'
          '[Lignes]\n\n'
          'Merci de nous confirmer la disponibilité et le délai de livraison.\n\n'
          'Cordialement,\n[Societe]',
      balises: [_bNomFournisseur, _bLignes, _bSociete, _bDateJour],
    ),
  ];

  final Map<String, String> _personnalises = {};

  /// Lecture des modèles personnalisés (appelé dans main.dart).
  Future<void> charger() async {
    final db = await DatabaseHelper.instance.database;
    final rows = await db.query('parametres', where: 'cle LIKE ?', whereArgs: ['$_prefixe%']);
    _personnalises
      ..clear()
      ..addEntries(rows.map((r) =>
          MapEntry((r['cle'] as String).substring(_prefixe.length), (r['valeur'] as String?) ?? '')));
  }

  static DefinitionModele definition(String cle) => definitions.firstWhere((d) => d.cle == cle);

  bool estPersonnalise(String cle) => _personnalises.containsKey(cle);

  /// Texte du modèle (personnalisé, sinon par défaut).
  String texte(String cle) {
    final perso = _personnalises[cle];
    return (perso == null || perso.trim().isEmpty) ? definition(cle).defaut : perso;
  }

  Future<void> enregistrer(String cle, String texte) async {
    final db = await DatabaseHelper.instance.database;
    await db.insert('parametres', {'cle': '$_prefixe$cle', 'valeur': texte},
        conflictAlgorithm: ConflictAlgorithm.replace);
    _personnalises[cle] = texte;
  }

  Future<void> reinitialiser(String cle) async {
    final db = await DatabaseHelper.instance.database;
    await db.delete('parametres', where: 'cle = ?', whereArgs: ['$_prefixe$cle']);
    _personnalises.remove(cle);
  }

  /// Remplace les balises par leurs valeurs. Une balise inconnue reste telle
  /// quelle (l'utilisateur voit qu'elle n'est pas prise en charge).
  /// Les lignes vides en trop (balise vide) sont nettoyées.
  static String remplir(String modele, Map<String, String> valeurs) {
    var t = modele.replaceAllMapped(RegExp(r'\[([A-Za-z_]+)\]'), (m) {
      final v = valeurs['[${m.group(1)}]'];
      return v ?? m.group(0)!;
    });
    t = t.replaceAll(RegExp(r'[ \t]+\n'), '\n').replaceAll(RegExp(r'\n{3,}'), '\n\n');
    return t.trim();
  }

  /// Message prêt à envoyer : modèle + valeurs.
  String construire(String cle, Map<String, String> valeurs) => remplir(texte(cle), valeurs);

  /// Aperçu avec des valeurs fictives (écran de personnalisation).
  static String apercu(String modele, DefinitionModele def) =>
      remplir(modele, {for (final b in definitions.expand((d) => d.balises)) b.code: b.exemple});
}
