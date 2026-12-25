// =============================================================================
//  DocumentRepository — lecture des documents (tous types)
// =============================================================================
//  Utilisé par : historique des documents, fiche d'un document, fiche client,
//  état de paiement client, transformation Bon de commande → Bon de réception.
// =============================================================================

import 'package:gestock_pos/core/constants/app_constants.dart';
import 'package:gestock_pos/core/constants/mode_paiement.dart';
import 'package:gestock_pos/core/constants/type_document.dart';
import 'package:gestock_pos/core/constants/type_tarif.dart';
import 'package:gestock_pos/core/database/database_helper.dart';
import 'package:gestock_pos/data/models/ligne_panier.dart';
import 'package:gestock_pos/data/models/vente_a_modifier.dart';
import 'package:gestock_pos/data/repositories/article_repository.dart';
import 'package:gestock_pos/data/repositories/client_repository.dart';

class DocumentResume {
  const DocumentResume({
    required this.id,
    required this.numero,
    required this.type,
    required this.date,
    required this.totalHt,
    required this.totalTva,
    required this.totalTtc,
    required this.montantPaye,
    this.tiersType,
    this.tiersId,
    this.tiersNom,
    this.statut = 'VALIDE',
    this.modePaiement,
    this.notes,
    this.documentSourceId,
  });

  final String id;
  final String numero;
  final TypeDocument type;
  final DateTime date;
  final double totalHt;
  final double totalTva;
  final double totalTtc;
  final double montantPaye;
  final String? tiersType; // 'C' client, 'F' fournisseur, null = bon de stock
  final String? tiersId;
  final String? tiersNom;
  final String statut;     // VALIDE, TRANSFORME, ANNULE
  final String? modePaiement;
  final String? notes;
  final String? documentSourceId;

  double get resteAPayer => totalTtc - montantPaye;
  bool get estSolde => resteAPayer <= 0.009;
  bool get estAnnule => statut == 'ANNULE'; // Tâche 4

  /// Avoir créé automatiquement en annulant une vente.
  bool get estAvoirAnnulation => type == TypeDocument.avoir && documentSourceId != null;

  factory DocumentResume.fromMap(Map<String, Object?> m) => DocumentResume(
        id: m['id'] as String,
        numero: m['numero'] as String,
        type: TypeDocument.depuisPrefixe(m['type_doc'] as String),
        date: DateTime.parse(m['date_doc'] as String),
        totalHt: (m['total_ht'] as num).toDouble(),
        totalTva: (m['total_tva'] as num).toDouble(),
        totalTtc: (m['total_ttc'] as num).toDouble(),
        montantPaye: (m['montant_paye'] as num).toDouble(),
        tiersType: m['tiers_type'] as String?,
        tiersId: m['tiers_id'] as String?,
        tiersNom: m['tiers_nom'] as String?,
        statut: (m['statut'] as String?) ?? 'VALIDE',
        modePaiement: m['mode_paiement'] as String?,
        notes: m['notes'] as String?,
        documentSourceId: m['document_source_id'] as String?,
      );
}

/// Ligne simplifiée (messages récapitulatifs).
class LigneResume {
  const LigneResume(this.designation, this.quantite, this.montantTtc);
  final String designation;
  final double quantite;
  final double montantTtc;
}

/// Ligne complète (fiche document, transformation de document).
class LigneDetail {
  const LigneDetail({
    required this.articleId,
    required this.designation,
    required this.quantite,
    required this.prixUnitaireHt,
    required this.remisePct,
    required this.tauxTva,
    required this.montantHt,
    required this.montantTtc,
  });
  final String? articleId;
  final String designation;
  final double quantite;
  final double prixUnitaireHt;
  final double remisePct;
  final double tauxTva;
  final double montantHt;
  final double montantTtc;
}

class DocumentRepository {
  /// Liste filtrée des documents.
  ///  • types      : ex. [TypeDocument.receptionFournisseur]
  ///  • recherche  : numéro ou nom du tiers
  ///  • nonSoldes  : uniquement ceux dont il reste quelque chose à payer
  ///  • debut/fin  : période (optionnelle)
  /// Vrai si une ligne du document contient un article dont le nom correspond à la recherche.
  static const String _sousRequeteArticle = '''EXISTS (
    SELECT 1 FROM document_lignes l JOIN articles a ON a.id = l.article_id
    WHERE l.document_id = documents.id AND l.deleted = 0 AND a.designation LIKE ?)''';

