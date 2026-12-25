// =============================================================================
//  DocumentListPage — historique d'un ou plusieurs types de documents
// =============================================================================
//  Exemple : Achat > Bon de réception → liste des BR + bouton « + Nouveau ».
//  Filtres : recherche (numéro, tiers), période, « non soldés ».
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';

import 'package:gestock_pos/core/constants/type_document.dart';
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
  });

  final String titre;
  final List<TypeDocument> types;
  final TypeDocument? typeNouveau; // null = pas de bouton « Nouveau »
  final Color couleur;

  @override
  State<DocumentListPage> createState() => _DocumentListPageState();
}

class _DocumentListPageState extends State<DocumentListPage> {
  final _repo = DocumentRepository();
  final _recherche = TextEditingController();
  Timer? _debounce;
  Periode? _periode = Periode.jour; // par défaut : la journée
  DateTimeRange? _dates; // jour ou période choisis au calendrier (prioritaire)
  bool _nonSoldes = false;
  List<DocumentResume> _docs = [];
  bool _chargement = true;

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

  Future<void> _charger() async {
    // Pendant une recherche, on cherche dans TOUT l'historique (sinon une vente hors période n'apparaît pas)
    final chercheTout = _recherche.text.trim().isNotEmpty;
    final i = _dates;
    final (debut, fin) = i == null
        ? bornesPeriode(_periode)
        : (
            DateTime(i.start.year, i.start.month, i.start.day),
            DateTime(i.end.year, i.end.month, i.end.day + 1),
          );
    final res = await _repo.lister(
      types: widget.types,
      recherche: _recherche.text,
      nonSoldes: _nonSoldes,
      debut: chercheTout ? null : debut,
      fin: chercheTout ? null : fin,
      inclureAnnules: true, // Tâche 4 : les annulations restent visibles (traçabilité)
    );
    if (!mounted) return;
    setState(() {
      _docs = res;
      _chargement = false;
    });
  }

  Future<void> _choisirJour() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _dates?.start ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      locale: const Locale('fr'),
    );
    if (d == null || !mounted) return;
    setState(() => _dates = DateTimeRange(start: d, end: d));
    _charger();
  }

  Future<void> _choisirPeriode() async {
    final r = await showDateRangePicker(
      context: context,
      initialDateRange: _dates,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      locale: const Locale('fr'),
    );
    if (r == null || !mounted) return;
    setState(() => _dates = r);
    _charger();
  }

  /// Total affiché = même règle que le chiffre d'affaires : annulations et avoirs
  /// d'annulation ignorés, retours déduits, commandes et proformas non comptées.
  double _montantCompte(DocumentResume d) {
    if (d.estAnnule || d.estAvoirAnnulation) return 0;
    if (widget.types.length == 1) return d.totalTtc;
    return d.type.effetCompte * d.totalTtc;
  }

  Future<void> _nouveau() async {
    final t = widget.typeNouveau!;
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => t.estVente ? PosPage(type: t) : DocumentSaisiePage(type: t)),
    );
    _charger();
  }

  @override
  Widget build(BuildContext context) {
    final total = _docs.fold<double>(0, (s, d) => s + _montantCompte(d));
    final dates = _dates;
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
        ChampRecherche(
          controller: _recherche,
          hint: 'Client, article, date ou n°…',
          onChanged: (_) {
            _debounce?.cancel();
            _debounce = Timer(const Duration(milliseconds: 300), _charger);
            setState(() {});
          },
        ),
        Row(children: [
          PopupMenuButton<bool>(
            tooltip: 'Choisir une date',
            icon: const Icon(Icons.calendar_month, color: AppColors.vente, size: 30),
            onSelected: (unJour) => unJour ? _choisirJour() : _choisirPeriode(),
            itemBuilder: (_) => const [
              PopupMenuItem(value: true, child: Text('Un jour')),
              PopupMenuItem(value: false, child: Text('Une période (du… au…)')),
            ],
          ),
          Expanded(
            child: dates == null
                ? PeriodeSelecteur(
                    valeur: _periode,
                    onChanged: (p) {
                      setState(() => _periode = p);
                      _charger();
                    },
                  )
                : Align(
                    alignment: Alignment.centerLeft,
                    child: InputChip(
                      label: Text(memeJour(dates.start, dates.end)
                          ? 'Le ${fmtJour(dates.start)}'
                          : '${fmtJour(dates.start)} → ${fmtJour(dates.end)}'),
                      selected: true,
                      showCheckmark: false,
                      onPressed: _choisirPeriode,
                      onDeleted: () {
                        setState(() => _dates = null);
                        _charger();
                      },
                    ),
                  ),
          ),
        ]),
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
  const _CarteDocument({required this.doc, required this.onTap, this.onLongPress});
  final DocumentResume doc;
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
    final nom = (d.tiersNom != null && d.tiersNom!.isNotEmpty) ? d.tiersNom! : d.type.libelle;
    final (String, Color)? etat = d.estAnnule
        ? ('Annulé', AppColors.supprimer)
        : d.estAvoirAnnulation
            ? ('Avoir (vente annulée)', AppColors.texteSecondaire)
            : d.statut == 'TRANSFORME'
                ? ('Transformé', AppColors.ajouter)
                : d.type.avecPaiement && !d.estSolde
                    ? ('Reste ${fmtMonnaie(d.resteAPayer)}', AppColors.supprimer)
                    : null;
    return Card(
      color: d.estAnnule ? const Color(0xFFF5F5F5) : null,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            // Photo du client (si présente), sinon le sigle du type de document
            VignettePhoto(
              chemin: d.tiersType == 'C' && d.tiersId != null ? PhotoService.instance.photoClient(d.tiersId!) : null,
              repli: CircleAvatar(
                backgroundColor: couleur.withValues(alpha: 0.12),
                child: Text(d.type.prefixe, style: TextStyle(color: couleur, fontWeight: FontWeight.w800, fontSize: 13)),
              ),
              taille: 48,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(nom,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        decoration: d.estAnnule ? TextDecoration.lineThrough : null)),
                // Sous le nom : la date seulement (le numéro est dans la fiche)
                Text(fmtJour(d.date), style: const TextStyle(fontSize: 14, color: AppColors.texteSecondaire)),
                const SizedBox(height: 4),
                Wrap(spacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text(fmtMonnaie(d.totalTtc), style: const TextStyle(fontWeight: FontWeight.w800)),
                  if (etat != null)
                    Text(etat.$1, style: TextStyle(fontSize: 13, color: etat.$2, fontWeight: FontWeight.w700)),
                ]),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}
