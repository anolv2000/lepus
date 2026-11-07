// Lots d'engraissement constitués à la main (en plus du sevrage) : constituer,
// modifier, clôturer, supprimer. Portées : modifier, supprimer.
import 'package:flutter/material.dart' hide Text, InputDecoration;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/session.dart';
import '../data/depots.dart';
import '../data/elevage.dart';
import '../data/parametres.dart';
import '../data/regroupement.dart';
import '../data/reproduction.dart';
import 'etats.dart';
import 'formulaires_reproduction.dart';
import '../i18n/i18n.dart';

Future<bool> _ouvrir(BuildContext context, Widget formulaire) async =>
    (await showDialog<bool>(context: context, builder: (_) => formulaire)) ?? false;

Future<bool> ouvrirConstitutionLot(BuildContext context, {LotVue? depuis}) =>
    _ouvrir(context, FormulaireConstitutionLot(depuis: depuis));
Future<bool> ouvrirModificationLot(BuildContext context, LotVue l) => _ouvrir(context, FormulaireModificationLot(lot: l));
Future<bool> ouvrirClotureLot(BuildContext context, LotVue l) => _ouvrir(context, FormulaireClotureLot(lot: l));
Future<bool> ouvrirSuppressionLot(BuildContext context, LotVue l) => _ouvrir(context, FormulaireSuppressionLot(lot: l));
Future<bool> ouvrirModificationPortee(BuildContext context, PorteeVue p) => _ouvrir(context, FormulaireModificationPortee(portee: p));
Future<bool> ouvrirSuppressionPortee(BuildContext context, PorteeVue p) => _ouvrir(context, FormulaireSuppressionPortee(portee: p));

const _objectifs = {'engraissement': 'Engraissement', 'futurs_reproducteurs': 'Futurs reproducteurs'};

mixin _Envoi<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  final operation = nouvelleOperation();
  bool enCours = false;

  Future<void> envoyer(Future<String> Function() action) async {
    setState(() => enCours = true);
    try {
      final message = await action();
      final ferme = ref.read(sessionProvider).ferme!;
      await rafraichirElevage(ref, ferme.id);
      ref.invalidate(sailliesProvider(ferme.id)); // une portée supprimée rend sa saillie en attente
      if (!mounted) return;
      afficherMessage(context, message);
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) afficherMessage(context, messageLisible(e), erreur: true);
    } finally {
      if (mounted) setState(() => enCours = false);
    }
  }
}