  /// Transforme « 22/12/2026 » ou « 22-12-2026 » ou « 2026-12-22 » en « 2026-12-22 », sinon null.
  static String? _dateIsoDepuisTexte(String q) {
    final m = RegExp(r'^(\d{1,2})[/-](\d{1,2})[/-](\d{4})$').firstMatch(q);
    if (m != null) {
      return '${m[3]}-${m[2]!.padLeft(2, '0')}-${m[1]!.padLeft(2, '0')}';
    }
    if (RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(q)) return q;
    return null;
  }

  Future<List<DocumentResume>> lister({
    required List<TypeDocument> types,
    String recherche = '',
    bool nonSoldes = false,
    DateTime? debut,
    DateTime? fin,
    String? tiersId,
    int limite = 300,
    bool inclureAnnules = false, // Tâche 4 : l'historique peut montrer les ventes annulées
  }) async {
    final db = await DatabaseHelper.instance.database;
    final conditions = <String>[
      'deleted = 0',
      if (!inclureAnnules) "statut <> 'ANNULE'",
      'type_doc IN (${List.filled(types.length, '?').join(',')})',
    ];
    final args = <Object?>[...types.map((t) => t.prefixe)];

    final q = recherche.trim();
    if (q.isNotEmpty) {
      final iso = _dateIsoDepuisTexte(q);
      if (iso != null) {
        // Recherche par date : jj/mm/aaaa ou aaaa-mm-jj
        conditions.add('(numero LIKE ? OR tiers_nom LIKE ? OR date_doc LIKE ? OR $_sousRequeteArticle)');
        args.addAll(['%$q%', '%$q%', '$iso%', '%$q%']);
      } else {
        conditions.add('(numero LIKE ? OR tiers_nom LIKE ? OR $_sousRequeteArticle)');
        args.addAll(['%$q%', '%$q%', '%$q%']);
      }
    }
    if (nonSoldes) {
      conditions.add('total_ttc - montant_paye > 0.009');
      // L'avoir créé par une annulation n'est pas une somme à encaisser
      conditions.add("NOT (type_doc = 'AV' AND document_source_id IS NOT NULL)");
    }
    if (debut != null) {
      conditions.add('date_doc >= ?');
      args.add(debut.toIso8601String());
    }
    if (fin != null) {
      conditions.add('date_doc < ?');
      args.add(fin.toIso8601String());
    }
    if (tiersId != null) {
      conditions.add('tiers_id = ?');
      args.add(tiersId);
    }

    final rows = await db.query('documents',
        where: conditions.join(' AND '), whereArgs: args, orderBy: 'date_doc DESC', limit: limite);
    return rows.map(DocumentResume.fromMap).toList();
  }

