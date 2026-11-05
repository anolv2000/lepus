// Logo de la ferme : affichage (rond, initiales si absent) et choix d'une image sur l'appareil.
import 'package:flutter/material.dart' hide Text, InputDecoration;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../app/session.dart';
import '../app/theme.dart';
import '../data/comptes.dart';
import '../data/modeles.dart';
import '../data/regroupement.dart';
import 'etats.dart';
import 'lepus_ui.dart';
import '../i18n/i18n.dart';

/// Logo rond d'une ferme ; ses initiales si elle n'a pas de logo (ou s'il ne se charge pas).
class LogoFerme extends ConsumerWidget {
  const LogoFerme({super.key, required this.nom, this.chemin, this.octets, this.taille = 42});

  final String nom;
  final String? chemin;

  /// Image choisie, pas encore déposée (aperçu).
  final LogoChoisi? octets;
  final double taille;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tons;
    // Le client n'est lu que s'il y a un logo (écrans testés sans serveur)
    final url = chemin == null ? null : urlLogo(ref.watch(supabaseProvider), chemin);
    final mots = nom.trim().split(RegExp(r'\s+')).where((m) => m.isNotEmpty && m.toLowerCase() != 'ferme').toList();
    final initiales = mots.isEmpty ? '?' : mots.take(2).map((m) => m[0].toUpperCase()).join();
    final repli = Center(
      child: Text(initiales, style: TextStyle(fontSize: taille * 0.36, fontWeight: FontWeight.w700, color: t.accent)),
    );
    return Container(
      width: taille,
      height: taille,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(shape: BoxShape.circle, color: context.estSombre ? t.accentFond : t.pale, border: Border.all(color: t.bordure)),
      child: octets != null
          ? Image.memory(octets!.octets, fit: BoxFit.cover)
          : url != null
              ? Image.network(url, fit: BoxFit.cover, errorBuilder: (_, _, _) => repli)
              : repli,
    );
  }
}

/// Choisit une image (galerie ou fichiers), réduite à 512 px ; 1 Mo au plus.
Future<LogoChoisi?> choisirLogo(BuildContext context) async {
  try {
    final fichier = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 512, maxHeight: 512, imageQuality: 85);
    if (fichier == null) return null;
    final octets = await fichier.readAsBytes();
    if (octets.lengthInBytes > 1024 * 1024) {
      if (context.mounted) afficherMessage(context, 'Image trop lourde (1 Mo au plus) : choisissez-en une plus petite.', erreur: true);
      return null;
    }
    final nom = fichier.name.toLowerCase();
    final mime = fichier.mimeType ??
        (nom.endsWith('.png')
            ? 'image/png'
            : nom.endsWith('.webp')
                ? 'image/webp'
                : 'image/jpeg');
    if (!['image/png', 'image/jpeg', 'image/webp'].contains(mime)) {
      if (context.mounted) afficherMessage(context, 'Format non accepté : PNG, JPEG ou WebP.', erreur: true);
      return null;
    }
    return LogoChoisi(octets: octets, mime: mime);
  } catch (e) {
    if (context.mounted) afficherMessage(context, 'Image impossible à ouvrir : $e', erreur: true);
    return null;
  }
}

/// Bloc « Logo de la ferme » des formulaires : aperçu, Choisir / Changer, Retirer.
class ChoixLogo extends StatelessWidget {
  const ChoixLogo({super.key, required this.nomFerme, required this.logo, required this.onChoix});

  final String nomFerme;
  final LogoChoisi? logo;
  final ValueChanged<LogoChoisi?> onChoix;

  @override
  Widget build(BuildContext context) {
    final t = context.tons;
    return Row(children: [
      LogoFerme(nom: nomFerme.isEmpty ? '?' : nomFerme, octets: logo, taille: 64),
      const SizedBox(width: 14),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Logo de la ferme', style: TextStyle(fontWeight: FontWeight.w600)),
          Text('Facultatif · PNG, JPEG ou WebP', style: TextStyle(fontSize: 12, color: t.texteDiscret)),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 4, children: [
            OutlinedButton.icon(
              onPressed: () async {
                final choisi = await choisirLogo(context);
                if (choisi != null) onChoix(choisi);
              },
              icon: const Icon(Icons.image_outlined, size: 18),
              label: Text(logo == null ? 'Choisir une image' : 'Changer'),
            ),
            if (logo != null) TextButton(onPressed: () => onChoix(null), child: const Text('Retirer')),
          ]),
        ]),
      ),
    ]);
  }
}

/// Image du logo pour les lignes de liste (LigneV2.image) ; null si la ferme n'a pas de logo.
ImageProvider? imageLogo(WidgetRef ref, String? chemin) {
  if (chemin == null) return null;
  final url = urlLogo(ref.read(supabaseProvider), chemin);
  return url == null ? null : NetworkImage(url);
}

/// Paramètres › Ferme : logo actuel, Changer / Retirer (propriétaire et administrateur).
class CarteLogoFerme extends ConsumerStatefulWidget {
  const CarteLogoFerme({super.key, required this.ferme});
  final MaFerme ferme;

  @override
  ConsumerState<CarteLogoFerme> createState() => _CarteLogoFermeState();
}

class _CarteLogoFermeState extends ConsumerState<CarteLogoFerme> {
  bool _enCours = false;
  late String? _chemin = widget.ferme.logo; // à jour aussitôt après un changement

  Future<void> _modifier({required bool retirer}) async {
    final f = widget.ferme;
    LogoChoisi? choisi;
    if (!retirer) {
      choisi = await choisirLogo(context);
      if (choisi == null) return;
    }
    setState(() => _enCours = true);
    try {
      final client = ref.read(supabaseProvider);
      final chemin = retirer ? null : await deposerLogo(client, fermeId: f.id, logo: choisi!);
      if (retirer) await retirerLogo(client, fermeId: f.id);
      setState(() => _chemin = chemin);
      // La ferme ouverte porte le nouveau logo (en-tête, listes)
      ref.read(sessionProvider).choisirFerme(
          MaFerme(id: f.id, nom: f.nom, localite: f.localite, role: f.role, logo: chemin));
      rafraichirCompte(ref);
      if (mounted) afficherMessage(context, retirer ? 'Logo retiré.' : 'Logo enregistré.');
    } catch (e) {
      if (mounted) afficherMessage(context, 'Logo non enregistré : ${messageLisible(e)}', erreur: true);
    } finally {
      if (mounted) setState(() => _enCours = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.ferme;
    final t = context.tons;
    return CarteVerre(
      child: Row(children: [
        LogoFerme(nom: f.nom, chemin: _chemin, taille: 64),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Logo de la ferme', style: TextStyle(fontWeight: FontWeight.w600)),
            Text(_chemin == null ? 'Pas encore de logo · PNG, JPEG ou WebP' : 'Affiché dans l\'application et sur l\'écran d\'inscription',
                style: TextStyle(fontSize: 12, color: t.texteDiscret)),
            const SizedBox(height: 6),
            if (_enCours)
              const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
            else
              Wrap(spacing: 8, runSpacing: 4, children: [
                OutlinedButton.icon(
                  onPressed: () => _modifier(retirer: false),
                  icon: const Icon(Icons.image_outlined, size: 18),
                  label: Text(_chemin == null ? 'Ajouter un logo' : 'Changer'),
                ),
                if (_chemin != null) TextButton(onPressed: () => _modifier(retirer: true), child: const Text('Retirer')),
              ]),
          ]),
        ),
      ]),
    );
  }
}
