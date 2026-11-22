// =============================================================================
//  Tâche 4 — AnnulationRepository : annuler une vente ou un règlement
// =============================================================================
//  Principe : on ne SUPPRIME jamais. On annule par une CONTRE-ÉCRITURE, pour
//  garder une traçabilité complète (qui, quoi, quand, pourquoi).
//
//  ANNULER UNE VENTE (comptoir, bon de livraison, facture) — 1 transaction :
//   1. Création d'un AVOIR (AV-…) qui reprend les lignes, relié à la vente
//      (document_source_id) avec le motif ;
//   2. Le stock des articles est RÉINTÉGRÉ (+ mouvement de stock « Avoir ») ;
//   3. La vente passe au statut ANNULE → elle sort automatiquement du chiffre
//      d'affaires, du bénéfice, des rapports et de l'état de paiement.
//      L'avoir, lié à la vente, n'est pas compté non plus (pas de double effet) ;
//   4. Le solde client est recalculé, selon le choix :
//      • REMBOURSER : la partie payée est rendue (règlement −, sortie de caisse
//        si espèces) et la partie à crédit est effacée ;
//      • GARDER EN AVOIR : rien n'est rendu, tout le montant passe au crédit
//        du client (son solde baisse, il peut devenir négatif = vous lui devez).
//
//  ANNULER UN RÈGLEMENT :
//   1. Contre-règlement de même montant et de sens inverse (référence ANNUL:<id>) ;
//   2. Contre-mouvement de caisse si le règlement était en espèces ;
//   3. Solde du client / fournisseur réajusté ;
//   4. Montants payés des documents concernés diminués ;
//   5. Le règlement d'origine est marqué « [ANNULÉ] » (notes).
// =============================================================================

import 'package:gestock_pos/core/constants/app_constants.dart';
import 'package:gestock_pos/core/constants/mode_paiement.dart';
import 'package:gestock_pos/core/constants/type_document.dart';
import 'package:gestock_pos/core/database/database_helper.dart';
import 'package:gestock_pos/core/database/numerotation.dart';
import 'package:gestock_pos/core/settings/app_settings.dart';
import 'package:gestock_pos/core/utils/formatters.dart';
import 'package:gestock_pos/core/utils/ids.dart';

enum ModeRemboursement { rembourser, garderEnAvoir }

/// Marqueurs de traçabilité (dans des colonnes existantes : aucune nouvelle colonne).
const String kPrefixeAnnule = '[ANNULÉ]';
const String kReferenceAnnulation = 'ANNUL:';

class AnnulationRepository {
  /// Types de documents qu'on peut annuler depuis l'historique des ventes.
  static const List<String> typesAnnulables = ['VC', 'BL', 'FV'];

  static bool venteAnnulable(String typePrefixe, String statut) =>
      typesAnnulables.contains(typePrefixe) && statut == 'VALIDE';

