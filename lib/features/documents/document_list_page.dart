// =============================================================================
//  DocumentListPage — historique d'un ou plusieurs types de documents
// =============================================================================
//  Exemple : Achat > Bon de réception → liste des BR + bouton « + Nouveau ».
//  Filtres : recherche (numéro, tiers), période, « non soldés ».
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:gestock_pos/core/constants/type_document.dart';
import 'package:gestock_pos/core/widgets/carte_duo.dart';
import 'package:gestock_pos/core/theme/app_colors.dart';
import 'package:gestock_pos/core/utils/formatters.dart';
import 'package:gestock_pos/core/widgets/communs.dart';
import 'package:gestock_pos/core/widgets/vignette_photo.dart';
import 'package:gestock_pos/core/widgets/periode_selecteur.dart';
import 'package:gestock_pos/data/repositories/dashboard_repository.dart';
import 'package:gestock_pos/data/repositories/document_repository.dart';
import 'package:gestock_pos/features/documents/actions_document.dart';
import 'package:gestock_pos/features/documents/document_detail_page.dart';
import 'package:gestock_pos/features/documents/document_saisie_page.dart';
import 'package:gestock_pos/services/photo_service.dart';
import 'package:gestock_pos/features/vente/pos_page.dart';

class DocumentListPage extends StatefulWidget {
  const DocumentListPage({
    super.key,
    required this.titre,
    required this.types,
    this.typeNouveau,
    this.couleur = AppColors.vente,
    this.bilan = false,
  });

  final String titre;
  final List<TypeDocument> types;
  final TypeDocument? typeNouveau; // null = pas de bouton « Nouveau »
  final Color couleur;
  /// true = affiche en haut le chiffre d'affaires et le bénéfice de la période.
  final bool bilan;

  @override
  State<DocumentListPage> createState() => _DocumentListPageState();
}

class _DocumentListPageState extends State<DocumentListPage> {
  final _repo = DocumentRepository();
  final _recherche = TextEditingController();
  Timer? _debounce;
  Periode? _periode = Periode.mois;
  bool _nonSoldes = false;
  List<DocumentResume> _docs = [];
  bool _chargement = true;
  final _dashRepo = DashboardRepository();
  StatsPeriode? _stats;
  bool _montrer = false; // chiffres cachés par défaut
  DateTimeRange? _intervalle; // intervalle choisi au calendrier (remplace la période)

  bool get _avecPaiement => widget.types.any((t) => t.avecPaiement);

  @override
  void initState() {
    super.initState();
    _charger();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _recherche.dispose();
    super.dispose();
  }

  /// Bornes de la période choisie (intervalle du calendrier, sinon Jour/Mois/Année/Tout).
  (DateTime, DateTime) get _bornesChiffres {
    final i = _intervalle;
    if (i != null) {
      return (
        DateTime(i.start.year, i.start.month, i.start.day),
        DateTime(i.end.year, i.end.month, i.end.day).add(const Duration(days: 1)),
      );
    }
    return bornesPeriode(_periode);
  }

  Future<void> _charger() async {
    final (dChiffres, fChiffres) = _bornesChiffres;
    // Pendant une recherche, on cherche dans TOUT l'historique (sinon une vente hors période n'apparaît pas)
    final chercheTout = _recherche.text.trim().isNotEmpty;
    final stats = widget.bilan ? await _dashRepo.stats(dChiffres, fChiffres) : null;
    final res = await _repo.lister(
      types: widget.types,
      recherche: _recherche.text,
      nonSoldes: _nonSoldes,
      debut: chercheTout ? null : dChiffres,
      fin: chercheTout ? null : fChiffres,
      inclureAnnules: true, // Tâche 4 : les annulations restent visibles (traçabilité)
    );
    if (!mounted) return;
    setState(() {
      _docs = res;
      _stats = stats;
      _chargement = false;
    });
  }

