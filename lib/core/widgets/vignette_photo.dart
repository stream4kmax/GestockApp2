// =============================================================================
//  Tâche 6 — VignettePhoto + choix de la source (appareil photo / galerie)
// =============================================================================

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'package:gestock_pos/core/theme/app_colors.dart';

/// Affiche une photo enregistrée (ronde ou carrée) ; si le chemin est vide ou
/// le fichier absent, affiche `repli` (initiale, icône…).
/// ResizeImage : l'image est décodée à la taille affichée → peu de mémoire,
/// défilement fluide même avec des centaines d'articles.
class VignettePhoto extends StatelessWidget {
  const VignettePhoto({super.key, required this.chemin, required this.repli, this.taille = 44, this.rond = true});

  final String? chemin;
  final Widget repli;
  final double taille;
  final bool rond;

  @override
  Widget build(BuildContext context) {
    final c = chemin;
    if (c == null || c.isEmpty) return SizedBox(width: taille, height: taille, child: repli);
    final pixels = (taille * MediaQuery.devicePixelRatioOf(context)).round();
    final image = Image(
      image: ResizeImage(FileImage(File(c)), width: pixels, height: pixels, policy: ResizeImagePolicy.fit),
      width: taille,
      height: taille,
      fit: BoxFit.cover,
      gaplessPlayback: true,
      errorBuilder: (_, __, ___) => SizedBox(width: taille, height: taille, child: repli), // fichier supprimé
    );
    return rond
        ? ClipOval(child: image)
        : ClipRRect(borderRadius: BorderRadius.circular(taille / 5), child: image);
  }
}

enum ActionPhoto { camera, galerie, supprimer }

/// Feuille « Prendre une photo / Choisir une image / Supprimer ».
Future<ActionPhoto?> choisirActionPhoto(BuildContext context, {required bool aDejaUnePhoto}) {
  return showModalBottomSheet<ActionPhoto>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(
          leading: const Icon(Icons.photo_camera, color: AppColors.vente),
          title: const Text('Prendre une photo'),
          onTap: () => Navigator.pop(ctx, ActionPhoto.camera),
        ),
        ListTile(
          leading: const Icon(Icons.photo_library, color: AppColors.ajouter),
          title: const Text('Choisir une image'),
          onTap: () => Navigator.pop(ctx, ActionPhoto.galerie),
        ),
        if (aDejaUnePhoto)
          ListTile(
            leading: const Icon(Icons.delete, color: AppColors.supprimer),
            title: const Text('Supprimer la photo', style: TextStyle(color: AppColors.supprimer)),
            onTap: () => Navigator.pop(ctx, ActionPhoto.supprimer),
          ),
      ]),
    ),
  );
}

/// Convertit l'action en source pour image_picker.
ImageSource? sourcePour(ActionPhoto a) => switch (a) {
      ActionPhoto.camera => ImageSource.camera,
      ActionPhoto.galerie => ImageSource.gallery,
      ActionPhoto.supprimer => null,
    };

/// Zone photo cliquable (fiche client / fiche article) avec pastille « appareil ».
class ZonePhoto extends StatelessWidget {
  const ZonePhoto({super.key, required this.chemin, required this.repli, required this.onTap, this.taille = 96, this.rond = true});

  final String? chemin;
  final Widget repli;
  final VoidCallback onTap;
  final double taille;
  final bool rond;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: GestureDetector(
        onTap: onTap,
        child: Stack(clipBehavior: Clip.none, children: [
          Container(
            decoration: BoxDecoration(
              shape: rond ? BoxShape.circle : BoxShape.rectangle,
              borderRadius: rond ? null : BorderRadius.circular(taille / 5),
              boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 8, offset: Offset(0, 4))],
            ),
            child: VignettePhoto(chemin: chemin, repli: repli, taille: taille, rond: rond),
          ),
          Positioned(
            right: -4,
            bottom: -4,
            child: CircleAvatar(
              radius: 18,
              backgroundColor: AppColors.vente,
              child: const Icon(Icons.photo_camera, color: Colors.white, size: 18),
            ),
          ),
        ]),
      ),
    );
  }
}
