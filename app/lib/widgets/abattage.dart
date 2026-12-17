// Abattage d'un lot (saisie) et congélateur (carcasses en stock, pertes, annulation).
import 'package:flutter/material.dart' hide Text, InputDecoration;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/session.dart';
import '../app/theme.dart';
import '../data/abattage.dart';
import '../data/depots.dart';
import '../data/elevage.dart';
import '../data/regroupement.dart';
import '../data/reproduction.dart';
import '../i18n/i18n.dart';
import 'etats.dart';
import 'formulaires_reproduction.dart';
import 'lepus_ui.dart';

Future<bool> ouvrirAbattage(BuildContext context, LotVue lot) async =>
    (await showDialog<bool>(context: context, builder: (_) => FormulaireAbattage(lot: lot))) ?? false;

// ---------------------------------------------------------------------
// Saisie de l'abattage
// ---------------------------------------------------------------------

class FormulaireAbattage extends ConsumerStatefulWidget {
  const FormulaireAbattage({super.key, required this.lot});
  final LotVue lot;

  @override
  ConsumerState<FormulaireAbattage> createState() => _FormulaireAbattageState();
}

/// Abattage d'un lot : seul le nombre de lapins abattus est demandé (date du jour).
/// Les lapins sortent du lot ; rien ne va au congélateur.
class _FormulaireAbattageState extends ConsumerState<FormulaireAbattage> {
  final _operation = nouvelleOperation();
  late final _nombreCtl = TextEditingController(text: '${widget.lot.effectif}');
  bool _enCours = false;

  @override
  void dispose() {
    _nombreCtl.dispose();
    super.dispose();
  }

  int get _nb => int.tryParse(_nombreCtl.text) ?? 0;

  Future<void> _valider() async {
    final nb = _nb;
    if (nb <= 0 || nb > widget.lot.effectif) {
      afficherMessage(context, 'Indiquez le nombre de lapins abattus (${widget.lot.effectif} au plus).', erreur: true);
      return;
    }
    final ferme = ref.read(sessionProvider).ferme!;
    final client = ref.read(supabaseProvider);
    setState(() => _enCours = true);
    try {
      Future<Map<String, dynamic>> envoyer(String? motif) => enregistrerAbattage(client,
          operationId: _operation, fermeId: ferme.id, lotId: widget.lot.id, date: DateTime.now(), nombre: nb, motifDerogation: motif);
      Map<String, dynamic> res;
      try {
        res = await envoyer(null);
      } catch (e) {
        // Lot sous délai d'attente : un responsable peut passer outre, avec un motif
        if (codeErreur(e) != 'DELAI_ATTENTE' || !peutDerogerAbattage(ferme.role) || !mounted) rethrow;
        final motif = await demanderMotif(context, '${messageLisible(e)}.\n\nAbattre quand même ? Le motif est gardé dans l\'historique.',
            titre: 'Délai d\'attente en cours');
        if (motif == null) return;
        res = await envoyer(motif);
      }
      await rafraichirElevage(ref, ferme.id);
      rafraichirCongelateur(ref, ferme.id);
      if (!mounted) return;
      // Morceaux séparés par « · » : chacun se traduit seul
      afficherMessage(
          context,
          [
            'Abattage ${res['code']} enregistré',
            '$nb lapin(s) abattu(s)',
            '${res['reste_lot']} restent dans le lot',
          ].join(' · '));
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) afficherMessage(context, messageLisible(e), erreur: true);
    } finally {
      if (mounted) setState(() => _enCours = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FormulaireCadre(
      titre: 'Abattage du lot ${widget.lot.code}',
      libelle: 'Enregistrer l\'abattage',
      enCours: _enCours,
      valider: _valider,
      enfants: [
        TextField(
          controller: _nombreCtl,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(labelText: 'Nombre de lapins abattus', helperText: 'Sur ${widget.lot.effectif}'),
          onChanged: (_) => setState(() {}),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------
// Congélateur (Stock › Congélateur)
// ---------------------------------------------------------------------

class SectionCongelateur extends ConsumerWidget {
  const SectionCongelateur({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ferme = ref.watch(sessionProvider).ferme!;
    final abattages = ref.watch(abattagesProvider(ferme.id));
    return abattages.when(
      loading: () => const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator())),
      error: (e, _) => EtatErreur(erreur: e, reessayer: () => rafraichirCongelateur(ref, ferme.id)),
      data: (tous) {
        final maintenant = DateTime.now();
        final aujourdhui = DateTime(maintenant.year, maintenant.month, maintenant.day);
        final enStock = tous.where((a) => a.enStock > 0).toList()..sort((a, b) => a.dateLimite.compareTo(b.dateLimite));
        final historique = tous.where((a) => a.enStock == 0).toList();
        final carcasses = enStock.fold<int>(0, (s, a) => s + a.enStock);
        final poids = enStock.fold<double>(0, (s, a) => s + a.poidsEnStockKg);
        final perimees = enStock.where((a) => a.dateLimite.isBefore(aujourdhui)).fold<int>(0, (s, a) => s + a.enStock);
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          CarteVerre(
            child: Row(children: [
              Icon(Icons.ac_unit, size: 34, color: context.tons.accent),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('$carcasses carcasse(s) au congélateur', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                  Text(
                    [
                      poids > 0 ? poidsTexte(poids) : 'Vide',
                      if (perimees > 0) '$perimees périmée(s) à sortir',
                    ].join(' · '),
                    style: TextStyle(color: perimees > 0 ? couleurV2(context, TonV2.rouge) : context.tons.texteDiscret),
                  ),
                ]),
              ),
            ]),
          ),
          const SizedBox(height: 14),
          if (enStock.isEmpty)
            const EtatVide(
              icone: Icons.ac_unit,
              message: 'Le congélateur est vide.',
            ),
          GrilleAdaptative(children: [
            for (final a in enStock) _CarteAbattage(abattage: a, aujourdhui: aujourdhui, role: ferme.role),
          ]),
          if (historique.isNotEmpty) ...[
            const SizedBox(height: 18),
            const TitreDeuxTons('Abattages', 'terminés'),
            const SizedBox(height: 10),
            GrilleAdaptative(children: [
              for (final a in historique.take(20)) _CarteAbattage(abattage: a, aujourdhui: aujourdhui, role: ferme.role),
            ]),
          ],
        ]);
      },
    );
  }
}

class _CarteAbattage extends ConsumerWidget {
  const _CarteAbattage({required this.abattage, required this.aujourdhui, required this.role});
  final AbattageVue abattage;
  final DateTime aujourdhui;
  final String role;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = abattage;
    final jours = a.dateLimite.difference(aujourdhui).inDays;
    final ton = a.enStock == 0
        ? TonV2.neutre
        : jours < 0
            ? TonV2.rouge
            : jours <= 30
                ? TonV2.or
                : TonV2.vert;
    final actions = <PopupMenuEntry<String>>[
      if (a.enStock > 0 && peutPerteCarcasses(role))
        const PopupMenuItem(value: 'perte', child: ListTile(leading: Icon(Icons.delete_outline), title: Text('Perte'))),
      if (a.annulable && peutAnnulerAbattage(role))
        const PopupMenuItem(value: 'annuler', child: ListTile(leading: Icon(Icons.undo), title: Text('Annuler l\'abattage'))),
    ];
    return LigneV2(
      icone: Icons.ac_unit,
      couleur: couleurV2(context, ton),
      titre: 'Abattage ${a.code} · lot ${a.lotCode}',
      sousTitre: [
        dateFr(a.date),
        if (a.poidsCarcassesKg == null) '${a.nombre} lapin(s) abattu(s)' else '${a.nombre} carcasse(s), ${poidsTexte(a.poidsCarcassesKg!)}',
        if (a.rendement != null) 'rendement ${rendementTexte(a.rendement!)}',
        if (a.vendues > 0) '${a.vendues} vendue(s)',
        if (a.perdues > 0) '${a.perdues} perdue(s)',
      ].join(' · '),
      alerte: a.sansCongelateur
          ? 'Sans passage au congélateur'
          : a.enStock == 0
          ? 'Plus rien au congélateur'
          : '${a.enStock} en stock (${poidsTexte(a.poidsEnStockKg)}) · '
              '${jours < 0 ? 'périmées depuis le ${dateFr(a.dateLimite)}' : 'avant le ${dateFr(a.dateLimite)}'}',
      couleurAlerte: a.enStock == 0 ? context.tons.texteDiscret : couleurV2(context, ton),
      trailing: actions.isEmpty
          ? null
          : PopupMenuButton<String>(
              tooltip: tr('Actions'),
              onSelected: (choix) => choix == 'perte' ? _perte(context, ref) : _annuler(context, ref),
              itemBuilder: (_) => actions,
            ),
    );
  }

