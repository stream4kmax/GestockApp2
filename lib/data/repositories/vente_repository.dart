// =============================================================================
//  VenteRepository — enregistrement d'un document de vente
// =============================================================================
//  Tout se fait dans UNE transaction SQLite : si une seule étape échoue
//  (coupure, erreur…), rien n'est enregistré. On ne peut donc jamais avoir
//  une facture sans ses lignes, ou un stock déduit sans facture.
//
//  Étapes :
//   1. Numéro du document (VC-PV1-2026-00001)
//   2. En-tête dans `documents`
//   3. Lignes dans `document_lignes`
//   4. Stock : mise à jour de l'article + journal `mouvements_stock`
//   5. Paiement : `reglements` + `mouvements_caisse` (si espèces)
//   6. Solde du client (reste dû)
// =============================================================================


import 'package:gestock_pos/core/constants/app_constants.dart';
import 'package:gestock_pos/core/constants/mode_paiement.dart';
import 'package:gestock_pos/core/constants/type_document.dart';
import 'package:gestock_pos/core/constants/type_tarif.dart';
import 'package:gestock_pos/core/database/database_helper.dart';
import 'package:gestock_pos/core/database/numerotation.dart';
import 'package:gestock_pos/core/settings/app_settings.dart';
import 'package:gestock_pos/core/utils/formatters.dart';
import 'package:gestock_pos/core/utils/ids.dart';
import 'package:gestock_pos/data/models/client.dart';
import 'package:gestock_pos/data/models/ligne_panier.dart';
import 'package:gestock_pos/data/models/paiement.dart';
import 'package:gestock_pos/data/models/vente_a_modifier.dart';
import 'package:gestock_pos/features/vente/cart_provider.dart';

/// Résultat renvoyé à l'écran après l'enregistrement.
class DocumentEnregistre {
  const DocumentEnregistre({required this.id, required this.numero, required this.date});
  final DateTime date;
  final String id;
  final String numero;
}

