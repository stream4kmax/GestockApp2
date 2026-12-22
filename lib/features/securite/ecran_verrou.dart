// =============================================================================
//  Écran de verrouillage : demandé à l'ouverture si un mot de passe existe.
//  « Mot de passe oublié ? » → code de récupération → nouveau mot de passe.
// =============================================================================

import 'package:flutter/material.dart';

import 'package:gestock_pos/core/theme/app_colors.dart';
import 'package:gestock_pos/features/home/home_shell.dart';
import 'package:gestock_pos/features/securite/securite_options.dart';
import 'package:gestock_pos/services/securite_service.dart';

/// Premier écran de l'app : verrouille si un mot de passe est défini.
class PorteSecurite extends StatefulWidget {
  const PorteSecurite({super.key});

  @override
  State<PorteSecurite> createState() => _PorteSecuriteState();
}

class _PorteSecuriteState extends State<PorteSecurite> {
  bool? _verrouille; // null = on ne sait pas encore

  @override
  void initState() {
    super.initState();
    SecuriteService.instance.actif.then((a) {
      if (mounted) setState(() => _verrouille = a);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_verrouille == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_verrouille == true) {
      return EcranVerrou(onDeverrouille: () => setState(() => _verrouille = false));
    }
    return const HomeShell();
  }
}

class EcranVerrou extends StatefulWidget {
  const EcranVerrou({super.key, required this.onDeverrouille});

  final VoidCallback onDeverrouille;

  @override
  State<EcranVerrou> createState() => _EcranVerrouState();
}

class _EcranVerrouState extends State<EcranVerrou> {
  final _mdp = TextEditingController();
  final _code = TextEditingController();
  final _nouveau = TextEditingController();
  final _confirme = TextEditingController();
  bool _modeRecuperation = false;
  String? _erreur;

  Future<void> _ouvrir() async {
    final ok = await SecuriteService.instance.verifierMotDePasse(_mdp.text);
    if (!mounted) return;
    if (ok) {
      widget.onDeverrouille();
    } else {
      setState(() => _erreur = 'Mot de passe incorrect');
      _mdp.clear();
    }
  }

  Future<void> _reinitialiser() async {
    if (_nouveau.text.length < 4) {
      setState(() => _erreur = 'Le nouveau mot de passe doit avoir 4 caractères minimum');
      return;
    }
    if (_nouveau.text != _confirme.text) {
      setState(() => _erreur = 'Les deux mots de passe ne sont pas identiques');
      return;
    }
    final ok = await SecuriteService.instance.verifierCodeRecuperation(_code.text);
    if (!mounted) return;
    if (!ok) {
      setState(() => _erreur = 'Code de récupération incorrect');
      return;
    }
    // Nouveau mot de passe + nouveau code de récupération (l'ancien ne sert plus)
    final nouveauCode = await SecuriteService.instance.definirMotDePasse(_nouveau.text);
    if (!mounted) return;
    await afficherCodeRecuperation(context, nouveauCode);
    if (mounted) widget.onDeverrouille();
  }

  @override
  void dispose() {
    _mdp.dispose();
    _code.dispose();
    _nouveau.dispose();
    _confirme.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Icon(Icons.lock, size: 64, color: AppColors.vente),
                const SizedBox(height: 8),
                const Text('H.S Gestion Pro',
                    textAlign: TextAlign.center, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                const SizedBox(height: 24),
                if (!_modeRecuperation) ...[
                  TextField(
                    controller: _mdp,
                    obscureText: true,
                    autofocus: true,
                    decoration: const InputDecoration(labelText: 'Mot de passe'),
                    onSubmitted: (_) => _ouvrir(),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(onPressed: _ouvrir, child: const Text('Ouvrir')),
                  TextButton(
                    onPressed: () => setState(() {
                      _modeRecuperation = true;
                      _erreur = null;
                    }),
                    child: const Text('Mot de passe oublié ?'),
                  ),
                ] else ...[
                  const Text('Entrez le code de récupération noté à la création, puis choisissez un nouveau mot de passe.',
                      textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _code,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(labelText: 'Code de récupération'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _nouveau,
                    obscureText: true,
                    decoration: const InputDecoration(labelText: 'Nouveau mot de passe'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _confirme,
                    obscureText: true,
                    decoration: const InputDecoration(labelText: 'Confirmez le nouveau mot de passe'),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(onPressed: _reinitialiser, child: const Text('Réinitialiser et ouvrir')),
                  TextButton(
                    onPressed: () => setState(() {
                      _modeRecuperation = false;
                      _erreur = null;
                    }),
                    child: const Text('Retour'),
                  ),
                ],
                if (_erreur != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(_erreur!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: AppColors.supprimer, fontWeight: FontWeight.w700)),
                  ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
