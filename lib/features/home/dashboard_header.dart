// =============================================================================
//  Tableau de bord (v2)
// =============================================================================
//  • Date du jour en toutes lettres : « Dimanche 15 novembre 2026 »
//  • Filtres Jour / Mois / Année (boutons segmentés)
//  • Cartes en relief : Chiffre d'affaires, Bénéfice de la période,
//    Bénéfice du mois (toujours visible), Ventes, Alertes stock
//  • LayoutBuilder : 2 cartes par ligne sur téléphone, 4 sur tablette ;
//    FittedBox : les montants rétrécissent au lieu de déborder.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:gestock_pos/core/constants/type_document.dart';
import 'package:gestock_pos/core/theme/app_colors.dart';
import 'package:gestock_pos/core/utils/formatters.dart';
import 'package:gestock_pos/core/widgets/carte_duo.dart';
import 'package:gestock_pos/core/widgets/relief_3d.dart';
import 'package:gestock_pos/data/repositories/dashboard_repository.dart';
import 'package:gestock_pos/features/documents/document_list_page.dart';

class DashboardHeader extends StatefulWidget {
  const DashboardHeader({super.key, this.onAlertesTap});

  /// Appui sur la carte "Alertes stock" → ouvre la liste des ruptures.
  final VoidCallback? onAlertesTap;

  @override
  State<DashboardHeader> createState() => _DashboardHeaderState();
}

class _DashboardHeaderState extends State<DashboardHeader> {
  final _repo = DashboardRepository();
  Periode _periode = Periode.jour;
  late Future<TableauDeBord> _future;
  bool _montrer = false; // montants cachés par défaut
  DateTimeRange? _intervalle; // intervalle du calendrier pour la carte Bénéfice
  StatsPeriode? _statsIntervalle;

  @override
  void initState() {
    super.initState();
    _future = _repo.charger(_periode);
  }

  void _changerPeriode(Periode p) => setState(() {
        _periode = p;
        _future = _repo.charger(p); // nouvelle requête seulement quand le filtre change
      });

  String get _suffixe => switch (_periode) {
        Periode.jour => 'du jour',
        Periode.mois => 'du mois',
        Periode.annee => 'de l\'année',
      };