  // ===========================================================================
  //  VENTE
  // ===========================================================================
  /// Renvoie le numéro de l'avoir créé.
  Future<String> annulerVente({
    required String documentId,
    required ModeRemboursement mode,
    String? motif,
  }) async {
    final db = await DatabaseHelper.instance.database;
    return db.transaction<String>((txn) async {
      final now = maintenantUtc();
      final date = maintenantLocal();
      Map<String, Object?> h(Map<String, Object?> m) =>
          {...m, 'created_at': now, 'updated_at': now, 'sync_status': 1};

      // --- Contrôles (relus DANS la transaction : impossible d'annuler deux fois)
      final docs = await txn.query('documents', where: 'id = ? AND deleted = 0', whereArgs: [documentId], limit: 1);
      if (docs.isEmpty) throw Exception('Document introuvable.');
      final d = docs.first;
      final prefixe = d['type_doc'] as String;
      if (!venteAnnulable(prefixe, d['statut'] as String)) {
        throw Exception('Ce document ne peut pas être annulé (déjà annulé ou transformé).');
      }
      final type = TypeDocument.depuisPrefixe(prefixe);
      final numeroOrigine = d['numero'] as String;
      final tiersId = d['tiers_id'] as String?;
      final ttc = (d['total_ttc'] as num).toDouble();
      final paye = (d['montant_paye'] as num).toDouble();
      final comptoir = tiersId == null || tiersId == kClientComptoirId;
      // Le client comptoir n'a pas de compte : on rembourse forcément.
      final rembourser = comptoir || mode == ModeRemboursement.rembourser;
      // Une facture issue d'un BL n'avait pas touché au stock.
      final effetStock = d['document_source_id'] != null ? 0 : type.effetStock;

      // --- 1. Avoir de contre-passation
      final avoirId = nouvelId();
      final numeroAvoir = await prochainNumero(txn, TypeDocument.avoir);
      final rembourse = rembourser ? round2(paye) : 0.0;
      await txn.insert('documents', h({
        'id': avoirId,
        'numero': numeroAvoir,
        'type_doc': TypeDocument.avoir.prefixe,
        'date_doc': date,
        'tiers_type': d['tiers_type'],
        'tiers_id': tiersId,
        'tiers_nom': d['tiers_nom'],
        'point_vente_id': AppSettings.instance.pointVenteId,
        'document_source_id': documentId, // lien → exclu du CA (pas de double effet)
        'statut': 'VALIDE',
        'total_ht_brut': d['total_ht_brut'],
        'remise_globale': d['remise_globale'],
        'total_ht': d['total_ht'],
        'total_tva': d['total_tva'],
        'timbre': d['timbre'],
        'total_ttc': ttc,
        'montant_paye': rembourse,
        'mode_paiement': d['mode_paiement'],
        'type_tarif': d['type_tarif'],
        'notes': 'Annulation de $numeroOrigine'
            '${rembourser ? ' — remboursé' : ' — gardé en avoir'}'
            '${motif == null || motif.trim().isEmpty ? '' : ' — ${motif.trim()}'}',
      }));

      // --- 1b. Lignes + 2. réintégration du stock
      final lignes = await txn.query('document_lignes',
          where: 'document_id = ? AND deleted = 0', whereArgs: [documentId], orderBy: 'ordre');
      for (final l in lignes) {
        await txn.insert('document_lignes', h({
          // copie de la ligne d'origine (sans ses colonnes techniques)
          ...(Map<String, Object?>.from(l)
            ..removeWhere((k, _) => k == 'created_at' || k == 'updated_at' || k == 'sync_status')),
          'id': nouvelId(),
          'document_id': avoirId,
        }));
        final articleId = l['article_id'] as String?;
        if (effetStock != 0 && articleId != null) {
          final qte = (l['quantite'] as num).toDouble();
          await txn.rawUpdate('UPDATE articles SET stock = stock + ?, updated_at = ?, sync_status = 1 WHERE id = ?',
              [-effetStock * qte, now, articleId]);
          final r = await txn.query('articles', columns: ['stock'], where: 'id = ?', whereArgs: [articleId]);
          await txn.insert('mouvements_stock', h({
            'id': nouvelId(),
            'article_id': articleId,
            'date_mvt': date,
            'type_doc': TypeDocument.avoir.prefixe,
            'document_id': avoirId,
            'sens': -effetStock,
            'quantite': qte,
            'stock_apres': r.isEmpty ? null : (r.first['stock'] as num).toDouble(),
            'cout_unitaire': l['prix_achat_ht'],
          }));
        }
      }

      // --- 3. La vente d'origine est annulée (gardée pour l'historique)
      await txn.update('documents', {'statut': 'ANNULE', 'updated_at': now, 'sync_status': 1},
          where: 'id = ?', whereArgs: [documentId]);

      // --- 4. Remboursement et solde client
      if (rembourse > 0) {
        final modeCode = (d['mode_paiement'] as String?) ?? ModePaiement.especes.code;
        final especes = modeCode == ModePaiement.especes.code || modeCode == ModePaiement.credit.code;
        final regId = nouvelId();
        await txn.insert('reglements', h({
          'id': regId,
          'date_reg': date,
          'tiers_type': 'C',
          'tiers_id': tiersId ?? kClientComptoirId,
          'document_id': avoirId,
          'sens': -1, // argent rendu au client
          'montant': rembourse,
          'mode': especes ? ModePaiement.especes.code : modeCode,
          'notes': 'Remboursement — annulation de $numeroOrigine',
        }));
        if (especes) {
          await txn.insert('mouvements_caisse', h({
            'id': nouvelId(),
            'date_mvt': date,
            'point_vente_id': AppSettings.instance.pointVenteId,
            'sens': -1,
            'montant': rembourse,
            'libelle': 'Remboursement $numeroOrigine (avoir $numeroAvoir)',
            'source_type': 'REGLEMENT',
            'source_id': regId,
          }));
        }
      }
      if (!comptoir) {
        // Rembourser : on efface seulement la partie à crédit (TTC − payé).
        // Garder en avoir : on efface tout le TTC (le payé devient un crédit client).
        final baisse = rembourser ? round2(ttc - paye) : round2(ttc);
        if (baisse != 0) {
          await txn.rawUpdate('UPDATE clients SET solde = solde - ?, updated_at = ?, sync_status = 1 WHERE id = ?',
              [baisse, now, tiersId]);
        }
      }
      return numeroAvoir;
    });
  }

