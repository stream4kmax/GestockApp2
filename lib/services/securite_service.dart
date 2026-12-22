// =============================================================================
//  SecuriteService — mot de passe de l'app et code de récupération
// =============================================================================
//  • Rien n'est stocké en clair : on garde une empreinte SHA-256 avec un sel.
//  • Le code de récupération (ex. ABCD-EFGH-…) n'est affiché qu'UNE fois,
//    à la création. Seule son empreinte est gardée.
//  • Stockage : table locale `parametres` (clé / valeur).
// =============================================================================

import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/widgets.dart';
import 'package:sqflite/sqflite.dart';

import 'package:gestock_pos/core/database/database_helper.dart';

class SecuriteService {
  SecuriteService._();
  static final SecuriteService instance = SecuriteService._();

  static const _cleHash = 'securite_mdp_hash';
  static const _cleSel = 'securite_mdp_sel';
  static const _cleRecupHash = 'securite_recup_hash';
  static const _cleRecupSel = 'securite_recup_sel';

  // Caractères sans ambiguïté (pas de 0/O, 1/I) pour pouvoir recopier le code
  static const _alphabet = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';

  final _rand = Random.secure();

  /// true = l'écran de verrouillage couvre l'app. Écouté par main.dart.
  final ValueNotifier<bool> verrouille = ValueNotifier<bool>(false);

  Future<String?> _lire(String cle) async {
    final db = await DatabaseHelper.instance.database;
    final r = await db.query('parametres', where: 'cle = ?', whereArgs: [cle], limit: 1);
    if (r.isEmpty) return null;
    final v = r.first['valeur'] as String?;
    return (v == null || v.isEmpty) ? null : v;
  }

  Future<void> _ecrire(String cle, String valeur) async {
    final db = await DatabaseHelper.instance.database;
    await db.delete('parametres', where: 'cle = ?', whereArgs: [cle]);
    await db.insert('parametres', {'cle': cle, 'valeur': valeur});
  }

  String _sel() =>
      List.generate(16, (_) => _rand.nextInt(256).toRadixString(16).padLeft(2, '0')).join();

  String _empreinte(String sel, String texte) =>
      sha256.convert(utf8.encode('$sel|$texte')).toString();

  /// Code sans tirets ni espaces, en majuscules (pour comparer ce que l'utilisateur tape).
  String _normaliser(String code) => code.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');

  String _nouveauCode() {
    String bloc() => List.generate(4, (_) => _alphabet[_rand.nextInt(_alphabet.length)]).join();
    return '${bloc()}-${bloc()}-${bloc()}-${bloc()}';
  }

  /// Vrai si un mot de passe est défini (l'écran de verrouillage s'affiche alors).
  Future<bool> get actif async => await _lire(_cleHash) != null;

  /// Crée ou remplace le mot de passe. Renvoie le NOUVEAU code de récupération,
  /// à afficher une seule fois.
  Future<String> definirMotDePasse(String mdp) async {
    final sel = _sel();
    await _ecrire(_cleSel, sel);
    await _ecrire(_cleHash, _empreinte(sel, mdp));

    final code = _nouveauCode();
    final selRecup = _sel();
    await _ecrire(_cleRecupSel, selRecup);
    await _ecrire(_cleRecupHash, _empreinte(selRecup, _normaliser(code)));
    return code;
  }

  /// Vrai si le mot de passe est bon. Sans mot de passe défini, renvoie vrai.
  Future<bool> verifierMotDePasse(String mdp) async {
    final sel = await _lire(_cleSel);
    final h = await _lire(_cleHash);
    if (sel == null || h == null) return true;
    return _empreinte(sel, mdp) == h;
  }

  /// Vrai si le code de récupération est bon.
  Future<bool> verifierCodeRecuperation(String code) async {
    final sel = await _lire(_cleRecupSel);
    final h = await _lire(_cleRecupHash);
    if (sel == null || h == null) return false;
    return _empreinte(sel, _normaliser(code)) == h;
  }

  /// Supprime le mot de passe et le code de récupération.
  Future<void> supprimerMotDePasse() async {
    final db = await DatabaseHelper.instance.database;
    for (final c in [_cleHash, _cleSel, _cleRecupHash, _cleRecupSel]) {
      await db.delete('parametres', where: 'cle = ?', whereArgs: [c]);
    }
  }
}

/// Verrouille l'app quand elle passe en arrière-plan (la prochaine ouverture demande le mot de passe).
class VerrouAuRetour with WidgetsBindingObserver {
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      SecuriteService.instance.actif.then((a) {
        if (a) SecuriteService.instance.verrouille.value = true;
      });
    }
  }
}