  Future<void> _perte(BuildContext context, WidgetRef ref) async {
    final a = abattage;
    final nombre = TextEditingController(text: '1');
    final motif = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogue) => AlertDialog(
        title: Text('Perte · ${a.code}'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: nombre,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(labelText: 'Nombre de carcasses (sur ${a.enStock})'),
          ),
          const SizedBox(height: 12),
          TextField(controller: motif, decoration: const InputDecoration(labelText: 'Motif', hintText: 'ex. coupure de courant, périmée')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogue, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(dialogue, true), child: const Text('Enregistrer')),
        ],
      ),
    );
    final n = int.tryParse(nombre.text) ?? 0;
    final m = motif.text.trim();
    nombre.dispose();
    motif.dispose();
    if (ok != true || !context.mounted) return;
    if (n < 1 || n > a.enStock || m.isEmpty) {
      afficherMessage(context, 'Indiquez le nombre de carcasses perdues et le motif.', erreur: true);
      return;
    }
    final ferme = ref.read(sessionProvider).ferme!;
    try {
      final res = await perteCarcasses(ref.read(supabaseProvider),
          operationId: nouvelleOperation(), abattageId: a.id, nombre: n, motif: m);
      rafraichirCongelateur(ref, ferme.id);
      if (context.mounted) afficherMessage(context, 'Perte enregistrée : ${res['reste']} carcasse(s) restent de cet abattage.');
    } catch (e) {
      if (context.mounted) afficherMessage(context, messageLisible(e), erreur: true);
    }
  }

  Future<void> _annuler(BuildContext context, WidgetRef ref) async {
    final a = abattage;
    final motif = await demanderMotif(context,
        a.sansCongelateur
            ? 'Annuler l\'abattage ${a.code} ? Les ${a.nombre} lapins reviennent dans le lot ${a.lotCode}.'
            : 'Annuler l\'abattage ${a.code} ? Les ${a.nombre} lapins reviennent dans le lot ${a.lotCode}, les carcasses quittent le congélateur'
                '${a.cout != null ? ' et la dépense est annulée' : ''}.',
        titre: 'Annuler l\'abattage ?');
    if (motif == null || !context.mounted) return;
    final ferme = ref.read(sessionProvider).ferme!;
    try {
      await annulerAbattage(ref.read(supabaseProvider), operationId: nouvelleOperation(), abattageId: a.id, motif: motif);
      rafraichirCongelateur(ref, ferme.id);
      await rafraichirElevage(ref, ferme.id);
      if (context.mounted) afficherMessage(context, 'Abattage ${a.code} annulé.');
    } catch (e) {
      if (context.mounted) afficherMessage(context, messageLisible(e), erreur: true);
    }
  }
}
