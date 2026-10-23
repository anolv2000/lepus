// Formulaires de reproduction : saillie, palpation, mise bas.
// Chaque saisie passe par la fonction de la base correspondante. Si la base
// refuse avec un code « dérogeable » (femelle trop jeune, gestation hors
// fenêtre…), l'utilisateur peut confirmer avec un motif, qui est tracé.
import 'package:flutter/material.dart' hide Text, InputDecoration;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/session.dart';
import '../data/depots.dart';
import '../data/regroupement.dart';
import '../data/reproduction.dart';
import 'etats.dart';
import 'defilant.dart';
import '../i18n/i18n.dart';

/// Exécute [action] ; propose un motif de dérogation si la base le permet.
/// Renvoie null si l'utilisateur renonce.
Future<T?> avecDerogation<T>(BuildContext context, Future<T> Function(String? motif) action) async {
  String? motif;
  while (true) {
    try {
      return await action(motif);
    } catch (e) {
      final code = codeErreur(e);
      if (motif != null || code == null || !codesDerogeables.contains(code) || !context.mounted) rethrow;
      motif = await demanderMotif(context, messageLisible(e));
      if (motif == null) return null;
    }
  }
}

Future<String?> demanderMotif(BuildContext context, String explication,
    {String titre = 'Confirmer malgré l\'avertissement ?'}) async {
  final texte = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      icon: const Icon(Icons.warning_amber),
      title: Text(titre),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(explication),
        const SizedBox(height: 16),
        TextField(
          controller: texte,
          autofocus: true,
          maxLines: 2,
          decoration: const InputDecoration(labelText: 'Motif (obligatoire, gardé dans l\'historique)'),
        ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
        FilledButton(
          onPressed: () {
            if (texte.text.trim().isNotEmpty) Navigator.pop(context, texte.text.trim());
          },
          child: const Text('Confirmer'),
        ),
      ],
    ),
  );
}

/// Cadre commun des formulaires (boîte de dialogue, largeur limitée).
class FormulaireCadre extends StatelessWidget {
  const FormulaireCadre({super.key, required this.titre, required this.enfants, required this.enCours, required this.valider, this.libelle = 'Enregistrer'});

  final String titre;
  final List<Widget> enfants;
  final bool enCours;
  final VoidCallback valider;
  final String libelle;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(titre, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 20),
            ...enfants,
            const SizedBox(height: 24),
            Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              TextButton(onPressed: enCours ? null : () => Navigator.pop(context), child: const Text('Annuler')),
              const SizedBox(width: 8),
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(140, 44)),
                onPressed: enCours ? null : valider,
                child: enCours
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                    : Text(libelle),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}

/// Choix d'une date (jamais dans le futur).
class ChampDate extends StatelessWidget {
  const ChampDate({super.key, required this.libelle, required this.date, required this.onChange, this.premiere});

  final String libelle;
  final DateTime date;
  final ValueChanged<DateTime> onChange;
  final DateTime? premiere;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () async {
        final aujourdhui = DateTime.now();
        final choisie = await showDatePicker(
          context: context,
          initialDate: date,
          firstDate: premiere ?? aujourdhui.subtract(const Duration(days: 365)),
          lastDate: aujourdhui,
        );
        if (choisie != null) onChange(choisie);
      },
      child: InputDecorator(
        decoration: InputDecoration(labelText: libelle, prefixIcon: const Icon(Icons.event)),
        child: Text(dateFr(date)),
      ),
    );
  }
}

class ChampNombre extends StatelessWidget {
  const ChampNombre({super.key, required this.controleur, required this.libelle});

  final TextEditingController controleur;
  final String libelle;

  @override
  Widget build(BuildContext context) => TextField(
        controller: controleur,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(labelText: libelle),
      );
}

// ---------------------------------------------------------------------
// Saillie
// ---------------------------------------------------------------------

/// Ouvre le formulaire de saillie. Renvoie true si une saillie a été enregistrée.
Future<bool> ouvrirSaillie(BuildContext context, {String? femelleId}) async =>
    (await showDialog<bool>(context: context, builder: (_) => FormulaireSaillie(femelleId: femelleId))) ?? false;

class FormulaireSaillie extends ConsumerStatefulWidget {
  const FormulaireSaillie({super.key, this.femelleId});

  final String? femelleId;

  @override
  ConsumerState<FormulaireSaillie> createState() => _FormulaireSaillieState();
}

class _FormulaireSaillieState extends ConsumerState<FormulaireSaillie> {
  final _operation = nouvelleOperation();
  String? _femelle;
  String? _male;
  DateTime _date = DateTime.now();
  String _type = 'naturelle';
  bool _enCours = false;

  @override
  void initState() {
    super.initState();
    _femelle = widget.femelleId;
  }