  // ===========================================================================
  //  RÈGLEMENT
  // ===========================================================================
  static bool reglementAnnulable(String? notes, String? reference) =>
      !(notes ?? '').startsWith(kPrefixeAnnule) && !(reference ?? '').startsWith(kReferenceAnnulation);

  Future<void> annulerReglement({required String reglementId, String? motif}) async {
    final db = await DatabaseHelper.instance.database;
    await db.transaction((txn) async {
      final now = maintenantUtc();
      final date = maintenantLocal();
      Map<String, Object?> h(Map<String, Object?> m) =>
          {...m, 'created_at': now, 'updated_at': now, 'sync_status': 1};

      final rows = await txn.query('reglements', where: 'id = ? AND deleted = 0', whereArgs: [reglementId], limit: 1);
      if (rows.isEmpty) throw Exception('Règlement introuvable.');
      final r = rows.first;
      if (!reglementAnnulable(r['notes'] as String?, r['reference'] as String?)) {
        throw Exception('Ce règlement est déjà annulé (ou est lui-même une annulation).');
      }
      final tiersType = r['tiers_type'] as String;
      final tiersId = r['tiers_id'] as String;
      final sens = (r['sens'] as num).toInt();
      final montant = (r['montant'] as num).toDouble();
      final documentId = r['document_id'] as String?;
      final client = tiersType == 'C';

      // 1. Contre-règlement
      final contreId = nouvelId();
      await txn.insert('reglements', h({
        'id': contreId,
        'date_reg': date,
        'tiers_type': tiersType,
        'tiers_id': tiersId,
        'document_id': documentId,
        'sens': -sens,
        'montant': montant,
        'mode': r['mode'],
        'reference': '$kReferenceAnnulation$reglementId',
        'notes': 'Annulation du règlement du ${fmtDate(DateTime.parse(r['date_reg'] as String))}'
            '${motif == null || motif.trim().isEmpty ? '' : ' — ${motif.trim()}'}',
      }));

      // 2. Contre-mouvement de caisse (si le règlement avait touché la caisse)
      final caisse = await txn.query('mouvements_caisse',
          where: "source_id = ? AND source_type = 'REGLEMENT' AND deleted = 0", whereArgs: [reglementId], limit: 1);
      if (caisse.isNotEmpty) {
        await txn.insert('mouvements_caisse', h({
          'id': nouvelId(),
          'date_mvt': date,
          'point_vente_id': AppSettings.instance.pointVenteId,
          'sens': -(caisse.first['sens'] as num).toInt(),
          'montant': caisse.first['montant'],
          'libelle': 'Annulation — ${caisse.first['libelle']}',
          'source_type': 'REGLEMENT',
          'source_id': contreId,
        }));
      }

      // 3. Solde du tiers : client → +sens × montant ; fournisseur → −sens × montant
      final table = client ? 'clients' : 'fournisseurs';
      final variation = client ? sens * montant : -sens * montant;
      if (!(client && tiersId == kClientComptoirId)) {
        await txn.rawUpdate('UPDATE $table SET solde = solde + ?, updated_at = ?, sync_status = 1 WHERE id = ?',
            [round2(variation), now, tiersId]);
      }

      // 4. Montants payés des documents (uniquement pour un PAIEMENT, pas un remboursement)
      final estPaiement = client ? sens > 0 : sens < 0;
      if (estPaiement) {
        var reste = round2(montant);
        if (documentId != null) {
          await txn.rawUpdate(
              'UPDATE documents SET montant_paye = MAX(0, montant_paye - ?), updated_at = ?, sync_status = 1 WHERE id = ?',
              [reste, now, documentId]);
        } else {
          // Règlement libre (affecté FIFO) : on défait du plus récent au plus ancien.
          final types = client ? "('SC','VC','BL','FV')" : "('SF','BR','FA')";
          final docs = await txn.rawQuery('''
            SELECT id, montant_paye FROM documents
            WHERE deleted = 0 AND statut <> 'ANNULE' AND tiers_id = ? AND type_doc IN $types AND montant_paye > 0
            ORDER BY date_doc DESC
          ''', [tiersId]);
          for (final doc in docs) {
            if (reste <= 0) break;
            final p = (doc['montant_paye'] as num).toDouble();
            final part = reste < p ? reste : p;
            await txn.rawUpdate(
                'UPDATE documents SET montant_paye = montant_paye - ?, updated_at = ?, sync_status = 1 WHERE id = ?',
                [part, now, doc['id']]);
            reste = round2(reste - part);
          }
        }
      }

      // 5. Marquage du règlement d'origine
      await txn.update(
        'reglements',
        {'notes': '$kPrefixeAnnule ${(r['notes'] as String?) ?? ''}'.trim(), 'updated_at': now, 'sync_status': 1},
        where: 'id = ?',
        whereArgs: [reglementId],
      );
    });
  }
}
