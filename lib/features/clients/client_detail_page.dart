// =============================================================================
//  ClientDetailPage — fiche client + messagerie
// =============================================================================
//  • Coordonnées, solde (rouge si le client doit de l'argent), plafond
//  • DEUX boutons en relief : WhatsApp et SMS
//    → modèles pré-remplis : Relance (si solde > 0), Promotion, Message libre
//  • Derniers documents : appui sur l'icône d'envoi = renvoyer le
//    récapitulatif de CETTE facture par WhatsApp ou SMS
// =============================================================================

import 'package:flutter/material.dart';

import 'package:gestock_pos/core/theme/app_colors.dart';
import 'package:gestock_pos/core/utils/formatters.dart';
import 'package:gestock_pos/core/widgets/carte_duo.dart';
import 'package:gestock_pos/core/widgets/message_sheet.dart';
import 'package:gestock_pos/data/repositories/dashboard_repository.dart';
import 'package:gestock_pos/core/widgets/relief_3d.dart';
import 'package:gestock_pos/core/widgets/vignette_photo.dart';
import 'package:gestock_pos/data/models/client.dart';
import 'package:gestock_pos/data/repositories/client_repository.dart';
import 'package:gestock_pos/data/repositories/document_repository.dart';
import 'package:gestock_pos/data/repositories/reference_repository.dart';
import 'package:gestock_pos/features/clients/client_form_page.dart';
import 'package:gestock_pos/features/tresorerie/ajuster_solde_dialog.dart';
import 'package:gestock_pos/services/messaging_service.dart';
import 'package:gestock_pos/services/photo_service.dart';

/// Période choisie pour le bilan du client.
enum _ModeBilan { tout, jour, intervalle }

class ClientDetailPage extends StatefulWidget {
  const ClientDetailPage({super.key, required this.clientId});
  final String clientId;

  @override
  State<ClientDetailPage> createState() => _ClientDetailPageState();
}

class _ClientDetailPageState extends State<ClientDetailPage> {
  final _docRepo = DocumentRepository();
  Client? _client;
  List<DocumentResume> _documents = [];
  String _societe = '';
  bool _chargement = true;

  // --- Bilan du client (période choisie) ---
  final _dashRepo = DashboardRepository();
  _ModeBilan _mode = _ModeBilan.tout;
  DateTime _jour = DateTime.now();
  DateTime _du = DateTime.now();
  DateTime _au = DateTime.now();
  bool _montrer = false; // montants cachés par défaut
  StatsPeriode? _bilan;
  List<DocumentResume> _docsPeriode = [];

  @override
  void initState() {
    super.initState();
    _charger();
  }

  Future<void> _charger() async {
    final c = await ClientRepository().parId(widget.clientId);
    final docs = await _docRepo.derniersDuClient(widget.clientId);
    final societe = await ReferenceRepository().raisonSociale();
    if (!mounted) return;
    setState(() {
      _client = c;
      _documents = docs;
      _societe = societe;
      _chargement = false;
    });
    if (c != null) await _actualiserBilan(c.id);
  }

  /// Recalcule le bilan et la liste des ventes pour la période choisie.
  Future<void> _actualiserBilan(String clientId) async {
    final (debut, fin) = switch (_mode) {
      _ModeBilan.jour => (DateTime(_jour.year, _jour.month, _jour.day), DateTime(_jour.year, _jour.month, _jour.day + 1)),
      _ModeBilan.intervalle => (DateTime(_du.year, _du.month, _du.day), DateTime(_au.year, _au.month, _au.day + 1)),
      _ModeBilan.tout => (DateTime(2000), DateTime(2100)),
    };
    final stats = await _dashRepo.stats(debut, fin, clientId: clientId);
    final docs = await _docRepo.duClientPeriode(clientId, debut, fin);
    if (!mounted) return;
    setState(() {
      _bilan = stats;
      _docsPeriode = docs;
    });
  }

  Future<void> _choisirJour(Client c) async {
    final d = await showDatePicker(
      context: context,
      initialDate: _jour,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
      locale: const Locale('fr'),
    );
    if (d == null) return;
    setState(() {
      _jour = d;
      _mode = _ModeBilan.jour;
    });
    await _actualiserBilan(c.id);
  }

