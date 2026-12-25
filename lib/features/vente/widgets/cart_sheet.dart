// =============================================================================
//  CartSheet — détail du panier (feuille qui remonte du bas de l'écran)
// =============================================================================
//  • Boutons − / + pour la quantité
//  • Appui sur une ligne : modifier quantité, prix HT et remise %
//  • Corbeille, ou glisser vers la gauche : supprimer la ligne
//  • Remise globale sur tout le panier
//  • Récapitulatif Total HT / Remise / TVA / TTC
// =============================================================================

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:gestock_pos/core/theme/app_colors.dart';
import 'package:gestock_pos/core/utils/formatters.dart';
import 'package:gestock_pos/core/widgets/alerte_perte.dart';
import 'package:gestock_pos/data/models/ligne_panier.dart';
import 'package:gestock_pos/features/vente/cart_provider.dart';
import 'package:gestock_pos/core/widgets/saisie_decimale.dart';

class CartSheet extends StatelessWidget {
  const CartSheet({super.key});

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      builder: (context, scrollController) {
        // Consumer : ce bloc se redessine à chaque changement du panier.
        return Consumer<CartProvider>(
          builder: (context, cart, _) {
            final t = cart.totaux;
            return Column(
              children: [
                // Poignée + titre
                const SizedBox(height: 8),
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.outlineVariant,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                ListTile(
                  title: Text('Panier (${cart.nbLignes} ligne${cart.nbLignes > 1 ? 's' : ''})',
                      style: Theme.of(context).textTheme.titleMedium),
                  trailing: TextButton.icon(
                    onPressed: cart.estVide ? null : () => _editerRemiseGlobale(context, cart),
                    icon: const Icon(Icons.percent, size: 18),
                    label: Text(cart.remiseGlobalePct > 0
                        ? 'Remise ${fmtQte(cart.remiseGlobalePct)} %'
                        : 'Remise globale'),
                  ),
                ),
                const Divider(height: 1),

                // Lignes
                Expanded(
                  child: cart.estVide
                      ? const Center(child: Text('Le panier est vide'))
                      : ListView.separated(
                          controller: scrollController,
                          itemCount: cart.lignes.length,
                          separatorBuilder: (_, __) => const Divider(height: 1, indent: 16),
                          itemBuilder: (context, i) => LignePanierTile(ligne: cart.lignes[i]),
                        ),
                ),

                // Totaux
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: Column(
                    children: [
                      _LigneTotal('Total HT brut', t.htBrut),
                      if (t.remiseGlobale > 0) _LigneTotal('Remise globale', -t.remiseGlobale),
                      _LigneTotal('Total HT', t.ht),
                      _LigneTotal('TVA', t.tva),
                      const SizedBox(height: 4),
                      _LigneTotal('Total TTC', t.ttc, grand: true),
                    ],
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _editerRemiseGlobale(BuildContext context, CartProvider cart) async {
    final ctrl = TextEditingController(text: fmtSaisie(cart.remiseGlobalePct));
    final pct = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remise globale'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: clavierDecimal,
          inputFormatters: formatsDecimal(),
          decoration: const InputDecoration(labelText: 'Remise', suffixText: '%'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, parseNombre(ctrl.text) ?? 0),
            child: const Text('Appliquer'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (pct != null) cart.definirRemiseGlobale(pct);
  }
}

/// Une ligne du panier.
/// Tâche 1 : la quantité ET le prix sont modifiables directement :
///  • appui sur la QUANTITÉ (au centre) → saisie rapide (ex. 1,5 kg) ;
///  • appui sur la ligne → quantité, prix HT ou TTC, remise ;
///  • « prix modifié » s'affiche si le prix diffère du prix de la fiche.
/// Tâche 3 : alerte « vente à perte » avant d'appliquer un prix trop bas.
/// Les totaux se recalculent instantanément (CartProvider.notifyListeners).
class LignePanierTile extends StatelessWidget {
  const LignePanierTile({super.key, required this.ligne});
  final LignePanier ligne;

  @override
  Widget build(BuildContext context) {
    final cart = context.read<CartProvider>();
    final id = ligne.article.id;
    final pas = ligne.article.unite == 'U' ? 1.0 : 0.5; // vrac : pas de 0,5
    final prixFiche = ligne.article.prixHtPour(cart.tarif);
    final prixModifie = round2(prixFiche) != round2(ligne.prixUnitaireHt);
    final perte = estAPerte(ligne.prixUnitaireHt * (1 - ligne.remisePct / 100), ligne.prixAchatHt);

    return Dismissible(
      key: ValueKey(id),
      direction: DismissDirection.endToStart,
      background: Container(
        color: Theme.of(context).colorScheme.errorContainer,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        child: const Icon(Icons.delete_outline),
      ),
      onDismissed: (_) => cart.supprimer(id),
      child: InkWell(
        onTap: () => _editerLigne(context, cart),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: Text(ligne.article.designation,
                    maxLines: 2, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodyLarge),
              ),
              IconButton(
                tooltip: 'Supprimer cet article',
                icon: const Icon(Icons.delete, color: AppColors.supprimer),
                onPressed: () => cart.supprimer(id),
              ),
            ]),
            Row(children: [
              Expanded(
                child: Text.rich(
                  TextSpan(children: [
                    TextSpan(text: '${fmtMonnaie(ligne.prixUnitaireHt)} HT'),
                    if (ligne.remisePct > 0) TextSpan(text: ' · −${fmtQte(ligne.remisePct)} %'),
                    if (prixModifie)
                      const TextSpan(
                          text: ' · prix modifié', style: TextStyle(color: AppColors.alerte, fontWeight: FontWeight.w700)),
                    if (perte)
                      const TextSpan(
                          text: ' · à perte', style: TextStyle(color: AppColors.supprimer, fontWeight: FontWeight.w800)),
                    TextSpan(
                        text: '\n${fmtMonnaie(ligne.montantTtc)} TTC  ✎',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                  ]),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.remove_circle_outline),
                onPressed: () => _afficherErreur(context, cart.modifierQuantite(id, ligne.quantite - pas)),
              ),
              // Appui sur la quantité = saisie directe (décimales acceptées)
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => _saisirQuantite(context, cart),
                child: Container(
                  constraints: const BoxConstraints(minWidth: 44),
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                  decoration: BoxDecoration(
                    border: Border.all(color: AppColors.bordure),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(fmtQte(ligne.quantite),
                      textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.bold)),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.add_circle_outline),
                onPressed: () => _afficherErreur(context, cart.modifierQuantite(id, ligne.quantite + pas)),
              ),
            ]),
          ]),
        ),
      ),
    );
  }

  void _afficherErreur(BuildContext context, String? erreur) {
    if (erreur == null) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(erreur), backgroundColor: Theme.of(context).colorScheme.error));
  }

  /// Saisie rapide de la quantité seule.
  Future<void> _saisirQuantite(BuildContext context, CartProvider cart) async {
    final ctrl = TextEditingController(text: fmtSaisie(ligne.quantite));
    final q = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ligne.article.designation, maxLines: 2, overflow: TextOverflow.ellipsis),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: clavierDecimal,
          inputFormatters: formatsDecimal(),
          decoration: InputDecoration(labelText: 'Quantité', suffixText: ligne.article.unite),
          onSubmitted: (v) => Navigator.pop(ctx, parseNombre(v)),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(ctx, parseNombre(ctrl.text)), child: const Text('OK')),
        ],
      ),
    );
    if (q == null || !context.mounted) return;
    _afficherErreur(context, cart.modifierQuantite(ligne.article.id, q));
  }

  Future<void> _editerLigne(BuildContext context, CartProvider cart) async {
    final r = await showDialog<({double quantite, double prixHt, double remise})>(
      context: context,
      builder: (_) => _EditLigneDialog(ligne: ligne),
    );
    if (r == null || !context.mounted) return;

    // Tâche 3 : prix net (après remise) comparé au prix d'achat
    final ok = await confirmerPrixVente(
      context,
      designation: ligne.article.designation,
      prixAchatHt: ligne.article.prixAchatHt,
      prix: [PrixAVerifier('Prix de vente net HT', r.prixHt * (1 - r.remise / 100))],
    );
    if (!ok || !context.mounted) return;

    cart.modifierPrix(ligne.article.id, r.prixHt);
    cart.modifierRemise(ligne.article.id, r.remise);
    _afficherErreur(context, cart.modifierQuantite(ligne.article.id, r.quantite));
  }
}

