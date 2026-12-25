// =============================================================================
//  Tâche 4 — AnnulationRepository : annuler une vente ou un règlement
// =============================================================================
//  Principe : rien n'est effacé de la base, une vente annulée est seulement masquée.
//
//  ANNULER UNE VENTE (comptoir, bon de livraison, facture) — 1 transaction,
//  SANS AVOIR : la vente disparaît de l'historique et de la fiche du client.
//   1. Les articles reviennent dans le stock ;
//   2. La vente et ses mouvements de stock sont masqués (deleted = 1) : ils
//      restent dans la base, mais ne sont plus affichés ni comptés ;
//   3. Le solde du client revient à ce qu'il était sans cette vente ;
//   4. Si elle avait été payée : remboursement (sortie de caisse aujourd'hui, ou
//      paiement effacé s'il date d'aujourd'hui), ou crédit gardé par le client.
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
  Future<void> annulerVente({
    required String documentId,
    required ModeRemboursement mode,
    String? motif,
  }) async {
    final db = await DatabaseHelper.instance.database;
    await db.transaction((txn) async {
      final now = maintenantUtc();
      final aujourdhui = DateTime.now();
      const maj = 'updated_at = ?, sync_status = 1';
      Map<String, Object?> h(Map<String, Object?> m) =>
          {...m, 'created_at': now, 'updated_at': now, 'sync_status': 1};

      // --- Contrôles (relus DANS la transaction : impossible d'annuler deux fois)
      final docs = await txn.query('documents', where: 'id = ? AND deleted = 0', whereArgs: [documentId], limit: 1);
      if (docs.isEmpty) throw Exception('Cette vente est introuvable ou déjà annulée.');
      final d = docs.first;
      final prefixe = d['type_doc'] as String;
      if (!venteAnnulable(prefixe, d['statut'] as String)) {
        throw Exception('Ce document ne peut pas être annulé (déjà annulé ou transformé).');
      }
      final type = TypeDocument.depuisPrefixe(prefixe);
      final numero = d['numero'] as String;
      final tiersId = (d['tiers_id'] as String?) ?? kClientComptoirId;
      final comptoir = tiersId == kClientComptoirId;
      final ttc = (d['total_ttc'] as num).toDouble();
      final paye = (d['montant_paye'] as num).toDouble();
      // Le client comptoir n'a pas de compte : on rembourse forcément.
      final rembourser = comptoir || mode == ModeRemboursement.rembourser;

      // --- 1. Stock (une facture issue d'un BL n'y avait pas touché)
      if (d['document_source_id'] == null && type.effetStock != 0) {
        for (final l in await txn.query('document_lignes',
            where: 'document_id = ? AND deleted = 0', whereArgs: [documentId])) {
          if (l['article_id'] == null) continue;
          await txn.rawUpdate('UPDATE articles SET stock = stock + ?, $maj WHERE id = ?',
              [-type.effetStock * (l['quantite'] as num).toDouble(), now, l['article_id']]);
        }
      }

      // --- 2. La vente et ses mouvements de stock ne sont plus visibles
      final notes = [
        if ((d['notes'] as String?)?.isNotEmpty ?? false) d['notes'] as String,
        'Annulée le ${fmtJour(aujourdhui)}',
        if (motif != null && motif.trim().isNotEmpty) motif.trim(),
      ].join(' — ');
      await txn.rawUpdate("UPDATE documents SET statut = 'ANNULE', deleted = 1, notes = ?, $maj WHERE id = ?",
          [notes, now, documentId]);
      await txn.rawUpdate('UPDATE mouvements_stock SET deleted = 1, $maj WHERE document_id = ? AND deleted = 0',
          [now, documentId]);

      // --- 3. Solde : retirer le reste dû (et le payé s'il devient un crédit)
      if (!comptoir) {
        await txn.rawUpdate('UPDATE clients SET solde = solde - ?, $maj WHERE id = ?',
            [round2(rembourser ? ttc - paye : ttc), now, tiersId]);
      }

      // --- 4. Argent
      final regs =
          await txn.query('reglements', where: 'document_id = ? AND deleted = 0', whereArgs: [documentId]);
      final lie = round2(regs.fold<double>(0, (s, r) => s + (r['sens'] as num) * (r['montant'] as num)));

      if (!rembourser) {
        // L'argent reste au client : il paie d'abord ses autres ventes non soldées
        await txn.rawUpdate('UPDATE reglements SET document_id = NULL, $maj WHERE document_id = ? AND deleted = 0',
            [now, documentId]);
        var reste = round2(paye);
        for (final v in await txn.rawQuery('''
          SELECT id, total_ttc - montant_paye AS du FROM documents
          WHERE deleted = 0 AND statut <> 'ANNULE' AND tiers_type = 'C' AND tiers_id = ?
            AND type_doc IN ('SC','VC','BL','FV') AND total_ttc - montant_paye > 0.009
          ORDER BY date_doc ASC
        ''', [tiersId])) {
          if (reste <= 0) break;
          final du = round2(v['du'] as num);
          final part = reste < du ? reste : du;
          await txn.rawUpdate('UPDATE documents SET montant_paye = montant_paye + ?, $maj WHERE id = ?',
              [part, now, v['id']]);
          reste = round2(reste - part);
        }
        return;
      }

      Future<void> rendre(double montant, String modeCode, String tiers) async {
        if (round2(montant) == 0) return;
        final sens = montant > 0 ? -1 : 1;
        final regId = nouvelId();
        await txn.insert('reglements', h({
          'id': regId,
          'date_reg': aujourdhui.toIso8601String(),
          'tiers_type': 'C',
          'tiers_id': tiers,
          'sens': sens,
          'montant': round2(montant.abs()),
          'mode': modeCode,
          'notes': 'Remboursement — vente annulée $numero',
        }));
        if (modeCode == ModePaiement.especes.code) {
          await txn.insert('mouvements_caisse', h({
            'id': nouvelId(),
            'date_mvt': aujourdhui.toIso8601String(),
            'point_vente_id': AppSettings.instance.pointVenteId,
            'sens': sens,
            'montant': round2(montant.abs()),
            'libelle': 'Remboursement — vente annulée $numero',
            'source_type': 'REGLEMENT',
            'source_id': regId,
          }));
        }
      }

      if (lie == round2(paye)) {
        if (regs.every((r) => memeJour(DateTime.parse(r['date_reg'] as String), aujourdhui))) {
          // Payée aujourd'hui : le paiement est effacé, comme s'il n'avait pas eu lieu
          await txn.rawUpdate(
              "UPDATE mouvements_caisse SET deleted = 1, $maj WHERE deleted = 0 AND source_type = 'REGLEMENT' "
              'AND source_id IN (SELECT id FROM reglements WHERE document_id = ? AND deleted = 0)',
              [now, documentId]);
          await txn.rawUpdate('UPDATE reglements SET deleted = 1, $maj WHERE document_id = ? AND deleted = 0',
              [now, documentId]);
        } else {
          // Payée un autre jour : la caisse de ce jour ne change pas, l'argent sort
          // aujourd'hui. Les deux écritures passent au comptoir : rien chez le client.
          await txn.rawUpdate('UPDATE reglements SET tiers_id = ?, $maj WHERE document_id = ? AND deleted = 0',
              [kClientComptoirId, now, documentId]);
          final parMode = <String, double>{};
          for (final r in regs) {
            final m = r['mode'] as String;
            parMode[m] = (parMode[m] ?? 0) + (r['sens'] as num) * (r['montant'] as num);
          }
          for (final e in parMode.entries) {
            await rendre(e.value, e.key, kClientComptoirId);
          }
        }
      } else {
        // Payée (en partie) par un règlement général du client : ce règlement reste
        // sur sa fiche, le remboursement doit donc y figurer aussi.
        final code = (d['mode_paiement'] as String?) ?? ModePaiement.especes.code;
        await rendre(paye, code == ModePaiement.credit.code ? ModePaiement.especes.code : code, tiersId);
      }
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