  Future<void> _valider(String fermeId) async {
    if (_femelle == null || _male == null) {
      afficherMessage(context, 'Choisissez la femelle et le mâle.', erreur: true);
      return;
    }
    setState(() => _enCours = true);
    try {
      final client = ref.read(supabaseProvider);
      final res = await avecDerogation(context, (motif) => enregistrerSaillie(client,
          operationId: _operation, fermeId: fermeId, femelleId: _femelle!, maleId: _male!,
          date: _date, type: _type, motifDerogation: motif));
      if (res == null) return;
      await rafraichirReproduction(ref, fermeId);
      if (!mounted) return;
      final avertissements = (res['avertissements'] as List?)?.cast<String>() ?? const [];
      final palpation = dateOuNull(res['date_palpation_suggeree']);
      afficherMessage(context, [
        'Saillie enregistrée. Palpation prévue le ${dateFr(palpation)}.',
        ...avertissements,
      ].join('\n'));
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) afficherMessage(context, messageLisible(e), erreur: true);
    } finally {
      if (mounted) setState(() => _enCours = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ferme = ref.watch(sessionProvider).ferme!;
    final animaux = ref.watch(animauxProvider(ferme.id));
    return FormulaireCadre(
      titre: 'Nouvelle saillie',
      enCours: _enCours,
      valider: () => _valider(ferme.id),
      enfants: animaux.when(
        loading: () => [const Center(child: CircularProgressIndicator())],
        error: (e, _) => [Text(messageLisible(e))],
        data: (liste) {
          final femelles = liste.where((a) => a.estFemelle).toList();
          final males = liste.where((a) => !a.estFemelle).toList();
          return [
            _ChoixAnimal(
              libelle: 'Femelle',
              animaux: femelles,
              valeur: _femelle,
              detail: (a) => libellesStatut[a.statutReproductif] ?? '',
              onChange: (v) => setState(() => _femelle = v),
            ),
            const SizedBox(height: 16),
            _ChoixAnimal(
              libelle: 'Mâle',
              animaux: males,
              valeur: _male,
              detail: (a) => a.raceNom ?? '',
              onChange: (v) => setState(() => _male = v),
            ),
            const SizedBox(height: 16),
            ChampDate(libelle: 'Date de la saillie', date: _date, onChange: (d) => setState(() => _date = d)),
            const SizedBox(height: 16),
            Defilant(child: SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'naturelle', label: Text('Naturelle')),
                ButtonSegment(value: 'insemination', label: Text('Insémination')),
              ],
              selected: {_type},
              onSelectionChanged: (s) => setState(() => _type = s.first),
            )),
          ];
        },
      ),
    );
  }
}

/// Liste déroulante avec recherche par numéro de boucle.
class _ChoixAnimal extends StatelessWidget {
  const _ChoixAnimal({
    required this.libelle,
    required this.animaux,
    required this.valeur,
    required this.detail,
    required this.onChange,
  });

  final String libelle;
  final List<Animal> animaux;
  final String? valeur;
  final String Function(Animal) detail;
  final ValueChanged<String?> onChange;