/// Boîte de dialogue : quantité, prix unitaire HT ↔ TTC (liés), remise %.
class _EditLigneDialog extends StatefulWidget {
  const _EditLigneDialog({required this.ligne});
  final LignePanier ligne;

  @override
  State<_EditLigneDialog> createState() => _EditLigneDialogState();
}

class _EditLigneDialogState extends State<_EditLigneDialog> {
  late final _qte = TextEditingController(text: fmtSaisie(widget.ligne.quantite));
  late final _prix = TextEditingController(text: fmtSaisie(widget.ligne.prixUnitaireHt));
  late final _prixTtc = TextEditingController(
      text: fmtSaisie(widget.ligne.prixUnitaireHt * (1 + widget.ligne.tauxTva / 100), decimales: 2));
  late final _remise = TextEditingController(text: fmtSaisie(widget.ligne.remisePct));

  double get _coefTva => 1 + widget.ligne.tauxTva / 100;

  @override
  void dispose() {
    _qte.dispose();
    _prix.dispose();
    _prixTtc.dispose();
    _remise.dispose();
    super.dispose();
  }

  // Les deux champs de prix restent synchronisés : on tape l'un, l'autre suit.
  void _depuisHt(String v) {
    final ht = parseNombre(v);
    if (ht != null) _prixTtc.text = fmtSaisie(ht * _coefTva, decimales: 2);
    setState(() {});
  }