String? _texte(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();

// ---------------------------------------------------------------------
// Constituer un lot
// ---------------------------------------------------------------------

class FormulaireConstitutionLot extends ConsumerStatefulWidget {
  const FormulaireConstitutionLot({super.key, this.depuis});

  /// Lot d'origine proposé d'office (depuis le menu d'un lot).
  final LotVue? depuis;

  @override
  ConsumerState<FormulaireConstitutionLot> createState() => _FormulaireConstitutionLotState();
}

class _FormulaireConstitutionLotState extends ConsumerState<FormulaireConstitutionLot> with _Envoi {
  final _code = TextEditingController();
  final _quantite = TextEditingController();
  final _motif = TextEditingController();
  final _observations = TextEditingController();
  late String _origine = widget.depuis != null ? 'transfert' : 'reprise';
  String _objectif = 'engraissement';
  String? _race;
  DateTime _date = DateTime.now();
  late final List<SourceLot> _sources = [SourceLot(lotId: widget.depuis?.id)];
  final List<TextEditingController> _nombres = [TextEditingController()];
  bool _codePropose = false;

  @override
  void dispose() {
    for (final c in [_code, _quantite, _motif, _observations, ..._nombres]) {
      c.dispose();
    }
    super.dispose();
  }

  void _valider(List<LotVue> lots) {
    for (var i = 0; i < _sources.length; i++) {
      _sources[i].quantite = int.tryParse(_nombres[i].text) ?? 0;
    }
    final quantite = int.tryParse(_quantite.text) ?? 0;
    final erreur = verifierConstitution(
      code: _code.text,
      origine: _origine,
      codesExistants: lots.map((l) => l.code),
      sources: _sources,
      quantite: quantite,
      effectifs: {for (final l in lots) l.id: l.effectif},
    );
    if (erreur != null) {
      afficherMessage(context, erreur, erreur: true);
      return;
    }
    final ferme = ref.read(sessionProvider).ferme!;
    envoyer(() async {
      final r = await constituerLot(ref.read(supabaseProvider),
          operationId: operation,
          fermeId: ferme.id,
          code: _code.text,
          date: _date,
          origine: _origine,
          objectif: _objectif,
          raceId: _race,
          sources: _sources,
          quantite: quantite,
          motif: _texte(_motif),
          observations: _texte(_observations));
      return 'Lot ${r['code']} constitué : ${r['effectif']} lapin(s).';
    });
  }

  @override
  Widget build(BuildContext context) {
    final ferme = ref.watch(sessionProvider).ferme!;
    final etatLots = ref.watch(lotsProvider(ferme.id));
    final lots = etatLots.maybeWhen(data: (l) => l, orElse: () => const <LotVue>[]);
    final races = ref.watch(racesProvider(ferme.id)).maybeWhen(data: (l) => l, orElse: () => const <RaceVue>[]);
    final actifs = lots.where((l) => l.actif && l.effectif > 0).toList();
    if (!_codePropose && etatLots.hasValue) {
      // Code proposé après l'affichage (pas de modification du champ pendant la construction)
      _codePropose = true;
      final propose = prochainCodeLot(lots.map((l) => l.code));
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _code.text.isEmpty) _code.text = propose;
      });
    }
    final total = _nombres.fold<int>(0, (s, c) => s + (int.tryParse(c.text) ?? 0));

    return FormulaireCadre(
      titre: 'Constituer un lot',
      enCours: enCours,
      valider: () => _valider(lots),
      enfants: [
        TextField(controller: _code, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'Code du lot')),
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          initialValue: _origine,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'D\'où viennent les lapins ?'),
          items: [for (final e in originesLot.entries) DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis))],
          onChanged: (v) => setState(() => _origine = v ?? _origine),
        ),
        const SizedBox(height: 16),
        if (_origine == 'transfert') ...[
          for (var i = 0; i < _sources.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  flex: 3,
                  child: DropdownButtonFormField<String>(
                    initialValue: _sources[i].lotId,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Lot d\'origine'),
                    items: [
                      for (final l in actifs) DropdownMenuItem(value: l.id, child: Text('Lot ${l.code} (${l.effectif})')),
                    ],
                    onChanged: (v) => setState(() => _sources[i].lotId = v),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: _nombres[i],
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(labelText: 'Nombre'),
                  ),
                ),
                if (_sources.length > 1)
                  IconButton(
                    tooltip: tr('Retirer'),
                    icon: const Icon(Icons.remove_circle_outline),
                    onPressed: () => setState(() {
                      _sources.removeAt(i);
                      _nombres.removeAt(i).dispose();
                    }),
                  ),
              ]),
            ),
          Row(children: [
            TextButton.icon(
              onPressed: () => setState(() {
                _sources.add(SourceLot());
                _nombres.add(TextEditingController());
              }),
              icon: const Icon(Icons.add),
              label: const Text('Ajouter un lot d\'origine'),
            ),
            const Spacer(),
            Text('Total : $total lapin(s)', style: const TextStyle(fontWeight: FontWeight.w600)),
          ]),
          if (actifs.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text('Aucun lot actif avec des lapins : choisissez une autre origine.'),
            ),
        ] else ...[
          ChampNombre(controleur: _quantite, libelle: 'Nombre de lapins'),
          const SizedBox(height: 16),
          TextField(
            controller: _motif,
            decoration: InputDecoration(
              labelText: _origine == 'reprise' ? 'Précision (facultatif)' : 'Fournisseur, précision (facultatif)',
              hintText: _origine == 'reprise' ? 'Lapins déjà présents, repris dans Lepus' : null,
            ),
          ),
        ],
        const SizedBox(height: 16),
        ChampDate(libelle: 'Date de constitution', date: _date, onChange: (d) => setState(() => _date = d)),
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          initialValue: _objectif,
          decoration: const InputDecoration(labelText: 'Objectif'),
          items: [for (final e in _objectifs.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
          onChanged: (v) => setState(() => _objectif = v ?? _objectif),
        ),
        if (races.isNotEmpty) ...[
          const SizedBox(height: 16),
          DropdownButtonFormField<String?>(
            initialValue: _race,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Race (facultatif)'),
            items: [
              const DropdownMenuItem<String?>(value: null, child: Text('Non précisée')),
              for (final r in races) DropdownMenuItem<String?>(value: r.id, child: Text(r.nom)),
            ],
            onChanged: (v) => setState(() => _race = v),
          ),
        ],
        const SizedBox(height: 16),
        TextField(controller: _observations, decoration: const InputDecoration(labelText: 'Observations (facultatif)')),
      ],
    );
  }
}

