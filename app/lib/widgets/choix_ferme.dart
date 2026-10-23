// Choix de la ferme à rejoindre (inscription et « Rejoindre une ferme ») : recherche par nom ou localité.
import 'package:flutter/material.dart' hide Text, InputDecoration;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/comptes.dart';
import 'etats.dart';
import '../i18n/i18n.dart';

class ChoixFermeInscription extends ConsumerWidget {
  const ChoixFermeInscription({super.key, required this.ferme, required this.onChoix});

  final FermeInscription? ferme;
  final ValueChanged<FermeInscription?> onChoix;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fermes = ref.watch(fermesInscriptionProvider);
    return fermes.when(
      loading: () => const Padding(padding: EdgeInsets.symmetric(vertical: 20), child: LinearProgressIndicator()),
      error: (e, _) => EtatErreur(erreur: e, reessayer: () => ref.invalidate(fermesInscriptionProvider)),
      data: (liste) => FormField<FermeInscription>(
        validator: (_) => ferme == null ? tr('Choisissez votre ferme dans la liste') : null,
        builder: (etat) => Autocomplete<FermeInscription>(
          displayStringForOption: (f) => f.libelle,
          optionsBuilder: (v) {
            final q = v.text.trim().toLowerCase();
            return q.isEmpty ? liste : liste.where((f) => f.libelle.toLowerCase().contains(q));
          },
          onSelected: (f) {
            onChoix(f);
            etat.didChange(f);
          },
          fieldViewBuilder: (context, controle, focus, valider) => TextField(
            controller: controle,
            focusNode: focus,
            decoration: InputDecoration(
              labelText: 'Ferme',
              hintText: 'Nom ou localité',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: ferme == null ? null : const Icon(Icons.check_circle),
              errorText: etat.errorText,
              helperText: liste.isEmpty
                  ? 'Aucune ferme ouverte pour le moment'
                  : '${liste.length} ferme${liste.length > 1 ? 's' : ''} LEPUS',
            ),
            onChanged: (texte) {
              if (ferme != null && texte != ferme!.libelle) {
                onChoix(null);
                etat.didChange(null);
              }
            },
          ),
        ),
      ),
    );
  }
}
