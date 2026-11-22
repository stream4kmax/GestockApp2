// =============================================================================
//  Tâche 4 — Actions « Modifier » / « Annuler » sur une vente ou un règlement
// =============================================================================
//  Utilisées depuis : la fiche d'un document, l'historique des ventes (appui
//  long sur une ligne) et l'historique des règlements.
//
//  « Modifier une vente » = Annuler (avoir automatique, stock réintégré)
//  PUIS ouvrir le point de vente pré-rempli avec les mêmes lignes : on corrige
//  et on ré-encaisse. Ainsi chaque modification laisse une trace.
// =============================================================================

import 'package:flutter/material.dart';

import 'package:gestock_pos/core/constants/app_constants.dart';
import 'package:gestock_pos/core/constants/type_tarif.dart';
import 'package:gestock_pos/core/theme/app_colors.dart';
import 'package:gestock_pos/core/utils/formatters.dart';
import 'package:gestock_pos/core/widgets/communs.dart';
import 'package:gestock_pos/core/database/database_helper.dart';
import 'package:gestock_pos/data/repositories/annulation_repository.dart';
import 'package:gestock_pos/data/repositories/client_repository.dart';
import 'package:gestock_pos/data/repositories/document_repository.dart';
import 'package:gestock_pos/data/repositories/fournisseur_repository.dart';
import 'package:gestock_pos/data/repositories/tresorerie_repository.dart';
import 'package:gestock_pos/features/tresorerie/reglement_sheet.dart';
import 'package:gestock_pos/features/vente/pos_page.dart';

// =============================================================================
//  VENTES
// =============================================================================

/// Menu d'actions d'une vente (appui long dans l'historique).
/// Renvoie true si quelque chose a changé (la liste doit se recharger).
Future<bool> menuActionsVente(BuildContext context, DocumentResume d) async {
  if (!AnnulationRepository.venteAnnulable(d.type.prefixe, d.statut)) {
    afficherMessage(context, d.estAnnule ? 'Cette vente est déjà annulée.' : 'Ce document ne peut pas être modifié.',
        erreur: true);
    return false;
  }
  final choix = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(title: Text(d.numero, style: const TextStyle(fontWeight: FontWeight.w800)), subtitle: Text(d.type.libelle)),
        ListTile(
          leading: const Icon(Icons.edit, color: AppColors.vente),
          title: const Text('Modifier'),
          subtitle: const Text('Annule la vente puis rouvre le point de vente pré-rempli'),
          onTap: () => Navigator.pop(ctx, 'modifier'),
        ),
        ListTile(
          leading: const Icon(Icons.cancel, color: AppColors.supprimer),
          title: const Text('Annuler la vente', style: TextStyle(color: AppColors.supprimer)),
          subtitle: const Text('Avoir automatique, stock réintégré, solde recalculé'),
          onTap: () => Navigator.pop(ctx, 'annuler'),
        ),
      ]),
    ),
  );
  if (!context.mounted || choix == null) return false;
  return choix == 'modifier' ? modifierVente(context, d) : annulerVente(context, d);
}

/// Boîte de confirmation de l'annulation (motif + remboursement ou avoir).
/// Renvoie (mode, motif) ou null si l'utilisateur renonce.
Future<(ModeRemboursement, String)?> _demanderAnnulation(BuildContext context, DocumentResume d,
    {required String titre}) async {
  final comptoir = d.tiersId == null || d.tiersId == kClientComptoirId;
  final motif = TextEditingController();
  var mode = ModeRemboursement.rembourser;

  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        icon: const Icon(Icons.cancel, color: AppColors.supprimer, size: 44),
        title: Text(titre, textAlign: TextAlign.center),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('${d.numero} · ${fmtMonnaie(d.totalTtc)}', style: const TextStyle(fontWeight: FontWeight.w800)),
            Text('Payé : ${fmtMonnaie(d.montantPaye)}'),
            const SizedBox(height: 8),
            const Text('• Un avoir sera créé automatiquement\n• Le stock des articles sera réintégré',
                style: TextStyle(fontSize: 13, color: AppColors.texteSecondaire)),
            if (d.montantPaye > 0 && !comptoir) ...[
              const SizedBox(height: 10),
              const Text('Montant déjà payé :', style: TextStyle(fontWeight: FontWeight.w700)),
              RadioListTile<ModeRemboursement>(
                contentPadding: EdgeInsets.zero,
                value: ModeRemboursement.rembourser,
                groupValue: mode,
                onChanged: (v) => setState(() => mode = v!),
                title: Text('Rembourser ${fmtMonnaie(d.montantPaye)} au client'),
              ),
              RadioListTile<ModeRemboursement>(
                contentPadding: EdgeInsets.zero,
                value: ModeRemboursement.garderEnAvoir,
                groupValue: mode,
                onChanged: (v) => setState(() => mode = v!),
                title: const Text('Garder en avoir (crédit en faveur du client)'),
              ),
            ] else if (d.montantPaye > 0)
              Text('${fmtMonnaie(d.montantPaye)} sera remboursé au client (sortie de caisse).',
                  style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.supprimer)),
            const SizedBox(height: 8),
            TextField(controller: motif, decoration: const InputDecoration(labelText: 'Motif (facultatif)')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Retour')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.supprimer),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Confirmer l\'annulation'),
          ),
        ],
      ),
    ),
  );
  if (ok != true) return null;
  return (mode, motif.text);
}