  Future<DocumentResume?> parId(String id) async {
    final db = await DatabaseHelper.instance.database;
    final rows = await db.query('documents', where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isEmpty ? null : DocumentResume.fromMap(rows.first);
  }

  Future<List<DocumentResume>> derniersDuClient(String clientId, {int limite = 10}) async {
    final db = await DatabaseHelper.instance.database;
    final rows = await db.query(
      'documents',
      where: "deleted = 0 AND tiers_type = 'C' AND tiers_id = ?",
      whereArgs: [clientId],
      orderBy: 'date_doc DESC',
      limit: limite,
    );
    return rows.map(DocumentResume.fromMap).toList();
  }

  /// Documents d'un client entre [debut] (inclus) et [fin] (exclu), du plus récent au plus ancien.
  Future<List<DocumentResume>> duClientPeriode(String clientId, DateTime debut, DateTime fin) async {
    final db = await DatabaseHelper.instance.database;
    final rows = await db.query(
      'documents',
      where: "deleted = 0 AND tiers_type = 'C' AND tiers_id = ? AND date_doc >= ? AND date_doc < ?",
      whereArgs: [clientId, debut.toIso8601String(), fin.toIso8601String()],
      orderBy: 'date_doc DESC',
    );
    return rows.map(DocumentResume.fromMap).toList();
  }

  Future<List<LigneResume>> lignes(String documentId) async {
    final detail = await lignesDetail(documentId);
    return [for (final l in detail) LigneResume(l.designation, l.quantite, l.montantTtc)];
  }

  Future<List<LigneDetail>> lignesDetail(String documentId) async {
    final db = await DatabaseHelper.instance.database;
    final rows = await db.query('document_lignes',
        where: 'document_id = ? AND deleted = 0', whereArgs: [documentId], orderBy: 'ordre');
    return rows
        .map((r) => LigneDetail(
              articleId: r['article_id'] as String?,
              designation: r['designation'] as String,
              quantite: (r['quantite'] as num).toDouble(),
              prixUnitaireHt: (r['prix_unitaire_ht'] as num).toDouble(),
              remisePct: (r['remise_pct'] as num).toDouble(),
              tauxTva: (r['taux_tva'] as num).toDouble(),
              montantHt: (r['montant_ht'] as num).toDouble(),
              montantTtc: (r['montant_ttc'] as num).toDouble(),
            ))
        .toList();
  }

  /// Prépare une vente validée pour l'écran « Modifier la vente ».
  Future<VenteAModifier> pourModification(String id) async {
    final db = await DatabaseHelper.instance.database;
    final docs = await db.query('documents', where: 'id = ? AND deleted = 0', whereArgs: [id], limit: 1);
    if (docs.isEmpty) throw Exception('Vente introuvable.');
    final d = docs.first;
    if (d['statut'] != 'VALIDE') throw Exception('Cette vente ne peut plus être modifiée.');
    double n(Object? v) => (v as num? ?? 0).toDouble();

    final client = await ClientRepository().parId((d['tiers_id'] as String?) ?? kClientComptoirId);
    if (client == null) throw Exception('Le client de cette vente est introuvable.');

    final articles = ArticleRepository();
    final lignes = <LignePanier>[];
    for (final l in await db.query('document_lignes',
        where: 'document_id = ? AND deleted = 0', whereArgs: [id], orderBy: 'ordre')) {
      final articleId = l['article_id'] as String?;
      final a = articleId == null ? null : await articles.parId(articleId);
      // Jamais d'article perdu en silence
      if (a == null) throw Exception('L\'article « ${l['designation']} » est introuvable : modification impossible.');
      lignes.add(LignePanier(
        article: a,
        quantite: n(l['quantite']),
        prixUnitaireHt: n(l['prix_unitaire_ht']),
        tauxTva: n(l['taux_tva']),
        remisePct: n(l['remise_pct']),
        prixAchatFige: n(l['prix_achat_ht']),
      ));
    }
    final brut = n(d['total_ht_brut']);
    final paye = n(d['montant_paye']);
    final lie = n((await db.rawQuery(
            'SELECT SUM(sens * montant) AS s FROM reglements WHERE document_id = ? AND deleted = 0', [id]))
        .first['s']);
    final code = d['mode_paiement'] as String?;
    return VenteAModifier(
      documentId: id,
      numero: d['numero'] as String,
      type: TypeDocument.depuisPrefixe(d['type_doc'] as String),
      date: DateTime.parse(d['date_doc'] as String),
      client: client,
      tarif: TypeTarif.depuisCode(d['type_tarif'] as String?),
      lignes: lignes,
      remiseGlobalePct: brut <= 0 ? 0 : n(d['remise_globale']) / brut * 100,
      totalTtc: n(d['total_ttc']),
      dejaPaye: paye,
      payeAvecVente: lie < 0 ? 0 : (lie < paye ? lie : paye),
      mode: ModePaiement.values.firstWhere((m) => m.code == code, orElse: () => ModePaiement.especes),
    );
  }

  /// Numéro du document d'origine (ex. le bon de commande d'un bon de réception).
  Future<String?> numeroDe(String id) async {
    final db = await DatabaseHelper.instance.database;
    final r = await db.query('documents', columns: ['numero'], where: 'id = ?', whereArgs: [id], limit: 1);
    return r.isEmpty ? null : r.first['numero'] as String;
  }
}
