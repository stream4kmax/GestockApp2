// =============================================================================
//  Tâche 5 — Paramètres > Messages WhatsApp / SMS
// =============================================================================
//  • Liste des modèles (facture, relance, promotion, message libre, commande)
//  • Éditeur : texte libre + boutons pour INSÉRER une balise à l'endroit du
//    curseur ([Nom_Client], [Montant_Total], [Reste_A_Payer]…)
//  • Aperçu en direct avec des valeurs d'exemple
//  • « Rétablir le modèle d'origine » à tout moment
// =============================================================================

import 'package:flutter/material.dart';

import 'package:gestock_pos/core/theme/app_colors.dart';
import 'package:gestock_pos/core/widgets/communs.dart';
import 'package:gestock_pos/core/widgets/relief_3d.dart';
import 'package:gestock_pos/services/modeles_messages.dart';

class ModelesMessagesPage extends StatefulWidget {
  const ModelesMessagesPage({super.key});

  @override
  State<ModelesMessagesPage> createState() => _ModelesMessagesPageState();
}

class _ModelesMessagesPageState extends State<ModelesMessagesPage> {
  final _m = ModelesMessages.instance;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Messages WhatsApp / SMS')),
      body: ListView(padding: const EdgeInsets.only(bottom: 24, top: 8), children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Text(
            'Personnalisez les messages envoyés à vos clients et fournisseurs. '
            'Les balises entre crochets, comme [Nom_Client], sont remplacées automatiquement à l\'envoi.',
            style: TextStyle(color: AppColors.texteSecondaire),
          ),
        ),
        for (final d in ModelesMessages.definitions)
          Card(
            child: ListTile(
              onTap: () async {
                await Navigator.push(context, MaterialPageRoute(builder: (_) => _EditeurModele(definition: d)));
                if (mounted) setState(() {});
              },
              leading: CircleAvatar(
                backgroundColor: AppColors.whatsapp.withValues(alpha: 0.15),
                child: Icon(d.destinataire == 'Fournisseur' ? Icons.local_shipping : Icons.chat, color: AppColors.whatsapp),
              ),
              title: Text(d.titre, style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text('${d.destinataire} · ${_m.estPersonnalise(d.cle) ? 'personnalisé' : 'modèle d\'origine'}\n'
                  '${_m.texte(d.cle).replaceAll('\n', ' ')}',
                  maxLines: 3, overflow: TextOverflow.ellipsis),
              isThreeLine: true,
              trailing: const Icon(Icons.edit),
            ),
          ),
      ]),
    );
  }
}

class _EditeurModele extends StatefulWidget {
  const _EditeurModele({required this.definition});
  final DefinitionModele definition;

  @override
  State<_EditeurModele> createState() => _EditeurModeleState();
}

class _EditeurModeleState extends State<_EditeurModele> {
  late final _ctrl = TextEditingController(text: ModelesMessages.instance.texte(widget.definition.cle));
  final _focus = FocusNode();

  @override
  void dispose() {
    _ctrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// Insère la balise à l'endroit du curseur (ou à la fin).
  void _inserer(String balise) {
    final sel = _ctrl.selection;
    final texte = _ctrl.text;
    final debut = sel.isValid ? sel.start : texte.length;
    final fin = sel.isValid ? sel.end : texte.length;
    final nouveau = texte.replaceRange(debut, fin, balise);
    _ctrl.value = TextEditingValue(
      text: nouveau,
      selection: TextSelection.collapsed(offset: debut + balise.length),
    );
    _focus.requestFocus();
    setState(() {});
  }

  Future<void> _enregistrer() async {
    await ModelesMessages.instance.enregistrer(widget.definition.cle, _ctrl.text);
    if (!mounted) return;
    afficherMessage(context, 'Modèle enregistré');
    Navigator.pop(context);
  }

  Future<void> _reinitialiser() async {
    await ModelesMessages.instance.reinitialiser(widget.definition.cle);
    if (!mounted) return;
    setState(() => _ctrl.text = widget.definition.defaut);
    afficherMessage(context, 'Modèle d\'origine rétabli');
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.definition;
    return Scaffold(
      appBar: AppBar(
        title: Text(d.titre, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(tooltip: 'Rétablir le modèle d\'origine', icon: const Icon(Icons.restore), onPressed: _reinitialiser),
        ],
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 120), children: [
        Text(d.description, style: const TextStyle(color: AppColors.texteSecondaire)),
        const SizedBox(height: 12),
        TextField(
          controller: _ctrl,
          focusNode: _focus,
          minLines: 8,
          maxLines: 16,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(labelText: 'Texte du message', alignLabelWithHint: true),
        ),
        const SizedBox(height: 12),
        const Text('Insérer une balise (à l\'endroit du curseur) :', style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        Wrap(spacing: 6, runSpacing: 4, children: [
          for (final b in d.balises)
            Tooltip(
              message: b.description,
              child: ActionChip(
                avatar: const Icon(Icons.add, size: 16),
                label: Text(b.code),
                onPressed: () => _inserer(b.code),
              ),
            ),
        ]),
        const SizedBox(height: 16),
        const Text('Aperçu (avec des données d\'exemple)', style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        Relief3D(
          couleur: const Color(0xFFDCF8C6), // bulle WhatsApp
          padding: const EdgeInsets.all(12),
          child: Text(ModelesMessages.apercu(_ctrl.text, d)),
        ),
        const SizedBox(height: 12),
        // Aide : signification de chaque balise
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: const Text('Signification des balises'),
          children: [
            for (final b in d.balises)
              ListTile(dense: true, title: Text(b.code), subtitle: Text(b.description)),
          ],
        ),
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Bouton3D(libelle: 'Enregistrer', icone: Icons.check, couleur: AppColors.ajouter, onPressed: _enregistrer),
        ),
      ),
    );
  }
}