class VenteRepository {
  Future<DocumentEnregistre> enregistrer({
    required TypeDocument type,
    required Client client,
    required List<LignePanier> lignes,
    required TotauxPanier totaux,
    required Paiement paiement,
    TypeTarif typeTarif = TypeTarif.detail, // v2 : vente au détail ou en gros
    String? documentSourceId, // ex. Facture générée depuis un BL
    String? notes,
    DateTime? dateVente, // null = maintenant ; sinon vente oubliée, saisie plus tard
  }) async {
    // ---------- Contrôles métier AVANT d'écrire quoi que ce soit ----------
    if (lignes.isEmpty) {
      throw Exception('Le panier est vide.');
    }
    final encaisse = paiement.encaisse(totaux.ttc);
    final resteDu = round2(totaux.ttc - encaisse);
    if (type.avecPaiement && client.estComptoir && resteDu > 0) {
      throw Exception('Pas de crédit possible pour le client comptoir.');
    }

    // Un document transformé (Facture issue d'un BL) ne bouge pas le stock une 2e fois.
    final effetStock = documentSourceId != null ? 0 : type.effetStock;

    final db = await DatabaseHelper.instance.database;

    return db.transaction<DocumentEnregistre>((txn) async {
      final maintenant = maintenantUtc();
      final aujourdhui = DateTime.now();
      final date = dateVente ?? aujourdhui;
      if (date.isAfter(aujourdhui)) throw Exception('La date de la vente est dans le futur.');
      final dateDoc = date.toIso8601String();
      // L'argent entre en caisse le jour du paiement, pas forcément le jour de la vente.
      final dateReg = (paiement.date ?? aujourdhui).toIso8601String();
      final docId = nouvelId();

      // Trace écrite dans les notes du document
      final trace = [
        if (notes != null && notes.trim().isNotEmpty) notes.trim(),
        if (!memeJour(date, aujourdhui)) 'Saisie le ${fmtJour(aujourdhui)} pour le ${fmtJour(date)}',
      ].join(' — ');

      // Colonnes de synchro : la ligne est "à envoyer" au cloud (sync_status = 1)
      Map<String, Object?> h(Map<String, Object?> m) =>
          {...m, 'created_at': maintenant, 'updated_at': maintenant, 'sync_status': 1};

      // 1. Numérotation
      final numero = await prochainNumero(txn, type, anneeDocument: date.year); // numérotation partagée (numerotation.dart)

      // 2. En-tête
      await txn.insert('documents', h({
        'id': docId,
        'numero': numero,
        'type_doc': type.prefixe,
        'date_doc': dateDoc,
        'tiers_type': 'C',
        'tiers_id': client.id,
        'tiers_nom': client.nom,
        'point_vente_id': AppSettings.instance.pointVenteId,
        'document_source_id': documentSourceId,
        'statut': 'VALIDE',
        'total_ht_brut': totaux.htBrut,
        'remise_globale': totaux.remiseGlobale,
        'total_ht': totaux.ht,
        'total_tva': totaux.tva,
        'timbre': 0, // droit de timbre : à activer dans Paramètres > Taxes
        'total_ttc': totaux.ttc,
        'montant_paye': encaisse,
        'mode_paiement': type.avecPaiement ? paiement.mode.code : null,
        'notes': trace.isEmpty ? null : trace,
        'type_tarif': typeTarif.code,
      }));

      // 3 & 4. Lignes + stock
      var ordre = 0;
      for (final l in lignes) {
        await txn.insert('document_lignes', h({
          'id': nouvelId(),
          'document_id': docId,
          'article_id': l.article.id,
          'designation': l.article.designation,
          'quantite': l.quantite,
          'prix_unitaire_ht': l.prixUnitaireHt,
          // v2 : prix d'achat figé au moment de la vente → bénéfice exact
          'prix_achat_ht': l.prixAchatHt,
          'remise_pct': l.remisePct,
          'taux_tva': l.tauxTva,
          'montant_ht': l.montantHt,
          'montant_tva': l.montantTva,
          'montant_ttc': l.montantTtc,
          'ordre': ordre++,
        }));

        if (effetStock != 0) {
          // Mise à jour ATOMIQUE en SQL (stock = stock ± qté) : pas de risque
          // d'écraser une valeur lue trop tôt.
          await txn.rawUpdate(
            'UPDATE articles SET stock = stock + ?, updated_at = ?, sync_status = 1 WHERE id = ?',
            [effetStock * l.quantite, maintenant, l.article.id],
          );
          final r = await txn.query('articles',
              columns: ['stock'], where: 'id = ?', whereArgs: [l.article.id]);
          final stockApres = (r.first['stock'] as num).toDouble();

          await txn.insert('mouvements_stock', h({
            'id': nouvelId(),
            'article_id': l.article.id,
            'date_mvt': dateDoc,
            'type_doc': type.prefixe,
            'document_id': docId,
            'sens': effetStock,
            'quantite': l.quantite,
            'stock_apres': stockApres,
            'cout_unitaire': l.prixAchatHt,
          }));
        }
      }

      // 5. Paiement (vente : le client paie, sens +1 / avoir-retour : on rembourse, sens −1)
      if (type.avecPaiement && encaisse > 0) {
        final reglementId = nouvelId();
        await txn.insert('reglements', h({
          'id': reglementId,
          'date_reg': dateReg,
          'tiers_type': 'C',
          'tiers_id': client.id,
          'document_id': docId,
          'sens': type.effetCompte,
          'montant': encaisse,
          'mode': paiement.mode.code,
        }));

        // Seules les espèces passent physiquement par la caisse.
        if (paiement.mode == ModePaiement.especes) {
          await txn.insert('mouvements_caisse', h({
            'id': nouvelId(),
            'date_mvt': dateReg,
            'point_vente_id': AppSettings.instance.pointVenteId,
            'sens': type.effetCompte,
            'montant': encaisse,
            'libelle': '${type.libelle} $numero',
            'source_type': 'REGLEMENT',
            'source_id': reglementId,
          }));
        }
      }

      // 6. Solde client : vente → +reste dû ; avoir/retour → −reste dû
      if (type.avecPaiement && !client.estComptoir && resteDu != 0) {
        await txn.rawUpdate(
          'UPDATE clients SET solde = solde + ?, updated_at = ?, sync_status = 1 WHERE id = ?',
          [type.effetCompte * resteDu, maintenant, client.id],
        );
      }

      return DocumentEnregistre(id: docId, numero: numero, date: date);
    });
  }

