import 'package:flutter_test/flutter_test.dart';
import 'package:gestock_pos/core/constants/mode_paiement.dart';
import 'package:gestock_pos/core/constants/type_document.dart';
import 'package:gestock_pos/core/database/database_helper.dart';
import 'package:gestock_pos/data/models/paiement.dart';
import 'package:gestock_pos/data/repositories/annulation_repository.dart';
import 'package:gestock_pos/data/repositories/article_repository.dart';
import 'package:gestock_pos/data/repositories/dashboard_repository.dart';
import 'package:gestock_pos/data/repositories/document_repository.dart';
import 'package:gestock_pos/data/repositories/vente_repository.dart';
import 'package:gestock_pos/features/vente/cart_provider.dart';

import 'base.dart';

Future<StatsPeriode> stats(DateTime d) {
  final (a, b) = jour(d);
  return DashboardRepository().stats(a, b);
}

/// Ouvre la vente comme l'écran « Modifier », applique [changer], enregistre.
Future<void> modifier(String id, Paiement p,
    {Future<void> Function(CartProvider)? changer, DateTime? date, double garde = 0}) async {
  final v = await DocumentRepository().pourModification(id);
  final cart = CartProvider(controleStock: true)..chargerVente(v);
  if (changer != null) await changer(cart);
  await VenteRepository().modifier(
      origine: v, client: cart.client!, lignes: cart.lignes, totaux: cart.totaux, paiement: p,
      typeTarif: cart.tarif, dateVente: date ?? v.date, gardeEnAvoir: garde);
}

/// Ni document ni règlement visible pour ce client.
Future<void> sansTrace(String c) async {
  expect(await DocumentRepository().lister(types: TypeDocument.values, inclureAnnules: true), isEmpty);
  expect(await DocumentRepository().derniersDuClient(c), isEmpty);
  expect(await nombre('SELECT COUNT(*) FROM reglements WHERE deleted = 0 AND tiers_id = ?', [c]), 0);
}