  Future<void> _choisirIntervalle(Client c) async {
    final r = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
      initialDateRange: DateTimeRange(start: _du, end: _au),
      locale: const Locale('fr'),
    );
    if (r == null) return;
    setState(() {
      _du = r.start;
      _au = r.end;
      _mode = _ModeBilan.intervalle;
    });
    await _actualiserBilan(c.id);
  }

  String get _libellePeriode => switch (_mode) {
        _ModeBilan.jour => 'Le ${fmtDate(_jour)}',
        _ModeBilan.intervalle => 'Du ${fmtDate(_du)} au ${fmtDate(_au)}',
        _ModeBilan.tout => 'Depuis le début',
      };

  Widget _bilanSection(Client c) {
    final s = _bilan;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 8, 4),
          child: Row(children: [
            const Expanded(
              child: Text('Bilan du client', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            ),
            IconButton(
              tooltip: _montrer ? 'Cacher les montants' : 'Afficher les montants',
              icon: Icon(_montrer ? Icons.visibility_off : Icons.visibility, color: AppColors.vente),
              onPressed: () => setState(() => _montrer = !_montrer),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(spacing: 8, children: [
            ChoiceChip(
              label: const Text('Tout'),
              selected: _mode == _ModeBilan.tout,
              onSelected: (_) async {
                setState(() => _mode = _ModeBilan.tout);
                await _actualiserBilan(c.id);
              },
            ),
            ChoiceChip(
              label: const Text('Un jour'),
              selected: _mode == _ModeBilan.jour,
              onSelected: (_) => _choisirJour(c),
            ),
            ChoiceChip(
              label: const Text('Intervalle'),
              selected: _mode == _ModeBilan.intervalle,
              onSelected: (_) => _choisirIntervalle(c),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Text(_libellePeriode, style: const TextStyle(color: AppColors.texteSecondaire)),
        ),
        if (s == null)
          const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()))
        else
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                CarteDuo(
                  titre: 'Chiffre d\'affaires',
                  icone: Icons.point_of_sale,
                  couleur: AppColors.vente,
                  ventesTotales: s.chiffreAffairesTtc,
                  encaisse: s.encaisse,
                  visible: _montrer,
                  pied: 'HT : ${_montrer ? fmtMonnaie(s.chiffreAffairesHt) : '••••••'}',
                ),
                const SizedBox(height: 10),
                CarteDuo(
                  titre: 'Bénéfice',
                  icone: Icons.trending_up,
                  couleur: s.benefice >= 0 ? AppColors.ajouter : AppColors.supprimer,
                  ventesTotales: s.benefice,
                  encaisse: s.beneficeEncaisse,
                  visible: _montrer,
                  pied: 'Marge : ${_montrer ? '${fmtQte(round2(s.tauxMarge))} %' : '••••••'}',
                ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
          child: Text('Ventes de la période (${_docsPeriode.length})',
              style: const TextStyle(fontWeight: FontWeight.w700)),
        ),
        if (_docsPeriode.isEmpty)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text('Aucune vente sur cette période.', style: TextStyle(color: AppColors.texteSecondaire)),
          ),
        for (final d in _docsPeriode)
          ListTile(
            dense: true,
            title: Text(d.numero, style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text('${d.type.libelle} · ${fmtDate(d.date)}'),
            trailing: Text(_montrer ? fmtMonnaie(d.totalTtc) : '••••••',
                style: const TextStyle(fontWeight: FontWeight.w800)),
          ),
      ],
    );
  }

  /// Modèles proposés depuis la fiche (le premier est sélectionné d'office).
  List<ModeleMessage> _modeles(Client c) => [
        if (c.solde > 0)
          ModeleMessage('Relance paiement', 'RELANCE',
              MessagingService.messageRelance(nomClient: c.nom, solde: c.solde, societe: _societe)),
        ModeleMessage('Promotion', 'PROMO', MessagingService.messagePromotion(nomClient: c.nom, societe: _societe)),
        ModeleMessage('Message libre', 'MESSAGE', MessagingService.messageLibre(nom: c.nom, societe: _societe)), // Tâche 5
      ];

  Future<void> _envoyerFacture(Client c, DocumentResume d) async {
    final lignes = await _docRepo.lignes(d.id);
    if (!mounted) return;
    final texte = MessagingService.messageFacture(
      nomClient: c.nom,
      typeDocument: d.type.libelle,
      numero: d.numero,
      date: d.date,
      lignes: [for (final l in lignes) LigneMessage(l.designation, l.quantite, l.montantTtc)],
      totalHt: d.totalHt,
      totalTva: d.totalTva,
      totalTtc: d.totalTtc,
      montantPaye: d.montantPaye,
      societe: _societe,
    );
    await MessageSheet.ouvrir(
      context,
      titre: 'Envoyer ${d.numero}',
      numero: c.numeroWhatsApp,
      tiersType: 'C',
      tiersId: c.id,
      documentId: d.id,
      modeles: [ModeleMessage('Facture', 'FACTURE', texte)],
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = _client;
    if (_chargement || c == null) {
      return Scaffold(
          appBar: AppBar(), body: Center(child: _chargement ? const CircularProgressIndicator() : const Text('Introuvable')));
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(c.nom, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: 'Modifier',
            icon: const Icon(Icons.edit),
            onPressed: () async {
              await Navigator.push(context, MaterialPageRoute(builder: (_) => ClientFormPage(client: c)));
              if (mounted) _charger();
            },
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _charger,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            // --- Tâche 6 : photo du client (appui = changer) ---
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: ZonePhoto(
                chemin: PhotoService.instance.photoClient(c.id),
                taille: 88,
                repli: CircleAvatar(
                  backgroundColor: AppColors.vente.withValues(alpha: 0.12),
                  child: Icon(c.estComptoir ? Icons.storefront : Icons.person, size: 44, color: AppColors.vente),
                ),
                onTap: () async {
                  final action =
                      await choisirActionPhoto(context, aDejaUnePhoto: PhotoService.instance.photoClient(c.id) != null);
                  if (action == null) return;
                  try {
                    if (action == ActionPhoto.supprimer) {
                      await PhotoService.instance.supprimerClient(c.id);
                    } else {
                      final tmp = await PhotoService.instance.choisir(sourcePour(action)!);
                      if (tmp != null) await PhotoService.instance.enregistrerClient(c.id, tmp);
                    }
                    if (mounted) setState(() {});
                  } catch (_) {}
                },
              ),
            ),

            // --- Solde ---
            if (!c.estComptoir)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                child: Relief3D(
                  couleur: c.solde > 0 ? const Color(0xFFFFEBEE) : const Color(0xFFE8F5E9),
                  padding: const EdgeInsets.all(16),
                  child: Row(children: [
                    Icon(Icons.account_balance_wallet,
                        color: c.solde > 0 ? AppColors.supprimer : AppColors.ajouter, size: 32),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(c.solde > 0 ? 'Reste à payer' : 'Compte à jour',
                            style: const TextStyle(color: AppColors.texteSecondaire)),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(fmtMonnaie(c.solde),
                              style: TextStyle(
                                  fontSize: 24,
                                  fontWeight: FontWeight.w800,
                                  color: c.solde > 0 ? AppColors.supprimer : AppColors.ajouter)),
                        ),
                        if (c.plafondCredit > 0)
                          Text('Plafond : ${fmtMonnaie(c.plafondCredit)}'
                              '${c.encoursDepasse ? '  ⚠ dépassé' : ''}',
                              style: TextStyle(
                                  fontSize: 12, color: c.encoursDepasse ? AppColors.supprimer : null)),
                      ]),
                    ),
                    // v2c : reprise d'un crédit antérieur / correction du solde
                    TextButton.icon(
                      onPressed: () async {
                        final ok = await ajusterSoldeDialog(context,
                            tiersType: 'C', tiersId: c.id, tiersNom: c.nom, soldeActuel: c.solde);
                        if (ok) _charger();
                      },
                      icon: const Icon(Icons.edit, size: 18),
                      label: const Text('Ajuster'),
                    ),
                  ]),
                ),
              ),

            // --- Coordonnées ---
            Card(
              child: Column(children: [
                ListTile(leading: const Icon(Icons.phone), title: Text(c.telephone ?? '—'), subtitle: const Text('Téléphone')),
                if (c.whatsapp != null)
                  ListTile(leading: const Icon(Icons.chat), title: Text(c.whatsapp!), subtitle: const Text('WhatsApp')),
                if (c.email != null) ListTile(leading: const Icon(Icons.email), title: Text(c.email!)),
                if (c.adresse != null) ListTile(leading: const Icon(Icons.place), title: Text(c.adresse!)),
                ListTile(
                  leading: const Icon(Icons.sell),
                  title: Text('Tarif ${c.typeTarif.libelle}'),
                  subtitle: const Text('Appliqué automatiquement au POS'),
                ),
              ]),
            ),

            // --- Les DEUX boutons de messagerie ---
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: Row(children: [
                Expanded(
                  child: Bouton3D(
                    libelle: 'WhatsApp',
                    icone: Icons.chat,
                    couleur: AppColors.whatsapp,
                    onPressed: () => MessageSheet.ouvrir(context,
                        titre: 'WhatsApp / SMS à ${c.nom}',
                        numero: c.numeroWhatsApp,
                        tiersType: 'C',
                        tiersId: c.id,
                        modeles: _modeles(c)),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Bouton3D(
                    libelle: 'SMS',
                    icone: Icons.sms,
                    couleur: AppColors.sms,
                    onPressed: () => MessageSheet.ouvrir(context,
                        titre: 'WhatsApp / SMS à ${c.nom}',
                        numero: c.telephone ?? c.whatsapp,
                        tiersType: 'C',
                        tiersId: c.id,
                        modeles: _modeles(c)),
                  ),
                ),
              ]),
            ),

            // --- Bilan du client (période choisie) ---
            _bilanSection(c),

            // --- Derniers documents ---
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: Text('Derniers documents', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            ),
            if (_documents.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('Aucun document pour ce client.', style: TextStyle(color: AppColors.texteSecondaire)),
              ),
            for (final d in _documents)
              Card(
                child: ListTile(
                  title: Text(d.numero, style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text('${d.type.libelle} · ${fmtDate(d.date)}'
                      '${d.resteAPayer > 0.009 ? '\nReste : ${fmtMonnaie(d.resteAPayer)}' : ''}'),
                  isThreeLine: d.resteAPayer > 0.009,
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text(fmtMonnaie(d.totalTtc), style: const TextStyle(fontWeight: FontWeight.w800)),
                    IconButton(
                      tooltip: 'Envoyer le récapitulatif',
                      icon: const Icon(Icons.send, color: AppColors.whatsapp),
                      onPressed: () => _envoyerFacture(c, d),
                    ),
                  ]),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
