// =============================================================================
//  Saisie des nombres décimaux (Tâche 2)
// =============================================================================
//  À ajouter sur TOUS les champs numériques :
//
//    TextField(
//      keyboardType: clavierDecimal,
//      inputFormatters: formatsDecimal(),          // ou (negatif: true)
//    )
//
//  Ce que fait FormatDecimal pendant la frappe :
//   • le POINT est transformé en VIRGULE : certains claviers Android
//     (Samsung, Gboard en anglais…) n'affichent que le point → "10.5" devient "10,5" ;
//   • une seule virgule est acceptée ("10,5,3" est impossible) ;
//   • ",5" devient "0,5" ;
//   • lettres et espaces sont refusés ;
//   • nombre de décimales limité (3 par défaut : 1,125 kg ; 2 suffisent en DA) ;
//   • signe "−" accepté seulement si negatif = true (ajustement de stock).
//  La valeur est ensuite lue avec parseNombre() (core/utils/formatters.dart).
// =============================================================================

import 'package:flutter/services.dart';

/// Clavier numérique AVEC touche décimale.
const TextInputType clavierDecimal = TextInputType.numberWithOptions(decimal: true);

/// Clavier numérique avec touche décimale et signe moins.
const TextInputType clavierDecimalSigne = TextInputType.numberWithOptions(decimal: true, signed: true);

/// Liste prête à passer à `inputFormatters:`.
List<TextInputFormatter> formatsDecimal({int decimales = 3, bool negatif = false}) =>
    [FormatDecimal(decimales: decimales, negatif: negatif)];

class FormatDecimal extends TextInputFormatter {
  FormatDecimal({this.decimales = 3, this.negatif = false});

  final int decimales;
  final bool negatif;

  static final RegExp _chiffre = RegExp(r'[0-9]');

  @override
  TextEditingValue formatEditUpdate(TextEditingValue ancien, TextEditingValue nouveau) {
    final source = nouveau.text.replaceAll('.', ',');
    final b = StringBuffer();
    var virgule = false;
    var nbDecimales = 0;

    for (var i = 0; i < source.length; i++) {
      final c = source[i];
      if (c == '-') {
        if (negatif && b.isEmpty) b.write('-'); // signe uniquement en tête
      } else if (c == ',') {
        if (virgule || decimales == 0) continue; // une seule virgule
        if (b.isEmpty || b.toString() == '-') b.write('0'); // ",5" → "0,5"
        b.write(',');
        virgule = true;
      } else if (_chiffre.hasMatch(c)) {
        if (virgule) {
          if (nbDecimales >= decimales) continue; // trop de décimales
          nbDecimales++;
        }
        b.write(c);
      }
      // tout autre caractère (lettre, espace…) est ignoré
    }

    final texte = b.toString();
    if (texte == nouveau.text) return nouveau;

    // Même longueur (simple remplacement point → virgule) : on garde le curseur.
    if (texte.length == nouveau.text.length) {
      return nouveau.copyWith(text: texte);
    }
    // Sinon (caractère refusé / ajouté) : curseur à la position la plus proche.
    final position = (nouveau.selection.end - (nouveau.text.length - texte.length)).clamp(0, texte.length);
    return TextEditingValue(text: texte, selection: TextSelection.collapsed(offset: position));
  }
}