// ---------------------------------------------------------------------
// Modifier un lot (propriétaire, administrateur)
// ---------------------------------------------------------------------

class FormulaireModificationLot extends ConsumerStatefulWidget {
  const FormulaireModificationLot({super.key, required this.lot});
  final LotVue lot;

  @override
  ConsumerState<FormulaireModificationLot> createState() => _FormulaireModificationLotState();
}

class _FormulaireModificationLotState extends ConsumerState<FormulaireModificationLot> with _Envoi {
  late final _code = TextEditingController(text: widget.lot.code);
  final _observations = TextEditingController();
  late String _objectif = widget.lot.objectif;
  late DateTime _date = widget.lot.dateConstitution;
  String? _race;
  bool _charge = false;

  @override
  void initState() {
    super.initState();
    detailsLot(ref.read(supabaseProvider), widget.lot.id).then((d) {
      if (!mounted) return;
      setState(() {
        _race = d.raceId;
        _observations.text = d.observations ?? '';
        _charge = true;
      });
    }).catchError((_) {
      if (mounted) setState(() => _charge = true);
    });
  }

  @override
  void dispose() {
    _code.dispose();
    _observations.dispose();
    super.dispose();
  }

  void _valider() {
    if (_code.text.trim().isEmpty) {
      afficherMessage(context, 'Indiquez le code du lot.', erreur: true);
      return;
    }
    envoyer(() async {
      await modifierLot(ref.read(supabaseProvider), widget.lot.id,
          code: _code.text, date: _date, objectif: _objectif, raceId: _race, observations: _observations.text.trim());
      return 'Lot ${_code.text.trim().toUpperCase()} modifié.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final ferme = ref.watch(sessionProvider).ferme!;
    final races = ref.watch(racesProvider(ferme.id)).maybeWhen(data: (l) => l, orElse: () => const <RaceVue>[]);
    return FormulaireCadre(
      titre: 'Modifier le lot ${widget.lot.code}',
      enCours: enCours || !_charge,
      valider: _valider,
      enfants: [
        TextField(controller: _code, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'Code du lot')),
        const SizedBox(height: 16),
        ChampDate(libelle: 'Date de constitution', date: _date, onChange: (d) => setState(() => _date = d)),
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          initialValue: _objectif,
          decoration: const InputDecoration(labelText: 'Objectif'),
          items: [for (final e in _objectifs.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
          onChanged: (v) => setState(() => _objectif = v ?? _objectif),
        ),
        if (races.isNotEmpty && _charge) ...[
          const SizedBox(height: 16),
          DropdownButtonFormField<String?>(
            initialValue: races.any((r) => r.id == _race) ? _race : null,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Race (facultatif)'),
            items: [
              const DropdownMenuItem<String?>(value: null, child: Text('Non précisée')),
              for (final r in races) DropdownMenuItem<String?>(value: r.id, child: Text(r.nom)),
            ],
            onChanged: (v) => setState(() => _race = v),
          ),
        ],
        const SizedBox(height: 16),
        TextField(controller: _observations, maxLines: 3, minLines: 1, decoration: const InputDecoration(labelText: 'Observations')),
      ],
    );
  }
}

// ---------------------------------------------------------------------
// Clôturer un lot (propriétaire, administrateur)
// ---------------------------------------------------------------------

class FormulaireClotureLot extends ConsumerStatefulWidget {
  const FormulaireClotureLot({super.key, required this.lot});
  final LotVue lot;

  @override
  ConsumerState<FormulaireClotureLot> createState() => _FormulaireClotureLotState();
}

class _FormulaireClotureLotState extends ConsumerState<FormulaireClotureLot> with _Envoi {
  final _motif = TextEditingController();
  DateTime _date = DateTime.now();

  @override
  void dispose() {
    _motif.dispose();
    super.dispose();
  }

  void _valider() {
    final reste = widget.lot.effectif;
    if (reste > 0 && _motif.text.trim().isEmpty) {
      afficherMessage(context, 'Indiquez pourquoi il reste des lapins comptés dans ce lot.', erreur: true);
      return;
    }
    envoyer(() async {
      final ecart = await cloturerLot(ref.read(supabaseProvider),
          operationId: operation, lotId: widget.lot.id, date: _date, motif: _texte(_motif));
      return ecart > 0
          ? 'Lot ${widget.lot.code} clôturé ($ecart lapin(s) sortis en écart d\'inventaire).'
          : 'Lot ${widget.lot.code} clôturé.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final reste = widget.lot.effectif;
    return FormulaireCadre(
      titre: 'Clôturer le lot ${widget.lot.code}',
      libelle: 'Clôturer',
      enCours: enCours,
      valider: _valider,
      enfants: [
        if (reste > 0)
          Text(
            'Il reste $reste lapin(s) comptés dans ce lot. S\'ils sont déjà partis (vendus, abattus, transférés hors de Lepus…), '
            'la clôture les sort en écart d\'inventaire. Sinon, enregistrez plutôt la vente, l\'abattage ou le transfert.',
          )
        else
          const Text('Le lot est vide. Il passera dans les lots clôturés.'),
        const SizedBox(height: 16),
        ChampDate(libelle: 'Date de clôture', date: _date, premiere: widget.lot.dateConstitution, onChange: (d) => setState(() => _date = d)),
        const SizedBox(height: 16),
        TextField(
          controller: _motif,
          decoration: InputDecoration(labelText: reste > 0 ? 'Motif de l\'écart (obligatoire)' : 'Motif (facultatif)'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------
// Supprimer un lot créé par erreur (propriétaire, administrateur)
// ---------------------------------------------------------------------

class FormulaireSuppressionLot extends ConsumerStatefulWidget {
  const FormulaireSuppressionLot({super.key, required this.lot});
  final LotVue lot;

  @override
  ConsumerState<FormulaireSuppressionLot> createState() => _FormulaireSuppressionLotState();
}

class _FormulaireSuppressionLotState extends ConsumerState<FormulaireSuppressionLot> with _Envoi {
  final _motif = TextEditingController();

  @override
  void dispose() {
    _motif.dispose();
    super.dispose();
  }

  void _valider() {
    if (_motif.text.trim().isEmpty) {
      afficherMessage(context, 'Indiquez pourquoi le lot est supprimé.', erreur: true);
      return;
    }
    envoyer(() async {
      await supprimerLot(ref.read(supabaseProvider), operationId: operation, lotId: widget.lot.id, motif: _motif.text.trim());
      return 'Lot ${widget.lot.code} supprimé.';
    });
  }

  @override
  Widget build(BuildContext context) => FormulaireCadre(
        titre: 'Supprimer le lot ${widget.lot.code}',
        libelle: 'Supprimer',
        enCours: enCours,
        valider: _valider,
        enfants: [
          const Text(
            'Pour un lot créé par erreur : ses lapins retournent au lot ou à la portée d\'où ils venaient. '
            'Un lot qui a déjà un historique (pesée, mortalité, vente, sortie…) ne se supprime pas : clôturez-le.',
          ),
          const SizedBox(height: 16),
          TextField(controller: _motif, decoration: const InputDecoration(labelText: 'Motif (obligatoire)')),
        ],
      );
}

// ---------------------------------------------------------------------
// Modifier une portée (propriétaire, administrateur)
// ---------------------------------------------------------------------

class FormulaireModificationPortee extends ConsumerStatefulWidget {
  const FormulaireModificationPortee({super.key, required this.portee});
  final PorteeVue portee;

  @override
  ConsumerState<FormulaireModificationPortee> createState() => _FormulaireModificationPorteeState();
}

class _FormulaireModificationPorteeState extends ConsumerState<FormulaireModificationPortee> with _Envoi {
  late final _code = TextEditingController(text: widget.portee.code);
  late final _vivants = TextEditingController(text: '${widget.portee.nesVivants}');
  late final _morts = TextEditingController(text: '${widget.portee.nesMorts}');
  final _observations = TextEditingController();
  late DateTime _date = widget.portee.dateNaissance;
  bool _charge = false;

  @override
  void initState() {
    super.initState();
    observationsPortee(ref.read(supabaseProvider), widget.portee.id).then((o) {
      if (!mounted) return;
      setState(() {
        _observations.text = o ?? '';
        _charge = true;
      });
    }).catchError((_) {
      if (mounted) setState(() => _charge = true);
    });
  }

  @override
  void dispose() {
    for (final c in [_code, _vivants, _morts, _observations]) {
      c.dispose();
    }
    super.dispose();
  }

  void _valider() {
    final vivants = int.tryParse(_vivants.text);
    final morts = int.tryParse(_morts.text);
    if (_code.text.trim().isEmpty) {
      afficherMessage(context, 'Indiquez le code de la portée.', erreur: true);
      return;
    }
    if (vivants == null || morts == null || vivants + morts == 0) {
      afficherMessage(context, 'Indiquez les nés vivants et les morts-nés (au moins un lapereau).', erreur: true);
      return;
    }
    envoyer(() async {
      await modifierPortee(ref.read(supabaseProvider), widget.portee.id,
          code: _code.text, date: _date, nesVivants: vivants, nesMorts: morts, observations: _observations.text.trim());
      return 'Portée ${_code.text.trim().toUpperCase()} modifiée.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.portee;
    final sortis = p.nesVivants - p.effectif;
    return FormulaireCadre(
      titre: 'Modifier la portée ${p.code}',
      enCours: enCours || !_charge,
      valider: _valider,
      enfants: [
        TextField(controller: _code, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'Code de la portée')),
        const SizedBox(height: 16),
        ChampDate(libelle: 'Date de mise bas', date: _date, onChange: (d) => setState(() => _date = d)),
        const SizedBox(height: 16),
        Row(children: [
          Expanded(child: ChampNombre(controleur: _vivants, libelle: 'Nés vivants')),
          const SizedBox(width: 12),
          Expanded(child: ChampNombre(controleur: _morts, libelle: 'Morts-nés')),
        ]),
        if (sortis > 0) ...[
          const SizedBox(height: 8),
          Text('$sortis lapereau(x) déjà sortis de la portée : les nés vivants ne peuvent pas descendre en dessous.'),
        ],
        const SizedBox(height: 16),
        TextField(controller: _observations, maxLines: 3, minLines: 1, decoration: const InputDecoration(labelText: 'Observations')),
      ],
    );
  }
}

// ---------------------------------------------------------------------
// Supprimer une portée (mise bas saisie par erreur)
// ---------------------------------------------------------------------

class FormulaireSuppressionPortee extends ConsumerStatefulWidget {
  const FormulaireSuppressionPortee({super.key, required this.portee});
  final PorteeVue portee;

  @override
  ConsumerState<FormulaireSuppressionPortee> createState() => _FormulaireSuppressionPorteeState();
}

class _FormulaireSuppressionPorteeState extends ConsumerState<FormulaireSuppressionPortee> with _Envoi {
  final _motif = TextEditingController();

  @override
  void dispose() {
    _motif.dispose();
    super.dispose();
  }

  void _valider() {
    if (_motif.text.trim().isEmpty) {
      afficherMessage(context, 'Indiquez pourquoi la portée est supprimée.', erreur: true);
      return;
    }
    envoyer(() async {
      await supprimerPortee(ref.read(supabaseProvider), operationId: operation, porteeId: widget.portee.id, motif: _motif.text.trim());
      return 'Portée ${widget.portee.code} supprimée.';
    });
  }

  @override
  Widget build(BuildContext context) => FormulaireCadre(
        titre: 'Supprimer la portée ${widget.portee.code}',
        libelle: 'Supprimer',
        enCours: enCours,
        valider: _valider,
        enfants: [
          const Text(
            'Pour une mise bas enregistrée par erreur : la saillie attendra de nouveau sa mise bas, que vous pourrez ressaisir. '
            'Une portée qui a déjà un suivi (contrôle, pesée, sevrage, mortalité…) ne se supprime pas : corrigez-la avec « Modifier ».',
          ),
          const SizedBox(height: 16),
          TextField(controller: _motif, decoration: const InputDecoration(labelText: 'Motif (obligatoire)')),
        ],
      );
}