void main() {
  setUp(baseNeuve);

  test('vente oubliée : comptée au jour choisi, argent au jour du paiement', () async {
    await vendre('A', {'P1': 2}, especes(200), date: ilYA(3));
    expect((await stats(ilYA(3))).chiffreAffairesTtc, 200);
    expect((await stats(ilYA(3))).benefice, 80);
    expect((await stats(ilYA(0))).chiffreAffairesTtc, 0);
    expect(await caisse(ilYA(3)), 0);
    expect(await caisse(ilYA(0)), 200);
  });

  test('vente dans le futur refusée', () async {
    expect(vendre('A', {'P1': 1}, Paiement.aucun, date: ilYA(-1)), throwsException);
  });

  test('modifier : même vente, même numéro, aucun avoir ; stock, solde et caisse suivent', () async {
    final v = await vendre('A', {'P1': 2}, especes(200, date: ilYA(3)), date: ilYA(3));
    expect(await caisse(ilYA(3)), 200);
    await modifier(v.id, especes(400), date: ilYA(5), changer: (c) async {
      c.supprimer('P1');
      expect(c.ajouter((await ArticleRepository().parId('P2'))!, quantite: 3), isNull);
    });
    expect(await stock('P1'), 10);
    expect(await stock('P2'), 7);
    expect(await solde('A'), 200); // 600 − 400
    expect(await caisse(ilYA(3)), 200); // journée déjà comptée : inchangée
    expect(await caisse(ilYA(0)), 200); // seulement la différence
    expect(await nombre('SELECT COUNT(*) FROM documents'), 1);
    final d = (await DocumentRepository().parId(v.id))!;
    expect((d.numero, d.statut, d.totalTtc, d.montantPaye), (v.numero, 'VALIDE', 600, 400));
    expect((await stats(ilYA(3))).chiffreAffairesTtc, 0);
    expect((await stats(ilYA(5))).chiffreAffairesTtc, 600);
    expect((await stats(ilYA(5))).benefice, 150);
    // Le journal de stock correspond au stock réel
    expect(await nombre("SELECT SUM(sens * quantite) FROM mouvements_stock WHERE deleted = 0 AND article_id = 'P2'"), -3);
    expect(await nombre("SELECT COUNT(*) FROM mouvements_stock WHERE deleted = 0 AND article_id = 'P1'"), 0);
  });

  test('changer seulement la date garde prix, remise, bénéfice, solde et caisse', () async {
    final v = await vendre('A', {'P1': 3}, Paiement.aucun, remise: 7);
    final db = await DatabaseHelper.instance.database;
    await db.rawUpdate("UPDATE articles SET prix_achat_ht = 90, prix_vente_ht = 500 WHERE id = 'P1'");
    final avant = await stats(ilYA(0));
    await modifier(v.id, Paiement.aucun, date: ilYA(2));
    final apres = await stats(ilYA(2));
    expect(apres.chiffreAffairesTtc, avant.chiffreAffairesTtc);
    expect(apres.benefice, avant.benefice);
    expect(await solde('A'), 279);
    expect(await stock('P1'), 7);
    expect(await nombre('SELECT COUNT(*) FROM reglements'), 0);
  });

  test('vente vidant le stock : la quantité d\'origine reste disponible, pas plus', () async {
    final v = await vendre('A', {'P1': 10}, Paiement.aucun);
    await modifier(v.id, Paiement.aucun, changer: (c) async {
      expect(c.modifierQuantite('P1', 11), isNotNull);
      expect(c.modifierQuantite('P1', 9), isNull);
    });
    expect(await stock('P1'), 1);
    expect(await solde('A'), 900);
  });

  test('moins payé : retiré de la caisse, ou gardé en avoir', () async {
    final v = await vendre('A', {'P1': 2}, especes(200));
    await modifier(v.id, especes(100), changer: (c) async => c.modifierQuantite('P1', 1));
    expect(await caisse(ilYA(0)), 100);
    expect(await solde('A'), 0);

    final w = await vendre('B', {'P1': 2}, especes(200));
    await modifier(w.id, especes(100), garde: 100, changer: (c) async => c.modifierQuantite('P1', 1));
    expect(await caisse(ilYA(0)), 300);
    expect(await solde('B'), -100);
  });

  test('changer de client déplace la dette et le paiement', () async {
    final v = await vendre('A', {'P1': 2}, especes(50));
    expect(await solde('A'), 150);
    final b = await client('B');
    await modifier(v.id, especes(50), changer: (c) async => c.definirClient(b, garderPrix: true));
    expect(await solde('A'), 0);
    expect(await solde('B'), 150);
    expect(await caisse(ilYA(0)), 50);
    expect(await nombre("SELECT COUNT(*) FROM reglements WHERE tiers_id = 'B'"), 1);
  });

  test('changer le mode de paiement corrige la caisse', () async {
    final v = await vendre('A', {'P1': 2}, especes(200));
    await modifier(v.id, const Paiement(mode: ModePaiement.cheque, montantRecu: 200));
    expect(await caisse(ilYA(0)), 0);
    expect(await solde('A'), 0);
  });

  test('changer seulement le jour du paiement déplace la caisse', () async {
    final v = await vendre('A', {'P1': 2}, especes(200), date: ilYA(4));
    await modifier(v.id, especes(200, date: ilYA(4)));
    expect(await caisse(ilYA(0)), 0);
    expect(await caisse(ilYA(4)), 200);
  });

  test('modifier plusieurs fois puis annuler remet tout à zéro', () async {
    final v = await vendre('A', {'P1': 2}, especes(50));
    await modifier(v.id, especes(80), changer: (c) async => c.modifierQuantite('P1', 5));
    await modifier(v.id, especes(80), changer: (c) async => c.modifierQuantite('P1', 1));
    expect(await stock('P1'), 9);
    expect(await solde('A'), 20);
    await AnnulationRepository().annulerVente(documentId: v.id, mode: ModeRemboursement.rembourser);
    expect(await stock('P1'), 10);
    expect(await solde('A'), 0);
    expect(await caisse(ilYA(0)), 0);
    expect(() => DocumentRepository().pourModification(v.id), throwsException);
    await sansTrace('A');
  });

  test('annuler une vente à crédit : stock remis, aucun avoir, aucune trace', () async {
    final v = await vendre('A', {'P1': 2}, Paiement.aucun, date: ilYA(3));
    await AnnulationRepository().annulerVente(documentId: v.id, mode: ModeRemboursement.rembourser);
    expect(await stock('P1'), 10);
    expect(await solde('A'), 0);
    expect((await stats(ilYA(3))).chiffreAffairesTtc, 0);
    expect(await nombre('SELECT COUNT(*) FROM documents'), 1); // aucun avoir créé
    expect(await nombre('SELECT COUNT(*) FROM mouvements_stock WHERE deleted = 0'), 0);
    await sansTrace('A');
    await expectLater(
        AnnulationRepository().annulerVente(documentId: v.id, mode: ModeRemboursement.rembourser), throwsException);
    expect(await stock('P1'), 10);
  });

  test('annuler une vente payée un autre jour : l\'argent sort aujourd\'hui', () async {
    final v = await vendre('A', {'P1': 2}, especes(200, date: ilYA(3)), date: ilYA(3));
    await AnnulationRepository().annulerVente(documentId: v.id, mode: ModeRemboursement.rembourser);
    expect(await caisse(ilYA(3)), 200);
    expect(await caisse(ilYA(0)), -200);
    expect(await solde('A'), 0);
    await sansTrace('A');
  });

  test('annuler en gardant le crédit : il paie les autres ventes', () async {
    final v = await vendre('A', {'P1': 2}, especes(200));
    final w = await vendre('A', {'P1': 1}, Paiement.aucun);
    await AnnulationRepository().annulerVente(documentId: v.id, mode: ModeRemboursement.garderEnAvoir);
    expect(await caisse(ilYA(0)), 200);
    expect(await solde('A'), -100);
    expect((await DocumentRepository().parId(w.id))!.montantPaye, 100);
  });

  test('anciennes annulations avec avoir : masquées sans changer stock, solde ni caisse', () async {
    final v = await vendre('A', {'P1': 2}, especes(200));
    final db = await DatabaseHelper.instance.database;
    // Reproduit l'ancienne annulation : avoir lié, remboursement, stock et statut
    final doc = Map<String, Object?>.from((await db.query('documents')).first)
      ..addAll({'id': 'AV1', 'numero': 'AV-1', 'type_doc': 'AV', 'document_source_id': v.id});
    await db.insert('documents', doc);
    final reg = Map<String, Object?>.from((await db.query('reglements')).first)
      ..addAll({'id': 'R1', 'document_id': 'AV1', 'sens': -1});
    await db.insert('reglements', reg);
    await db.update('documents', {'statut': 'ANNULE'}, where: 'id = ?', whereArgs: [v.id]);
    final w = await vendre('A', {'P1': 1}, Paiement.aucun);
    final avant = (await stock('P1'), await solde('A'), await caisse(ilYA(0)));
    await DatabaseHelper.masquerVentesAnnulees(db);
    expect((await stock('P1'), await solde('A'), await caisse(ilYA(0))), avant);
    final liste = await DocumentRepository().lister(types: TypeDocument.values, inclureAnnules: true);
    expect(liste.map((d) => d.id), [w.id]); // les vraies ventes restent
    expect(await nombre("SELECT COUNT(*) FROM reglements WHERE deleted = 0 AND tiers_id = 'A'"), 0);
  });

  test('en cas d\'erreur, rien ne change', () async {
    final v = await vendre('A', {'P1': 2}, Paiement.aucun);
    await expectLater(modifier(v.id, Paiement.aucun, date: ilYA(-1)), throwsException);
    await expectLater(modifier(v.id, Paiement.aucun, changer: (c) async => c.supprimer('P1')), throwsException);
    expect(await stock('P1'), 8);
    expect(await solde('A'), 200);
  });
}