  // ===========================================================================
  //  MODIFIER UNE VENTE VALIDÉE (sans l'annuler, sans avoir)
  // ===========================================================================
  //  La MÊME vente est corrigée, avec le même numéro, en une seule transaction :
  //   • stock    : seule la différence de quantité est appliquée ;
  //   • solde    : l'ancien reste dû est retiré, le nouveau est ajouté (même si
  //                le client change) ;
  //   • caisse   : seule la différence de paiement est enregistrée, au jour du
  //                paiement choisi (aujourd'hui par défaut) ;
  //   • les anciennes lignes restent en base, masquées (deleted = 1).
  Future<DocumentEnregistre> modifier({
    required VenteAModifier origine,
    required Client client,
    required List<LignePanier> lignes,
    required TotauxPanier totaux,
    required Paiement paiement,
    required TypeTarif typeTarif,
    required DateTime dateVente,
    double gardeEnAvoir = 0, // trop-perçu laissé en crédit au client
  }) async {
    if (lignes.isEmpty) throw Exception('La vente doit garder au moins un article.');
    final aujourdhui = DateTime.now();
    if (dateVente.isAfter(aujourdhui)) throw Exception('La date de la vente est dans le futur.');
    final type = origine.type;
    final paye = paiement.encaisse(totaux.ttc);
    if (client.estComptoir && totaux.ttc - paye > 0.009) {
      throw Exception('Pas de crédit possible pour le client comptoir.');
    }

    final db = await DatabaseHelper.instance.database;
    return db.transaction<DocumentEnregistre>((txn) async {
      final now = maintenantUtc();
      final id = origine.documentId;
      final dateDoc = dateVente.toIso8601String();
      final dateReg = (paiement.date ?? aujourdhui).toIso8601String();
      Map<String, Object?> h(Map<String, Object?> m) =>
          {...m, 'created_at': now, 'updated_at': now, 'sync_status': 1};
      const maj = 'updated_at = ?, sync_status = 1';

      // --- Contrôles, relus DANS la transaction
      final docs = await txn.query('documents', where: 'id = ? AND deleted = 0', whereArgs: [id], limit: 1);
      if (docs.isEmpty) throw Exception('Vente introuvable.');
      final d = docs.first;
      if (d['statut'] != 'VALIDE') throw Exception('Cette vente ne peut plus être modifiée.');
      final ancienTtc = (d['total_ttc'] as num).toDouble();
      if (((d['montant_paye'] as num).toDouble() - origine.dejaPaye).abs() > 0.009) {
        throw Exception('Un paiement a changé entre-temps. Rouvrez la vente puis recommencez.');
      }
      final memeClient = client.id == origine.client.id;
      final base = origine.payePour(client);

      // --- 1. Stock : différence entre nouvelles et anciennes quantités
      final effetStock = d['document_source_id'] != null ? 0 : type.effetStock;
      if (effetStock != 0) {
        final ecart = <String, double>{};
        for (final l in await txn.query('document_lignes', where: 'document_id = ? AND deleted = 0', whereArgs: [id])) {
          final a = l['article_id'] as String?;
          if (a != null) ecart[a] = (ecart[a] ?? 0) - (l['quantite'] as num).toDouble();
        }
        for (final l in lignes) {
          ecart[l.article.id] = (ecart[l.article.id] ?? 0) + l.quantite;
        }
        for (final e in ecart.entries) {
          if (e.value == 0) continue;
          await txn.rawUpdate('UPDATE articles SET stock = stock + ?, $maj WHERE id = ?',
              [effetStock * e.value, now, e.key]);
        }
      }

      // --- 2. Lignes et mouvements de stock de cette vente
      for (final t in ['document_lignes', 'mouvements_stock']) {
        await txn.rawUpdate('UPDATE $t SET deleted = 1, $maj WHERE document_id = ? AND deleted = 0', [now, id]);
      }
      var ordre = 0;
      for (final l in lignes) {
        await txn.insert('document_lignes', h({
          'id': nouvelId(),
          'document_id': id,
          'article_id': l.article.id,
          'designation': l.article.designation,
          'quantite': l.quantite,
          'prix_unitaire_ht': l.prixUnitaireHt,
          'prix_achat_ht': l.prixAchatHt,
          'remise_pct': l.remisePct,
          'taux_tva': l.tauxTva,
          'montant_ht': l.montantHt,
          'montant_tva': l.montantTva,
          'montant_ttc': l.montantTtc,
          'ordre': ordre++,
        }));
        if (effetStock != 0) {
          final r = await txn.query('articles', columns: ['stock'], where: 'id = ?', whereArgs: [l.article.id]);
          await txn.insert('mouvements_stock', h({
            'id': nouvelId(),
            'article_id': l.article.id,
            'date_mvt': dateDoc,
            'type_doc': type.prefixe,
            'document_id': id,
            'sens': effetStock,
            'quantite': l.quantite,
            'stock_apres': (r.first['stock'] as num).toDouble(),
            'cout_unitaire': l.prixAchatHt,
          }));
        }
      }

      // --- 3. En-tête : même vente, même numéro
      final anciennesNotes = (d['notes'] as String?)?.trim() ?? '';
      final trace = 'Modifiée le ${fmtJour(aujourdhui)}'
          '${memeJour(dateVente, origine.date) ? '' : ' (date d\'avant : ${fmtJour(origine.date)})'}';
      await txn.update(
        'documents',
        {
          'date_doc': dateDoc,
          'tiers_id': client.id,
          'tiers_nom': client.nom,
          'total_ht_brut': totaux.htBrut,
          'remise_globale': totaux.remiseGlobale,
          'total_ht': totaux.ht,
          'total_tva': totaux.tva,
          'total_ttc': totaux.ttc,
          'montant_paye': paye,
          'mode_paiement': paiement.mode.code,
          'type_tarif': typeTarif.code,
          'notes': anciennesNotes.contains(trace)
              ? anciennesNotes
              : [if (anciennesNotes.isNotEmpty) anciennesNotes, trace].join(' — '),
          'updated_at': now,
          'sync_status': 1,
        },
        where: 'id = ?',
        whereArgs: [id],
      );

      // --- 4. Soldes : retirer l'ancien reste dû, ajouter le nouveau
      Future<void> solde(String clientId, double variation) async {
        if (clientId == kClientComptoirId || round2(variation) == 0) return;
        await txn.rawUpdate('UPDATE clients SET solde = solde + ?, $maj WHERE id = ?',
            [round2(variation), now, clientId]);
      }

      await solde(origine.client.id, -(ancienTtc - base));
      await solde(client.id, totaux.ttc - paye - gardeEnAvoir);
      if (!memeClient) {
        // Le paiement fait avec cette vente suit le nouveau client
        await txn.rawUpdate('UPDATE reglements SET tiers_id = ?, $maj WHERE document_id = ? AND deleted = 0',
            [client.id, now, id]);
      }

      // --- 5. Caisse : seulement ce qui a changé dans le paiement
      Future<void> argent(int sens, double montant, ModePaiement mode) async {
        if (round2(montant) <= 0) return;
        final regId = nouvelId();
        final libelle = 'Modification ${origine.numero}';
        await txn.insert('reglements', h({
          'id': regId,
          'date_reg': dateReg,
          'tiers_type': 'C',
          'tiers_id': client.id,
          'document_id': id,
          'sens': sens,
          'montant': round2(montant),
          'mode': mode.code,
          'notes': libelle,
        }));
        if (mode == ModePaiement.especes) {
          await txn.insert('mouvements_caisse', h({
            'id': nouvelId(),
            'date_mvt': dateReg,
            'point_vente_id': AppSettings.instance.pointVenteId,
            'sens': sens,
            'montant': round2(montant),
            'libelle': libelle,
            'source_type': 'REGLEMENT',
            'source_id': regId,
          }));
        }
      }

      final ancienMode = origine.modeEffectif;
      final dejaRecu = round2(base - gardeEnAvoir);
      if (paye > 0 && dejaRecu > 0 && paiement.mode != ancienMode) {
        await argent(-1, dejaRecu, ancienMode);
        await argent(1, paye, paiement.mode);
      } else {
        final ecart = round2(paye - dejaRecu);
        await argent(ecart < 0 ? -1 : 1, ecart.abs(), ecart < 0 ? ancienMode : paiement.mode);
        if (ecart == 0 && paiement.date != null) {
          // Même paiement, autre jour : on déplace le paiement d'origine
          final regs = await txn.query('reglements', where: 'document_id = ? AND deleted = 0', whereArgs: [id]);
          if (regs.length != 1) {
            if (paye > 0) throw Exception('Cette vente a plusieurs paiements : leur date ne peut pas être changée ici.');
          } else {
            await txn.rawUpdate('UPDATE reglements SET date_reg = ?, $maj WHERE id = ?', [dateReg, now, regs.first['id']]);
            await txn.rawUpdate(
                "UPDATE mouvements_caisse SET date_mvt = ?, $maj WHERE source_type = 'REGLEMENT' AND source_id = ? AND deleted = 0",
                [dateReg, now, regs.first['id']]);
          }
        }
      }
      return DocumentEnregistre(id: id, numero: origine.numero, date: dateVente);
    });
  }
}
