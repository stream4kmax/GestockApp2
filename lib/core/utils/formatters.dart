// Outils de formatage et de calcul utilisés partout dans l'application.

import 'package:intl/intl.dart';

/// Format monétaire : 1 234,50 DA
final NumberFormat _monnaie =
    NumberFormat.currency(locale: 'fr_FR', symbol: 'DA', decimalDigits: 2);

/// Format quantité : 3 / 2,5 / 0,125 (jusqu'à 3 décimales, pour le vrac en kg)
final NumberFormat _quantite = NumberFormat('#,##0.###', 'fr_FR');

String fmtMonnaie(num valeur) => _monnaie.format(valeur);
String fmtQte(num valeur) => _quantite.format(valeur);

/// Stock affiché dans les listes : 2 décimales au plus (la valeur exacte est gardée en base).
final NumberFormat _stock = NumberFormat('#,##0.##', 'fr_FR');
String fmtStock(num valeur) => _stock.format(valeur);
String fmtDate(DateTime d) => DateFormat('dd/MM/yyyy HH:mm', 'fr_FR').format(d);

/// Date seule, sans l'heure : 16/12/2026
String fmtJour(DateTime d) => DateFormat('dd/MM/yyyy', 'fr_FR').format(d);

bool memeJour(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

/// Le jour choisi dans un calendrier, avec l'heure de [heure]. Jamais dans le futur.
DateTime jourAvecHeure(DateTime jour, DateTime heure) {
  final d = DateTime(jour.year, jour.month, jour.day, heure.hour, heure.minute, heure.second);
  final maintenant = DateTime.now();
  return d.isAfter(maintenant) ? maintenant : d;
}

/// Arrondi commercial à 2 décimales.
///
/// Remarque : on stocke les montants en REAL (double) pour rester simple.
/// Pour une rigueur comptable absolue, on peut stocker des centimes en
/// INTEGER ; il suffira de changer ce helper et les modèles.
double round2(num v) => (v * 100).roundToDouble() / 100;

/// Convertit une saisie utilisateur en nombre (Tâche 2 : décimales).
/// Accepte toutes les écritures courantes en Algérie :
///   "10,5"  "10.5"  "1500,50"  "1 500,50"  "1.500,50"  "1,500.50"  "15 000 DA"
/// Règles :
///   • espaces (y compris insécables), "DA" et "%" sont ignorés ;
///   • si virgule ET point sont présents, le DERNIER des deux est la décimale,
///     l'autre sert de séparateur de milliers ;
///   • "10," (saisie en cours) vaut 10.
/// Renvoie null si la saisie n'est pas un nombre.
double? parseNombre(String saisie) {
  var s = saisie.replaceAll(RegExp(r'\s'), '').replaceAll(RegExp(r'DA|da|Da|%'), '');
  if (s.isEmpty || s == '-' || s == ',' || s == '.') return null;

  final derniereVirgule = s.lastIndexOf(',');
  final dernierPoint = s.lastIndexOf('.');
  if (derniereVirgule >= 0 && dernierPoint >= 0) {
    s = derniereVirgule > dernierPoint
        ? s.replaceAll('.', '').replaceAll(',', '.') // 1.500,50 → 1500.50
        : s.replaceAll(',', '');                     // 1,500.50 → 1500.50
  } else if (derniereVirgule >= 0) {
    // Une seule virgule = décimale (10,5) ; plusieurs = milliers (1,500,000)
    s = ','.allMatches(s).length > 1 ? s.replaceAll(',', '') : s.replaceAll(',', '.');
  } else if ('.'.allMatches(s).length > 1) {
    s = s.replaceAll('.', ''); // 1.500.000
  }
  if (s.endsWith('.')) s = s.substring(0, s.length - 1);
  return double.tryParse(s);
}

/// Valeur prête à être MODIFIÉE dans un champ de saisie (Tâche 2) :
/// virgule décimale, aucun séparateur de milliers, zéros inutiles retirés.
///   1500.5 → "1500,5"   10.0 → "10"   1.25 → "1,25"   0.125 (3 déc.) → "0,125"
/// À utiliser pour pré-remplir les champs (au lieu de toStringAsFixed, qui
/// met un POINT et provoquait la perte des décimales).
String fmtSaisie(num? v, {int decimales = 3}) {
  if (v == null) return '';
  var t = v.toDouble().toStringAsFixed(decimales);
  if (t.contains('.')) {
    t = t.replaceFirst(RegExp(r'0+$'), '');
    if (t.endsWith('.')) t = t.substring(0, t.length - 1);
  }
  if (t == '-0') t = '0';
  return t.replaceAll('.', ',');
}