/// Annule une vente. Renvoie true si l'annulation a eu lieu.
Future<bool> annulerVente(BuildContext context, DocumentResume d) async {
  final reponse = await _demanderAnnulation(context, d, titre: 'Annuler cette vente ?');
  if (reponse == null || !context.mounted) return false;
  try {
    final avoir = await AnnulationRepository().annulerVente(documentId: d.id, mode: reponse.$1, motif: reponse.$2);
    if (context.mounted) afficherMessage(context, 'Vente annulée — avoir $avoir créé, stock réintégré');
    return true;
  } catch (e) {
    if (context.mounted) afficherMessage(context, '$e'.replaceFirst('Exception: ', ''), erreur: true);
    return false;
  }
}

/// Modifier = annuler puis rouvrir le POS pré-rempli.
Future<bool> modifierVente(BuildContext context, DocumentResume d) async {
  final lignes = await DocumentRepository().lignesDetail(d.id);
  if (!context.mounted) return false;
  final reponse = await _demanderAnnulation(context, d, titre: 'Modifier cette vente ?\n(elle sera annulée puis ressaisie)');
  if (reponse == null || !context.mounted) return false;
  try {
    await AnnulationRepository().annulerVente(documentId: d.id, mode: reponse.$1, motif: 'Modification ${reponse.$2}'.trim());
  } catch (e) {
    if (context.mounted) afficherMessage(context, '$e'.replaceFirst('Exception: ', ''), erreur: true);
    return false;
  }
  if (!context.mounted) return true;
  final db = await DatabaseHelper.instance.database;
  final t = await db.query('documents', columns: ['type_tarif'], where: 'id = ?', whereArgs: [d.id], limit: 1);
  if (!context.mounted) return true;
  await Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => PosPage(
        type: d.type,
        clientInitialId: d.tiersId,
        lignesInitiales: lignes,
        tarifInitial: t.isEmpty ? null : TypeTarif.depuisCode(t.first['type_tarif'] as String?),
      ),
    ),
  );
  return true;
}

// =============================================================================
//  RÈGLEMENTS
// =============================================================================

/// Menu d'actions d'un règlement de l'historique. Renvoie true si modifié.
Future<bool> menuActionsReglement(BuildContext context, Reglement r) async {
  if (r.estAnnule || r.estAnnulation || r.tiersId == null) {
    afficherMessage(context, r.estAnnulation ? 'Ceci est une annulation : elle ne peut pas être annulée.' : 'Règlement déjà annulé.',
        erreur: true);
    return false;
  }
  final choix = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(
          title: Text('${r.tiersNom} · ${fmtMonnaie(r.montant)}', style: const TextStyle(fontWeight: FontWeight.w800)),
          subtitle: Text('${r.modeLibelle} · ${fmtDate(r.date)}'),
        ),
        ListTile(
          leading: const Icon(Icons.edit, color: AppColors.vente),
          title: const Text('Modifier'),
          subtitle: const Text('Annule ce règlement puis en saisit un nouveau'),
          onTap: () => Navigator.pop(ctx, 'modifier'),
        ),
        ListTile(
          leading: const Icon(Icons.cancel, color: AppColors.supprimer),
          title: const Text('Annuler le règlement', style: TextStyle(color: AppColors.supprimer)),
          subtitle: const Text('Contre-écriture, caisse et solde réajustés'),
          onTap: () => Navigator.pop(ctx, 'annuler'),
        ),
      ]),
    ),
  );
  if (choix == null || !context.mounted) return false;

  final motif = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(choix == 'modifier' ? 'Modifier ce règlement ?' : 'Annuler ce règlement ?'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('${fmtMonnaie(r.montant)} — ${r.tiersNom}'),
        const SizedBox(height: 10),
        TextField(controller: motif, decoration: const InputDecoration(labelText: 'Motif (facultatif)')),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Retour')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.supprimer),
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Confirmer'),
        ),
      ],
    ),
  );
  if (ok != true || !context.mounted) return false;

  try {
    await AnnulationRepository().annulerReglement(reglementId: r.id, motif: motif.text);
  } catch (e) {
    if (context.mounted) afficherMessage(context, '$e'.replaceFirst('Exception: ', ''), erreur: true);
    return false;
  }
  if (!context.mounted) return true;
  afficherMessage(context, 'Règlement annulé — caisse et solde réajustés');

  if (choix == 'modifier') {
    // Nouveau règlement pré-rempli avec le même montant
    final client = r.tiersType == 'C';
    final solde = client
        ? (await ClientRepository().parId(r.tiersId!))?.solde ?? 0.0
        : (await FournisseurRepository().parId(r.tiersId!))?.solde ?? 0.0;
    if (!context.mounted) return true;
    await ReglementSheet.ouvrir(context,
        tiersType: r.tiersType ?? 'C', tiersId: r.tiersId!, tiersNom: r.tiersNom, solde: solde, montantSuggere: r.montant);
  }
  return true;
}
