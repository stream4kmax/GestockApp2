// =============================================================================
//  Tâche 6 — PhotoService : photos des clients et des articles
// =============================================================================
//  CONTRAINTE RESPECTÉE : aucune image dans SQLite.
//   • Les images sont enregistrées dans le stockage INTERNE de l'application :
//       <documents de l'app>/photos/clients/<id_client>.jpg
//       <documents de l'app>/photos/articles/<id_article>_<horodatage>.jpg
//   • Articles : seul le CHEMIN est enregistré, dans la colonne existante
//     articles.image_path (déjà présente depuis l'étape 1).
//   • Clients : aucune colonne à ajouter (structure de la base inchangée) :
//     le fichier porte l'identifiant du client, on le retrouve par son nom.
//
//  OPTIMISATION :
//   • Image réduite à 800 px maximum et compressée (qualité 75 %) au moment
//     du choix → ~50 à 150 Ko au lieu de 3 à 8 Mo pour une photo de téléphone ;
//   • La liste des clients ayant une photo est lue UNE fois au démarrage
//     (pas d'accès disque pendant le défilement des listes) ;
//   • Affichage via ResizeImage (voir VignettePhoto) : la mémoire utilisée
//     correspond à la taille affichée, pas à la taille du fichier.
// =============================================================================

import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class PhotoService {
  PhotoService._();
  static final PhotoService instance = PhotoService._();

  final ImagePicker _picker = ImagePicker();
  Directory? _racine;
  final Set<String> _clientsAvecPhoto = {};

  Directory get _dossierClients => Directory(p.join(_racine!.path, 'clients'));
  Directory get _dossierArticles => Directory(p.join(_racine!.path, 'articles'));

  /// À appeler une fois au démarrage (main.dart).
  Future<void> initialiser() async {
    try {
      final docs = await getApplicationDocumentsDirectory();
      _racine = Directory(p.join(docs.path, 'photos'));
      await _dossierClients.create(recursive: true);
      await _dossierArticles.create(recursive: true);
      _clientsAvecPhoto
        ..clear()
        ..addAll(_dossierClients
            .listSync()
            .whereType<File>()
            .map((f) => p.basenameWithoutExtension(f.path)));
    } catch (_) {
      // En cas d'erreur de stockage, l'application fonctionne sans photos.
      _racine = null;
    }
  }

  bool get disponible => _racine != null;

  /// Ouvre l'appareil photo ou la galerie. Renvoie le chemin TEMPORAIRE de
  /// l'image déjà réduite et compressée, ou null si l'utilisateur annule.
  Future<String?> choisir(ImageSource source) async {
    final x = await _picker.pickImage(
      source: source,
      maxWidth: 800,
      maxHeight: 800,
      imageQuality: 75,
      preferredCameraDevice: CameraDevice.rear,
    );
    return x?.path;
  }

  // ------------------------------------------------------------------ Clients

  String cheminClient(String clientId) => p.join(_dossierClients.path, '$clientId.jpg');

  /// Chemin de la photo du client, ou null s'il n'en a pas (sans accès disque).
  String? photoClient(String clientId) =>
      disponible && _clientsAvecPhoto.contains(clientId) ? cheminClient(clientId) : null;

  /// Copie l'image temporaire comme photo du client.
  Future<String?> enregistrerClient(String clientId, String cheminTemporaire) async {
    if (!disponible) return null;
    final dest = cheminClient(clientId);
    await File(cheminTemporaire).copy(dest);
    // Même chemin qu'avant → on vide le cache d'image pour afficher la nouvelle
    await FileImage(File(dest)).evict();
    PaintingBinding.instance.imageCache.clear();
    _clientsAvecPhoto.add(clientId);
    return dest;
  }

  Future<void> supprimerClient(String clientId) async {
    if (!disponible) return;
    final f = File(cheminClient(clientId));
    if (await f.exists()) await f.delete();
    PaintingBinding.instance.imageCache.clear();
    _clientsAvecPhoto.remove(clientId);
  }

  // ------------------------------------------------------------------ Articles

  /// Copie l'image temporaire comme photo de l'article. Le nom contient
  /// l'heure : chaque nouvelle photo a un chemin unique (pas de souci de cache).
  /// L'ancienne photo est supprimée pour ne pas encombrer le téléphone.
  Future<String?> enregistrerArticle(String articleId, String cheminTemporaire, {String? ancienChemin}) async {
    if (!disponible) return null;
    final dest = p.join(_dossierArticles.path, '${articleId}_${DateTime.now().millisecondsSinceEpoch}.jpg');
    await File(cheminTemporaire).copy(dest);
    await supprimerFichier(ancienChemin);
    return dest;
  }

  /// Supprime un fichier photo (seulement s'il est dans le dossier photos).
  Future<void> supprimerFichier(String? chemin) async {
    if (chemin == null || !disponible || !p.isWithin(_racine!.path, chemin)) return;
    final f = File(chemin);
    if (await f.exists()) await f.delete();
  }
}
