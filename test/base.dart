import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestock_pos/core/constants/mode_paiement.dart';
import 'package:gestock_pos/core/constants/type_document.dart';
import 'package:gestock_pos/core/database/database_helper.dart';
import 'package:gestock_pos/core/settings/app_settings.dart';
import 'package:gestock_pos/core/utils/ids.dart';
import 'package:gestock_pos/data/models/client.dart';
import 'package:gestock_pos/data/models/paiement.dart';
import 'package:gestock_pos/data/repositories/article_repository.dart';
import 'package:gestock_pos/data/repositories/client_repository.dart';
import 'package:gestock_pos/data/repositories/vente_repository.dart';
import 'package:gestock_pos/features/vente/cart_provider.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Base neuve : clients A et B, articles P1 (achat 60, vente 100) et P2 (achat 150, vente 200), sans TVA.
Future<void> baseNeuve() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('fr_FR');
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfiNoIsolate;
  await DatabaseHelper.instance.fermer();
  final dossier = await Directory.systemTemp.createTemp('gestock');
  await databaseFactory.setDatabasesPath(dossier.path);
  final db = await DatabaseHelper.instance.database;
  await AppSettings.instance.charger();
  final now = maintenantUtc();
  for (final c in ['A', 'B']) {
    await db.insert('clients', {'id': c, 'nom': 'Client $c', 'created_at': now, 'updated_at': now});
  }
  for (final (id, achat, vente) in [('P1', 60.0, 100.0), ('P2', 150.0, 200.0)]) {
    await db.insert('articles', {
      'id': id, 'code': id, 'designation': 'Article $id', 'prix_achat_ht': achat, 'prix_vente_ht': vente,
      'taux_tva': 0, 'stock': 10, 'created_at': now, 'updated_at': now,
    });
  }
}

DateTime ilYA(int jours) {
  final n = DateTime.now();
  return jours == 0 ? n : DateTime(n.year, n.month, n.day - jours, 12);
}

(DateTime, DateTime) jour(DateTime d) => (DateTime(d.year, d.month, d.day), DateTime(d.year, d.month, d.day + 1));

Paiement especes(double m, {DateTime? date}) => Paiement(mode: ModePaiement.especes, montantRecu: m, date: date);

Future<double> nombre(String sql, [List<Object?> args = const []]) async {
  final db = await DatabaseHelper.instance.database;
  return ((await db.rawQuery(sql, args)).first.values.first as num? ?? 0).toDouble();
}

Future<double> stock(String id) => nombre('SELECT stock FROM articles WHERE id = ?', [id]);
Future<double> solde(String id) => nombre('SELECT solde FROM clients WHERE id = ?', [id]);
Future<double> caisse(DateTime d) {
  final (a, b) = jour(d);
  return nombre('SELECT SUM(sens * montant) FROM mouvements_caisse WHERE deleted = 0 AND date_mvt >= ? AND date_mvt < ?',
      [a.toIso8601String(), b.toIso8601String()]);
}

Future<Client> client(String id) async => (await ClientRepository().parId(id))!;

Future<DocumentEnregistre> vendre(String clientId, Map<String, double> articles, Paiement p,
    {DateTime? date, double remise = 0}) async {
  final cart = CartProvider(controleStock: true)..definirClient(await client(clientId));
  for (final e in articles.entries) {
    expect(cart.ajouter((await ArticleRepository().parId(e.key))!, quantite: e.value), isNull);
  }
  cart.definirRemiseGlobale(remise);
  return VenteRepository().enregistrer(
      type: TypeDocument.venteComptoir, client: cart.client!, lignes: cart.lignes, totaux: cart.totaux,
      paiement: p, dateVente: date);
}
