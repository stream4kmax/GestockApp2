// =============================================================================
//  DatabaseHelper — accès unique à la base SQLite
// =============================================================================
//  Patron "Singleton" : une seule connexion ouverte pour toute l'application.
//  Utilisation : final db = await DatabaseHelper.instance.database;
// =============================================================================

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'package:gestock_pos/core/constants/app_constants.dart';
import 'package:gestock_pos/core/database/database_schema.dart';
import 'package:gestock_pos/core/database/database_seed.dart';

class DatabaseHelper {
  DatabaseHelper._(); // constructeur privé : empêche "new DatabaseHelper()"
  static final DatabaseHelper instance = DatabaseHelper._();

  static const String _nomFichier = 'gestock.db';

  /// Incrémenter ce numéro à chaque modification du schéma, puis écrire la
  /// migration correspondante dans _onUpgrade (ne jamais modifier onCreate seul,
  /// sinon les utilisateurs existants n'auraient pas les nouvelles colonnes).
  static const int _version = 4; // v4 : ventes annulées masquées · v2 : prix de gros, fournisseurs, bénéfice · v3 : index (Tâche 7)

  Database? _db;

  /// Ouvre la base au premier appel, puis renvoie toujours la même instance.
  Future<Database> get database async => _db ??= await _ouvrir();

  Future<Database> _ouvrir() async {
    final dossier = await getDatabasesPath(); // /data/data/<app>/databases
    final chemin = p.join(dossier, _nomFichier);

    return openDatabase(
      chemin,
      version: _version,
      // Active les clés étrangères (désactivées par défaut dans SQLite).
      onConfigure: (db) async => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
  }

  /// Appelé UNE SEULE FOIS, au tout premier lancement de l'application.
  Future<void> _onCreate(Database db, int version) async {
    // Un "batch" exécute toutes les requêtes en une seule transaction : rapide
    // et atomique (soit tout est créé, soit rien).
    final batch = db.batch();
    for (final sql in DatabaseSchema.createStatements) {
      batch.execute(sql);
    }
    // Tâche 7 : index de performance
    for (final sql in DatabaseSchema.indexV3) {
      batch.execute(sql);
    }
    await batch.commit(noResult: true);

    // Données de départ : société, TVA, client comptoir, articles de démo…
    await DatabaseSeed.inserer(db);
  }

  /// Migrations entre versions. Exemple pour une future version 2 :
  ///   if (oldVersion < 2) {
  ///     await db.execute('ALTER TABLE articles ADD COLUMN emplacement TEXT');
  ///   }
  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      final batch = db.batch();
      for (final sql in DatabaseSchema.migrationV2) {
        batch.execute(sql);
      }
      await batch.commit(noResult: true);
      // Fournisseurs de démonstration (seulement si la table est vide)
      await DatabaseSeed.fournisseursDemo(db);
    }
    if (oldVersion < 3) {
      // Tâche 7 : uniquement des index (aucune donnée ni structure de table modifiée)
      final batch = db.batch();
      for (final sql in DatabaseSchema.indexV3) {
        batch.execute(sql);
      }
      await batch.commit(noResult: true);
    }
    if (oldVersion < 4) await masquerVentesAnnulees(db);
    // if (oldVersion < 5) { ... prochaine migration ... }
  }

  /// v4 : avant, annuler une vente créait un avoir. Ces couples « vente annulée +
  /// avoir » sont masqués (jamais effacés). Le stock, les soldes et la caisse sont
  /// déjà justes : ils ne changent pas.
  static Future<void> masquerVentesAnnulees(DatabaseExecutor db) async {
    final now = DateTime.now().toUtc().toIso8601String();
    const maj = 'updated_at = ?, sync_status = 1';
    final couples = await db.rawQuery('''
      SELECT v.id AS vente, a.id AS avoir FROM documents v
      JOIN documents a ON a.document_source_id = v.id AND a.type_doc = 'AV' AND a.deleted = 0
      WHERE v.statut = 'ANNULE' AND v.deleted = 0 AND v.type_doc IN ('VC','BL','FV')
    ''');
    for (final c in couples) {
      final ids = [c['vente'], c['avoir']];
      await db.rawUpdate('UPDATE documents SET deleted = 1, $maj WHERE id IN (?, ?)', [now, ...ids]);
      await db.rawUpdate('UPDATE mouvements_stock SET deleted = 1, $maj WHERE document_id IN (?, ?)', [now, ...ids]);
      // Payée puis remboursée : les deux écritures s'annulent, elles quittent la fiche du client
      final r = await db.rawQuery(
          'SELECT COALESCE(SUM(sens * montant), 0) AS net FROM reglements WHERE deleted = 0 AND document_id IN (?, ?)', ids);
      if ((r.first['net'] as num).abs() < 0.01) {
        await db.rawUpdate("UPDATE reglements SET tiers_id = '$kClientComptoirId', $maj "
            'WHERE deleted = 0 AND document_id IN (?, ?)', [now, ...ids]);
      }
    }
  }

  /// Ferme la base (utile pour les tests ou une restauration de sauvegarde).
  Future<void> fermer() async {
    await _db?.close();
    _db = null;
  }
}
