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

import 'package:gestock_pos/core/theme/app_colors.dart';
import 'package:gestock_pos/core/utils/formatters.dart';
import 'package:gestock_pos/core/widgets/relief_3d.dart';
import 'package:gestock_pos/data/repositories/dashboard_repository.dart';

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
                      tooltip: _montrer ? 'Cacher les montants' : 'Afficher les montants',
                      icon: Icon(_montrer ? Icons.visibility_off : Icons.visibility, color: AppColors.vente),
                      onPressed: () => setState(() => _montrer = !_montrer),
                    ),
                  ]),
                  _CarteDuo(
                    titre: 'Chiffre d\'affaires',
                    icone: Icons.point_of_sale,
                    couleur: AppColors.vente,
                    ventesTotales: s.chiffreAffairesTtc,
                    encaisse: s.encaisse,
                    visible: _montrer,
                    pied: 'HT : ${_montrer ? fmtMonnaie(s.chiffreAffairesHt) : '••••••'}',
                  ),
                  const SizedBox(height: 10),
                  _CarteDuo(
                    titre: 'Bénéfice',
                    icone: Icons.trending_up,
                    couleur: s.benefice >= 0 ? AppColors.ajouter : AppColors.supprimer,
                    ventesTotales: s.benefice,
                    encaisse: s.beneficeEncaisse,
                    visible: _montrer,
                    pied: 'Marge : ${_montrer ? '${fmtQte(round2(s.tauxMarge))} %' : '••••••'}',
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
          const Directionality(
            textDirection: TextDirection.rtl,
            child: Center(
              child: Text('إدارة H.S برو',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.texteSecondaire)),
            ),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

/// Carte à deux colonnes : « Ventes totales » à gauche, « Encaissé » à droite.
class _CarteDuo extends StatelessWidget {
  const _CarteDuo({
    required this.titre,
    required this.icone,
    required this.couleur,
    required this.ventesTotales,
    required this.encaisse,
    required this.visible,
    required this.pied,
  });
  final String titre;
  final IconData icone;
  final Color couleur;
  final double ventesTotales;
  final double encaisse;
  final bool visible;
  final String pied;

  Widget _colonne(String libelle, double montant) => Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(libelle, style: const TextStyle(fontSize: 12, color: AppColors.texteSecondaire)),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(visible ? fmtMonnaie(montant) : '••••••',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: couleur)),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Relief3D(
      padding: const EdgeInsets.all(12),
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
            Text(titre, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.texte)),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            _colonne('Ventes totales', ventesTotales),
            const SizedBox(width: 10),
            _colonne('Encaissé', encaisse),
          ]),
          const Divider(height: 14),
          // Total : somme des deux colonnes (ventes totales + encaissé)
          Row(children: [
            const Expanded(
              child: Text('Total',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.texteSecondaire)),
            ),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(visible ? fmtMonnaie(ventesTotales + encaisse) : '••••••',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: couleur)),
              ),
            ),
          ]),
          const SizedBox(height: 4),
          Text(pied, style: const TextStyle(fontSize: 11, color: AppColors.texteSecondaire)),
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