  void _depuisTtc(String v) {
    final ttc = parseNombre(v);
    if (ttc != null) _prix.text = fmtSaisie(ttc / _coefTva);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    const clavier = clavierDecimal; // Tâche 2 : clavier avec virgule
    final a = widget.ligne.article;
    final ht = parseNombre(_prix.text) ?? widget.ligne.prixUnitaireHt;
    final remise = parseNombre(_remise.text) ?? 0;
    final perte = estAPerte(ht * (1 - remise / 100), a.prixAchatHt);

    return AlertDialog(
      title: Text(a.designation, maxLines: 2, overflow: TextOverflow.ellipsis),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: _qte, keyboardType: clavier, inputFormatters: formatsDecimal(), autofocus: true,
                decoration: InputDecoration(labelText: 'Quantité', suffixText: a.unite)),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: TextField(controller: _prix, keyboardType: clavier, inputFormatters: formatsDecimal(),
                    onChanged: _depuisHt,
                    decoration: const InputDecoration(labelText: 'Prix unitaire HT', suffixText: 'DA')),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(controller: _prixTtc, keyboardType: clavier, inputFormatters: formatsDecimal(),
                    onChanged: _depuisTtc,
                    decoration: const InputDecoration(labelText: 'Prix TTC', suffixText: 'DA')),
              ),
            ]),
            const SizedBox(height: 12),
            TextField(controller: _remise, keyboardType: clavier, inputFormatters: formatsDecimal(),
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(labelText: 'Remise', suffixText: '%')),
            const SizedBox(height: 10),
            // Repère : prix de la fiche et prix d'achat
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Prix fiche : détail ${fmtMonnaie(a.prixVenteHt)} · gros ${fmtMonnaie(a.prixGrosHt)} HT\n'
                'Prix d\'achat : ${fmtMonnaie(a.prixAchatHt)} HT',
                style: const TextStyle(fontSize: 12, color: AppColors.texteSecondaire),
              ),
            ),
            if (perte)
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text('⚠ Prix inférieur au prix d\'achat',
                    style: TextStyle(color: AppColors.supprimer, fontWeight: FontWeight.w800)),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
        FilledButton(
          onPressed: () => Navigator.pop(context, (
            quantite: parseNombre(_qte.text) ?? widget.ligne.quantite,
            prixHt: parseNombre(_prix.text) ?? widget.ligne.prixUnitaireHt,
            remise: (parseNombre(_remise.text) ?? 0).clamp(0, 100).toDouble(),
          )),
          child: const Text('Valider'),
        ),
      ],
    );
  }
}

/// Une ligne "libellé ........ montant" du récapitulatif.
class _LigneTotal extends StatelessWidget {
  const _LigneTotal(this.libelle, this.montant, {this.grand = false});
  final String libelle;
  final double montant;
  final bool grand;

  @override
  Widget build(BuildContext context) {
    final style = grand
        ? Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)
        : Theme.of(context).textTheme.bodyMedium;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Text(libelle, style: style),
          const Spacer(),
          Text(fmtMonnaie(montant), style: style),
        ],
      ),
    );
  }
}