  /// Calendrier : choisir un jour ou un intervalle pour le bénéfice.
  Future<void> _choisirIntervalleBenefice() async {
    final maintenant = DateTime.now();
    final r = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(maintenant.year + 1),
      initialDateRange: _intervalle,
      locale: const Locale('fr'),
    );
    if (r == null) return;
    final debut = DateTime(r.start.year, r.start.month, r.start.day);
    final fin = DateTime(r.end.year, r.end.month, r.end.day).add(const Duration(days: 1));
    final stats = await _repo.stats(debut, fin);
    if (!mounted) return;
    setState(() {
      _intervalle = r;
      _statsIntervalle = stats;
    });
  }

  void _effacerIntervalleBenefice() => setState(() {
        _intervalle = null;
        _statsIntervalle = null;
      });

  Future<void> _ouvrirHistorique() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => const DocumentListPage(
          titre: 'Historique des ventes',
          types: [
            TypeDocument.venteComptoir,
            TypeDocument.bonLivraison,
            TypeDocument.factureVente,
            TypeDocument.retourClient,
            TypeDocument.commandeClient,
            TypeDocument.proforma,
            TypeDocument.avoir,
          ],
        ),
      ),
    );
    if (!mounted) return;
    // Une vente a pu être modifiée : on recalcule les chiffres affichés
    _changerPeriode(_periode);
    final i = _intervalle;
    if (i == null) return;
    final stats = await _repo.stats(i.start, DateTime(i.end.year, i.end.month, i.end.day + 1));
    if (mounted) setState(() => _statsIntervalle = stats);
  }

  /// Ligne au-dessus de la carte Bénéfice : calendrier et accès à l'historique.
  Widget _enteteBenefice() {
    final f = DateFormat('dd/MM/yy');
    final i = _intervalle;
    return Row(children: [
      Expanded(
        child: Text(
          i == null ? 'Bénéfice ${_suffixe}' : 'Bénéfice du ${f.format(i.start)} au ${f.format(i.end)}',
          style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.texte),
        ),
      ),
      IconButton(
        tooltip: 'Choisir une date ou un intervalle',
        icon: Icon(Icons.date_range, color: i != null ? AppColors.vente : null),
        onPressed: _choisirIntervalleBenefice,
      ),
      if (i != null)
        IconButton(
          tooltip: 'Revenir à la période',
          icon: const Icon(Icons.close),
          onPressed: _effacerIntervalleBenefice,
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final maintenant = DateTime.now();
    final dateTexte = DateFormat('EEEE d MMMM y', 'fr_FR').format(maintenant);
    final dateMaj = dateTexte[0].toUpperCase() + dateTexte.substring(1);

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // --- Marque GHA Stock DZ (logo v2c) ---
          Row(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.asset('assets/logo/gha_icone.png', width: 44, height: 44),
            ),
            const SizedBox(width: 10),
            const Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text.rich(TextSpan(children: [
                  TextSpan(text: 'H.S ', style: TextStyle(color: AppColors.vente)),
                  TextSpan(text: 'Gestion Pro', style: TextStyle(color: AppColors.ajouter, fontStyle: FontStyle.italic)),
                ]), style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, letterSpacing: 1.5)),
              ),
            ),
          ]),
          const SizedBox(height: 10),

          // --- Date du jour ---
          Row(
            children: [
              const Icon(Icons.calendar_today, size: 18, color: AppColors.vente),
              const SizedBox(width: 8),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(dateMaj,
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.texte)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // --- Filtres Jour / Mois / Année ---
          SegmentedButton<Periode>(
            segments: [
              for (final p in Periode.values) ButtonSegment(value: p, label: Text(p.libelle)),
            ],
            selected: {_periode},
            showSelectedIcon: false,
            onSelectionChanged: (s) => _changerPeriode(s.first),
            style: ButtonStyle(
              backgroundColor: WidgetStateProperty.resolveWith((states) =>
                  states.contains(WidgetState.selected) ? AppColors.vente : AppColors.surface),
              foregroundColor: WidgetStateProperty.resolveWith((states) =>
                  states.contains(WidgetState.selected) ? Colors.white : AppColors.texte),
              elevation: const WidgetStatePropertyAll(2),
              shadowColor: const WidgetStatePropertyAll(Colors.black26),
            ),
          ),
          const SizedBox(height: 12),

          // --- Cartes de statistiques ---
          FutureBuilder<TableauDeBord>(
            future: _future,
            builder: (context, snap) {
              if (snap.hasError) {
                return Text('Erreur : ${snap.error}', style: const TextStyle(color: AppColors.supprimer));
              }
              if (!snap.hasData) {
                return const SizedBox(height: 180, child: Center(child: CircularProgressIndicator()));
              }
              final t = snap.data!;
              final s = t.periode;
              // Bénéfice : intervalle du calendrier si choisi, sinon la période en cours
              final b = _statsIntervalle ?? s;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Bouton œil : affiche ou cache les montants (cachés par défaut)
                  Row(children: [
                    Expanded(
                      child: Text('Chiffres $_suffixe',
                          style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.texte)),
                    ),
                    IconButton(
                      tooltip: 'Historique des ventes',
                      icon: const Icon(Icons.history, color: AppColors.vente),
                      onPressed: () => _ouvrirHistorique(),
                    ),
                    IconButton(
                      tooltip: _montrer ? 'Cacher les montants' : 'Afficher les montants',
                      icon: Icon(_montrer ? Icons.visibility_off : Icons.visibility, color: AppColors.vente),
                      onPressed: () => setState(() => _montrer = !_montrer),
                    ),
                  ]),
                  CarteDuo(
                    titre: 'Chiffre d\'affaires',
                    icone: Icons.point_of_sale,
                    couleur: AppColors.vente,
                    ventesTotales: b.chiffreAffairesTtc,
                    encaisse: b.encaisse,
                    visible: _montrer,
                    pied: 'HT : ${_montrer ? fmtMonnaie(b.chiffreAffairesHt) : '••••••'}',
                  ),
                  const SizedBox(height: 10),
                  _enteteBenefice(),
                  CarteDuo(
                    titre: 'Bénéfice',
                    icone: Icons.trending_up,
                    couleur: b.benefice >= 0 ? AppColors.ajouter : AppColors.supprimer,
                    ventesTotales: b.benefice,
                    encaisse: b.beneficeEncaisse,
                    visible: _montrer,
                    pied: 'Marge : ${_montrer ? '${fmtQte(round2(b.tauxMarge))} %' : '••••••'}',
                  ),
                  const SizedBox(height: 10),
                  _CarteStat(
                    titre: 'Ventes $_suffixe',
                    valeur: '${s.nbVentes}',
                    sousTitre: 'Encaissé : ${_montrer ? fmtMonnaie(s.encaisse) : '••••••'}',
                    icone: Icons.receipt_long,
                    couleur: AppColors.achat,
                  ),
                  const SizedBox(height: 10),
                  if (t.nbAlertesStock > 0) ...[
                      const SizedBox(height: 4),
                      Relief3D(
                        onTap: widget.onAlertesTap,
                        couleur: const Color(0xFFFFF3E0),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        child: Row(children: [
                          const Icon(Icons.warning_amber_rounded, color: AppColors.alerte),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              '${t.nbAlertesStock} article(s) en rupture ou sous le seuil',
                              style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.texte),
                            ),
                          ),
                          const Icon(Icons.chevron_right, color: AppColors.alerte),
                        ]),
                      ),
                    ],
                  ],
                );
            },
          ),
          // Nom en arabe, en bas de l'accueil
          const SizedBox(height: 16),
          const Center(
            child: Text('إدارة H.S برو',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.texteSecondaire)),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

/// Carte de statistique en relief. Hauteur fixe + FittedBox = jamais de débordement.
class _CarteStat extends StatelessWidget {
  const _CarteStat({
    required this.titre,
    required this.valeur,
    required this.sousTitre,
    required this.icone,
    required this.couleur,
  });
  final String titre;
  final String valeur;
  final String sousTitre;
  final IconData icone;
  final Color couleur;

  @override
  Widget build(BuildContext context) {
    return Relief3D(
      padding: const EdgeInsets.all(12),
      child: SizedBox(
        height: 92,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(color: couleur.withValues(alpha: 0.12), shape: BoxShape.circle),
                child: Icon(icone, size: 18, color: couleur),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(titre,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: AppColors.texteSecondaire, height: 1.1)),
              ),
            ]),
            const Spacer(),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(valeur, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: couleur)),
            ),
            Text(sousTitre,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11, color: AppColors.texteSecondaire)),
          ],
        ),
      ),
    );
  }
}
