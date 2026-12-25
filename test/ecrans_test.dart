import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestock_pos/core/constants/type_document.dart';
import 'package:gestock_pos/core/database/database_helper.dart';
import 'package:gestock_pos/data/models/paiement.dart';
import 'package:gestock_pos/data/repositories/document_repository.dart';
import 'package:gestock_pos/features/documents/document_list_page.dart';
import 'package:gestock_pos/features/securite/ecran_verrou.dart';
import 'package:gestock_pos/features/securite/securite_options.dart';
import 'package:gestock_pos/features/vente/pos_page.dart';

import 'base.dart';

Widget app(Widget page) => MaterialApp(
      locale: const Locale('fr'),
      supportedLocales: const [Locale('fr')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: page,
    );

void main() {
  void telephone(WidgetTester t) {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3; // 360 × 780
    addTearDown(t.view.reset);
  }

  Future<void> attendre(WidgetTester t) async {
    for (var i = 0; i < 5; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await t.pump(const Duration(milliseconds: 400));
    }
  }

  testWidgets('historique : la date sous le nom, jamais le numéro', (t) async {
    telephone(t);
    final v = (await t.runAsync(() async {
      await baseNeuve();
      return vendre('A', {'P1': 2}, Paiement.aucun);
    }))!;
    await t.pumpWidget(app(const DocumentListPage(titre: 'Historique', types: [TypeDocument.venteComptoir, TypeDocument.avoir])));
    await attendre(t);
    final n = DateTime.now();
    expect(find.text('Client A'), findsOneWidget);
    expect(find.text('${'${n.day}'.padLeft(2, '0')}/${'${n.month}'.padLeft(2, '0')}/${n.year}'), findsOneWidget);
    expect(find.textContaining(v.numero), findsNothing);
    await t.tap(find.byIcon(Icons.calendar_month));
    await attendre(t);
    expect(find.text('Un jour'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('modifier une vente : corbeille, ajout d\'un article et date', (t) async {
    telephone(t);
    final v = (await t.runAsync(() async {
      await baseNeuve();
      final d = await vendre('A', {'P1': 2, 'P2': 1}, Paiement.aucun, date: ilYA(2));
      return DocumentRepository().pourModification(d.id);
    }))!;
    await t.pumpWidget(app(PosPage(type: v.type, modification: v)));
    await attendre(t);
    expect(find.text('Modifier la vente'), findsOneWidget);
    expect(find.text('Changer'), findsOneWidget);
    expect(find.byIcon(Icons.delete), findsNWidgets(2));
    await t.tap(find.byIcon(Icons.delete).first);
    await attendre(t);
    expect(find.text('Article P1'), findsNothing);
    await t.tap(find.text('Ajouter un article'));
    await attendre(t);
    await t.tap(find.text('Article P1'));
    await attendre(t);
    await t.tap(find.textContaining('Terminé'));
    await attendre(t);
    expect(find.byIcon(Icons.delete), findsNWidgets(2));
    await t.tap(find.text('Changer'));
    await attendre(t);
    expect(find.byType(DatePickerDialog), findsOneWidget);
    await t.tap(find.text('Annuler'));
    await attendre(t);
    await t.tap(find.text('Enregistrer'));
    await attendre(t);
    await t.tap(find.text('Espèces'));
    await attendre(t);
    expect(find.textContaining('Payé aujourd'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('caisse : un stock à 3 décimales reste lisible', (t) async {
    telephone(t);
    await t.runAsync(() async {
      await baseNeuve();
      final db = await DatabaseHelper.instance.database;
      await db.rawUpdate("UPDATE articles SET stock = 21.275, designation = 'Application Noorphone très longue' WHERE id = 'P1'");
    });
    await t.pumpWidget(app(const PosPage(type: TypeDocument.venteComptoir)));
    await attendre(t);
    final texte = find.text('Stock : 21,28 U');
    expect(texte, findsOneWidget);
    expect(t.renderObject<RenderParagraph>(find.descendant(of: texte, matching: find.byType(RichText))).didExceedMaxLines, isFalse);
    expect(t.takeException(), isNull);
  });

  testWidgets('écran verrouillé : le code de récupération s\'affiche', (t) async {
    telephone(t);
    await t.pumpWidget(MaterialApp(
      home: const Scaffold(),
      builder: (_, child) => Stack(children: [
        child!,
        CoucheVerrou(
          child: Builder(
            builder: (c) => Scaffold(
              body: Column(children: [
                const TextField(),
                TextButton(onPressed: () => afficherCodeRecuperation(c, 'ABCD-EFGH'), child: const Text('ok')),
              ]),
            ),
          ),
        ),
      ]),
    ));
    await t.enterText(find.byType(TextField), '1234');
    await t.tap(find.text('ok'));
    await t.pumpAndSettle();
    expect(find.text('ABCD-EFGH'), findsOneWidget);
    await t.tap(find.textContaining('noté'));
    await t.pumpAndSettle();
    expect(find.text('ABCD-EFGH'), findsNothing);
  });
}