  Future<void> _nouveau() async {
    final t = widget.typeNouveau!;
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => t.estVente ? PosPage(type: t) : DocumentSaisiePage(type: t)),
    );
    _charger();
  }

  Future<void> _choisirIntervalle() async {
    final maintenant = DateTime.now();
    final r = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(maintenant.year + 1),
      initialDateRange: _intervalle,
      locale: const Locale('fr'),
    );
    if (r == null) return;
    setState(() => _intervalle = r);
    _charger();
  }

  String get _libelleChiffres {
    final i = _intervalle;
    if (i == null) return 'Chiffres de la période';
    final f = DateFormat('dd/MM/yy');
    return 'Du ${f.format(i.start)} au ${f.format(i.end)}';
  }

  /// Bandeau du haut : chiffre d'affaires et bénéfice de la période, cachés par défaut.
  Widget _bilanHaut(StatsPeriode s) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Column(children: [
        Row(children: [
          Expanded(child: Text(_libelleChiffres, style: const TextStyle(fontWeight: FontWeight.w800))),
          IconButton(
            tooltip: 'Choisir une date ou un intervalle',
            icon: Icon(Icons.date_range, color: _intervalle != null ? AppColors.vente : null),
            onPressed: _choisirIntervalle,
          ),
          if (_intervalle != null)
            IconButton(
              tooltip: 'Revenir à la période',
              icon: const Icon(Icons.close),
              onPressed: () {
                setState(() => _intervalle = null);
                _charger();
              },
            ),
          IconButton(
            tooltip: _montrer ? 'Cacher' : 'Afficher',
            icon: Icon(_montrer ? Icons.visibility_off : Icons.visibility),
            onPressed: () => setState(() => _montrer = !_montrer),
          ),
        ]),
        CarteDuo(
          titre: 'Chiffre d\'affaires',
          icone: Icons.point_of_sale,
          couleur: AppColors.vente,
          ventesTotales: s.chiffreAffairesTtc,
          encaisse: s.encaisse,
          visible: _montrer,
          pied: 'Ventes : ${s.nbVentes}',
        ),
        const SizedBox(height: 8),
        CarteDuo(
          titre: 'Bénéfice',
          icone: Icons.trending_up,
          couleur: s.benefice >= 0 ? AppColors.ajouter : AppColors.supprimer,
          ventesTotales: s.benefice,
          encaisse: s.beneficeEncaisse,
          visible: _montrer,
          pied: 'Marge : ${_montrer ? '${s.tauxMarge.toStringAsFixed(1)} %' : '••••••'}',
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Les documents annulés ne comptent pas dans le total
    final total = _docs.where((d) => !d.estAnnule).fold<double>(0, (s, d) => s + d.totalTtc);
    return Scaffold(
      appBar: AppBar(title: Text(widget.titre)),
      floatingActionButton: widget.typeNouveau == null
          ? null
          : FloatingActionButton.extended(
              onPressed: _nouveau,
              icon: const Icon(Icons.add),
              label: const Text('Nouveau'),
            ),
      body: Column(children: [
        if (widget.bilan && _stats != null) _bilanHaut(_stats!),
        ChampRecherche(
          controller: _recherche,
          hint: 'N° de document, nom ou date (jj/mm/aaaa)…',
          onChanged: (_) {
            _debounce?.cancel();
            _debounce = Timer(const Duration(milliseconds: 300), _charger);
            setState(() {});
          },
        ),
        PeriodeSelecteur(
          valeur: _periode,
          onChanged: (p) {
            setState(() {
              _periode = p;
              _intervalle = null; // un bouton Jour/Mois/… annule l'intervalle du calendrier
            });
            _charger();
          },
        ),
        if (_avecPaiement)
          SwitchListTile(
            dense: true,
            value: _nonSoldes,
            title: const Text('Seulement les documents non soldés'),
            onChanged: (v) {
              setState(() => _nonSoldes = v);
              _charger();
            },
          ),
        // Récapitulatif de la liste
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: Row(children: [
            Text('${_docs.length} document(s)', style: const TextStyle(color: AppColors.texteSecondaire)),
            const Spacer(),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text('Total ${fmtMonnaie(total)}',
                    style: TextStyle(fontWeight: FontWeight.w800, color: widget.couleur)),
              ),
            ),
          ]),
        ),
        Expanded(
          child: _chargement
              ? const Center(child: CircularProgressIndicator())
              : _docs.isEmpty
                  ? EtatVide(
                      icone: Icons.description_outlined,
                      message: widget.typeNouveau == null
                          ? 'Aucun document sur cette période'
                          : 'Aucun document sur cette période.\nAppuyez sur « Nouveau ».')
                  : RefreshIndicator(
                      onRefresh: _charger,
                      child: ListView.builder(
                        padding: const EdgeInsets.only(bottom: 96),
                        itemCount: _docs.length,
                        itemBuilder: (_, i) => _CarteDocument(
                          doc: _docs[i],
                          afficherType: widget.types.length > 1,
                          // Tâche 4 : appui long = Modifier / Annuler
                          onLongPress: () async {
                            if (await menuActionsVente(context, _docs[i])) _charger();
                          },
                          onTap: () async {
                            await Navigator.push(
                                context, MaterialPageRoute(builder: (_) => DocumentDetailPage(documentId: _docs[i].id)));
                            _charger();
                          },
                        ),
                      ),
                    ),
        ),
      ]),
    );
  }
}