  @override
  Widget build(BuildContext context) {
    return DropdownMenu<String>(
      label: Text(libelle),
      initialSelection: valeur,
      expandedInsets: EdgeInsets.zero,
      enableFilter: true,
      requestFocusOnTap: true,
      menuHeight: 320,
      onSelected: onChange,
      dropdownMenuEntries: [
        for (final a in animaux)
          DropdownMenuEntry(
            value: a.id,
            label: a.code,
            leadingIcon: Icon(Icons.circle, size: 14, color: a.couleur ?? Theme.of(context).colorScheme.outline),
            trailingIcon: Text(detail(a), style: Theme.of(context).textTheme.bodySmall),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------
// Palpation
// ---------------------------------------------------------------------

Future<bool> ouvrirPalpation(BuildContext context, {required String saillieId, required String femelle, required DateTime dateSaillie}) async =>
    (await showDialog<bool>(
      context: context,
      builder: (_) => FormulairePalpation(saillieId: saillieId, femelle: femelle, dateSaillie: dateSaillie),
    )) ??
    false;

class FormulairePalpation extends ConsumerStatefulWidget {
  const FormulairePalpation({super.key, required this.saillieId, required this.femelle, required this.dateSaillie});

  final String saillieId;
  final String femelle;
  final DateTime dateSaillie;

  @override
  ConsumerState<FormulairePalpation> createState() => _FormulairePalpationState();
}

class _FormulairePalpationState extends ConsumerState<FormulairePalpation> {
  final _operation = nouvelleOperation();
  DateTime _date = DateTime.now();
  String? _resultat;
  bool _enCours = false;

  Future<void> _valider(String fermeId) async {
    if (_resultat == null) {
      afficherMessage(context, 'Choisissez le résultat de la palpation.', erreur: true);
      return;
    }
    setState(() => _enCours = true);
    try {
      final res = await enregistrerPalpation(ref.read(supabaseProvider),
          operationId: _operation, saillieId: widget.saillieId, date: _date, resultat: _resultat!);
      await rafraichirReproduction(ref, fermeId);
      if (!mounted) return;
      final miseBas = dateOuNull(res['date_mise_bas_suggeree']);
      afficherMessage(
          context,
          _resultat == 'positive'
              ? '${widget.femelle} est gestante. Mise bas attendue vers le ${dateFr(miseBas)} : préparez la boîte à nid.'
              : 'Palpation enregistrée.');
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) afficherMessage(context, messageLisible(e), erreur: true);
    } finally {
      if (mounted) setState(() => _enCours = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ferme = ref.watch(sessionProvider).ferme!;
    return FormulaireCadre(
      titre: 'Palpation de ${widget.femelle}',
      enCours: _enCours,
      valider: () => _valider(ferme.id),
      enfants: [
        Text('Saillie du ${dateFr(widget.dateSaillie)}', style: TextStyle(color: Theme.of(context).colorScheme.outline)),
        const SizedBox(height: 16),
        ChampDate(libelle: 'Date de la palpation', date: _date, premiere: widget.dateSaillie,
            onChange: (d) => setState(() => _date = d)),
        const SizedBox(height: 16),
        Defilant(child: SegmentedButton<String>(
          emptySelectionAllowed: true,
          segments: const [
            ButtonSegment(value: 'positive', label: Text('Positive'), icon: Icon(Icons.check_circle_outline)),
            ButtonSegment(value: 'negative', label: Text('Négative'), icon: Icon(Icons.cancel_outlined)),
            ButtonSegment(value: 'douteuse', label: Text('Douteuse'), icon: Icon(Icons.help_outline)),
          ],
          selected: {?_resultat},
          onSelectionChanged: (s) => setState(() => _resultat = s.isEmpty ? null : s.first),
        )),
      ],
    );
  }
}

// ---------------------------------------------------------------------
// Mise bas
// ---------------------------------------------------------------------

Future<bool> ouvrirMiseBas(BuildContext context, {required String saillieId, required String femelle, required DateTime dateSaillie}) async =>
    (await showDialog<bool>(
      context: context,
      builder: (_) => FormulaireMiseBas(saillieId: saillieId, femelle: femelle, dateSaillie: dateSaillie),
    )) ??
    false;

class FormulaireMiseBas extends ConsumerStatefulWidget {
  const FormulaireMiseBas({super.key, required this.saillieId, required this.femelle, required this.dateSaillie});

  final String saillieId;
  final String femelle;
  final DateTime dateSaillie;

  @override
  ConsumerState<FormulaireMiseBas> createState() => _FormulaireMiseBasState();
}

class _FormulaireMiseBasState extends ConsumerState<FormulaireMiseBas> {
  final _operation = nouvelleOperation();
  final _vivants = TextEditingController();
  final _morts = TextEditingController(text: '0');
  DateTime _date = DateTime.now();
  bool _enCours = false;

  @override
  void dispose() {
    _vivants.dispose();
    _morts.dispose();
    super.dispose();
  }

  Future<void> _valider(String fermeId) async {
    final vivants = int.tryParse(_vivants.text);
    final morts = int.tryParse(_morts.text.isEmpty ? '0' : _morts.text);
    if (vivants == null || morts == null || vivants + morts == 0) {
      afficherMessage(context, 'Indiquez le nombre de nés vivants et de morts-nés.', erreur: true);
      return;
    }
    setState(() => _enCours = true);
    try {
      final client = ref.read(supabaseProvider);
      final res = await avecDerogation(context, (motif) => enregistrerMiseBas(client,
          operationId: _operation, saillieId: widget.saillieId, date: _date,
          nesVivants: vivants, nesMorts: morts, motifDerogation: motif));
      if (res == null) return;
      await rafraichirReproduction(ref, fermeId);
      if (!mounted) return;
      afficherMessage(context,
          'Portée ${res['code']} créée : $vivants lapereau${vivants > 1 ? 'x' : ''}. Pesées et sevrage planifiés.');
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) afficherMessage(context, messageLisible(e), erreur: true);
    } finally {
      if (mounted) setState(() => _enCours = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ferme = ref.watch(sessionProvider).ferme!;
    final jours = _date.difference(widget.dateSaillie).inDays;
    return FormulaireCadre(
      titre: 'Mise bas de ${widget.femelle}',
      libelle: 'Créer la portée',
      enCours: _enCours,
      valider: () => _valider(ferme.id),
      enfants: [
        Text('Saillie du ${dateFr(widget.dateSaillie)} · $jours jours de gestation',
            style: TextStyle(color: Theme.of(context).colorScheme.outline)),
        const SizedBox(height: 16),
        ChampDate(libelle: 'Date de la mise bas', date: _date, premiere: widget.dateSaillie,
            onChange: (d) => setState(() => _date = d)),
        const SizedBox(height: 16),
        Row(children: [
          Expanded(child: ChampNombre(controleur: _vivants, libelle: 'Nés vivants')),
          const SizedBox(width: 12),
          Expanded(child: ChampNombre(controleur: _morts, libelle: 'Morts-nés')),
        ]),
      ],
    );
  }
}