class _CarteDocument extends StatelessWidget {
  const _CarteDocument({required this.doc, required this.afficherType, required this.onTap, this.onLongPress});
  final DocumentResume doc;
  final bool afficherType;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final d = doc;
    final couleur = d.type.effetStock > 0
        ? AppColors.ajouter
        : d.type.effetStock < 0
            ? (d.type.estVente ? AppColors.vente : AppColors.supprimer)
            : AppColors.texteSecondaire;
    return Card(
      color: d.estAnnule ? const Color(0xFFF5F5F5) : null,
      child: ListTile(
        onTap: onTap,
        onLongPress: onLongPress,
        // Photo du client (si présente), sinon le sigle du type de document
        leading: d.tiersType == 'C' && d.tiersId != null
            ? VignettePhoto(
                chemin: PhotoService.instance.photoClient(d.tiersId!),
                repli: CircleAvatar(
                  backgroundColor: couleur.withValues(alpha: 0.12),
                  child: Text(d.type.prefixe, style: TextStyle(color: couleur, fontWeight: FontWeight.w800, fontSize: 13)),
                ),
                taille: 44,
              )
            : CircleAvatar(
                backgroundColor: couleur.withValues(alpha: 0.12),
                child: Text(d.type.prefixe, style: TextStyle(color: couleur, fontWeight: FontWeight.w800, fontSize: 13)),
              ),
        title: Text(d.numero,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                fontWeight: FontWeight.w700, decoration: d.estAnnule ? TextDecoration.lineThrough : null)),
        subtitle: Text(
          [
            if (afficherType) d.type.libelle,
            if (d.tiersNom != null && d.tiersNom!.isNotEmpty) d.tiersNom!,
            fmtDate(d.date),
          ].join(' · '),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 120),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(fmtMonnaie(d.totalTtc), style: const TextStyle(fontWeight: FontWeight.w800)),
            ),
            if (d.estAnnule)
              const Text('Annulé', style: TextStyle(fontSize: 11, color: AppColors.supprimer, fontWeight: FontWeight.w800))
            else if (d.statut == 'TRANSFORME')
              const Text('Transformé', style: TextStyle(fontSize: 11, color: AppColors.ajouter, fontWeight: FontWeight.w700))
            else if (d.type.avecPaiement && !d.estSolde)
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text('Reste ${fmtMonnaie(d.resteAPayer)}',
                    style: const TextStyle(fontSize: 11, color: AppColors.supprimer, fontWeight: FontWeight.w700)),
              ),
          ]),
        ),
      ),
    );
  }
}
