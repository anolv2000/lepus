// Formulaires des portées et des lots : contrôle/pesée, sevrage, adoption,
// mortalité, pesée de lot, transfert, sélection d'un futur reproducteur ;
// reproducteurs : achat ou don, sortie du cheptel (mort, réforme…).
import 'package:flutter/material.dart' hide Text, InputDecoration;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/session.dart';
import '../data/depots.dart';
import '../data/elevage.dart';
import '../data/regroupement.dart';
import '../data/reproduction.dart';
import 'etats.dart';
import 'formulaires_reproduction.dart';
import 'defilant.dart';
import '../i18n/i18n.dart';

/// Ouvre un formulaire dans une boîte de dialogue ; true si une saisie a été faite.
Future<bool> _ouvrir(BuildContext context, Widget formulaire) async =>
    (await showDialog<bool>(context: context, builder: (_) => formulaire)) ?? false;

Future<bool> ouvrirControlePortee(BuildContext context, PorteeVue p) => _ouvrir(context, FormulaireControle(portee: p));
Future<bool> ouvrirSevrage(BuildContext context, PorteeVue p) => _ouvrir(context, FormulaireSevrage(portee: p));
Future<bool> ouvrirAdoption(BuildContext context, PorteeVue p) => _ouvrir(context, FormulaireAdoption(source: p));
Future<bool> ouvrirMortalite(BuildContext context,
        {required String sujetType, required String sujetId, required String libelle, required int effectif}) =>
    _ouvrir(context, FormulaireMortalite(sujetType: sujetType, sujetId: sujetId, libelle: libelle, effectif: effectif));
Future<bool> ouvrirPeseeLot(BuildContext context, LotVue l) => _ouvrir(context, FormulairePeseeLot(lot: l));
Future<bool> ouvrirTransfert(BuildContext context, LotVue l) => _ouvrir(context, FormulaireTransfert(source: l));
Future<bool> ouvrirSelection(BuildContext context,
        {required String sourceType, required String sourceId, required String libelle}) =>
    _ouvrir(context, FormulaireSelection(sourceType: sourceType, sourceId: sourceId, libelle: libelle));
Future<bool> ouvrirAjoutReproducteur(BuildContext context) => _ouvrir(context, const FormulaireAjoutReproducteur());
Future<bool> ouvrirSortieReproducteur(BuildContext context, Animal animal) =>
    _ouvrir(context, FormulaireSortieReproducteur(animal: animal));

/// Saisie d'un poids : nombre + unité (g ou kg).
class _ChampPoids extends StatelessWidget {
  const _ChampPoids({required this.controleur, required this.unite, required this.onUnite, this.libelle = 'Poids total'});

  final TextEditingController controleur;
  final String unite;
  final ValueChanged<String> onUnite;
  final String libelle;

  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(
          child: TextField(
            controller: controleur,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
            decoration: InputDecoration(labelText: libelle),
          ),
        ),
        const SizedBox(width: 12),
        Defilant(child: SegmentedButton<String>(
          segments: const [ButtonSegment(value: 'g', label: Text('g')), ButtonSegment(value: 'kg', label: Text('kg'))],
          selected: {unite},
          onSelectionChanged: (s) => onUnite(s.first),
        )),
      ]);
}

double? _nombre(String texte) => double.tryParse(texte.trim().replaceAll(',', '.'));

/// Exécute une saisie : sablier, message, fermeture, rafraîchissement.
mixin _Saisie<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  final operation = nouvelleOperation();
  bool enCours = false;

  Future<void> executer(Future<String?> Function() action) async {
    setState(() => enCours = true);
    try {
      final message = await action();
      if (message == null) return; // l'utilisateur a renoncé (dérogation)
      final ferme = ref.read(sessionProvider).ferme!;
      await rafraichirElevage(ref, ferme.id);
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

// ---------------------------------------------------------------------
// Contrôle et pesée d'une portée
// ---------------------------------------------------------------------

class FormulaireControle extends ConsumerStatefulWidget {
  const FormulaireControle({super.key, required this.portee});
  final PorteeVue portee;

  @override
  ConsumerState<FormulaireControle> createState() => _FormulaireControleState();
}

class _FormulaireControleState extends ConsumerState<FormulaireControle> with _Saisie {
  late final _vivants = TextEditingController(text: '${widget.portee.effectif}');
  final _poids = TextEditingController();
  final _observations = TextEditingController();
  String _unite = 'g';
  String _etat = 'normal';
  DateTime _date = DateTime.now();

  @override
  void dispose() {
    _vivants.dispose();
    _poids.dispose();
    _observations.dispose();
    super.dispose();
  }

  void _valider() {
    final vivants = int.tryParse(_vivants.text);
    if (vivants == null) {
      afficherMessage(context, 'Indiquez le nombre de lapereaux comptés.', erreur: true);
      return;
    }
    final poids = _poids.text.trim().isEmpty ? null : _nombre(_poids.text);
    if (_poids.text.trim().isNotEmpty && (poids == null || poids <= 0)) {
      afficherMessage(context, 'Poids invalide.', erreur: true);
      return;
    }
    final ferme = ref.read(sessionProvider).ferme!;
    executer(() async {
      final res = await controlerPortee(ref.read(supabaseProvider),
          operationId: operation, porteeId: widget.portee.id, date: _date, vivants: vivants,
          poids: poids, unite: _unite, nbPeses: vivants > 0 ? vivants : null, etat: _etat,
          observations: _observations.text.trim().isEmpty ? null : _observations.text.trim());
      ref.invalidate(alertesProvider(ferme.id));
      final ecart = (res['ecart'] as num?)?.toInt() ?? 0;
      if (ecart < 0) return 'Contrôle enregistré : ${-ecart} lapereau(x) de moins que prévu. Enregistrez la mortalité.';
      if (ecart > 0) return 'Contrôle enregistré : $ecart lapereau(x) de plus que prévu. Vérifiez les adoptions.';
      return 'Contrôle enregistré.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.portee;
    return FormulaireCadre(
      titre: 'Contrôle de ${p.code}',
      enCours: enCours,
      valider: _valider,
      enfants: [
        Text('${DateTime.now().difference(p.dateNaissance).inDays} jours · ${p.effectif} lapereaux attendus',
            style: TextStyle(color: Theme.of(context).colorScheme.outline)),
        const SizedBox(height: 16),
        ChampDate(libelle: 'Date du contrôle', date: _date, premiere: p.dateNaissance, onChange: (d) => setState(() => _date = d)),
        const SizedBox(height: 16),
        ChampNombre(controleur: _vivants, libelle: 'Lapereaux vivants comptés'),
        const SizedBox(height: 16),
        _ChampPoids(controleur: _poids, unite: _unite, onUnite: (u) => setState(() => _unite = u),
            libelle: 'Poids total de la portée (facultatif)'),
        const SizedBox(height: 16),
        Defilant(child: SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'normal', label: Text('Normal')),
            ButtonSegment(value: 'a_surveiller', label: Text('À surveiller')),
            ButtonSegment(value: 'probleme', label: Text('Problème')),
          ],
          selected: {_etat},
          onSelectionChanged: (s) => setState(() => _etat = s.first),
        )),
        const SizedBox(height: 16),
        TextField(controller: _observations, decoration: const InputDecoration(labelText: 'Observations')),
      ],
    );
  }
}

// ---------------------------------------------------------------------
// Sevrage : vers un ou plusieurs lots
// ---------------------------------------------------------------------

class FormulaireSevrage extends ConsumerStatefulWidget {
  const FormulaireSevrage({super.key, required this.portee});
  final PorteeVue portee;

  @override
  ConsumerState<FormulaireSevrage> createState() => _FormulaireSevrageState();
}

class _FormulaireSevrageState extends ConsumerState<FormulaireSevrage> with _Saisie {
  DateTime _date = DateTime.now();
  List<LigneSevrage>? _lignes;

  void _valider() {
    final lignes = _lignes ?? [];
    final erreur = verifierRepartition(lignes, widget.portee.effectif);
    if (erreur != null) {
      afficherMessage(context, erreur, erreur: true);
      return;
    }
    executer(() async {
      final res = await sevrerPortee(ref.read(supabaseProvider),
          operationId: operation, porteeId: widget.portee.id, date: _date, lignes: lignes);
      final reste = (res['reste_sous_la_mere'] as num?)?.toInt() ?? 0;
      final total = lignes.fold<int>(0, (s, l) => s + l.quantite);
      return reste == 0
          ? 'Portée ${widget.portee.code} sevrée : $total lapereaux en lot.'
          : '$total lapereaux sevrés ; $reste restent sous la mère.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final ferme = ref.watch(sessionProvider).ferme!;
    final lots = ref.watch(lotsProvider(ferme.id));
    final p = widget.portee;
    return FormulaireCadre(
      titre: 'Sevrage de ${p.code}',
      libelle: 'Sevrer',
      enCours: enCours,
      valider: _valider,
      enfants: lots.when(
        loading: () => [const Center(child: CircularProgressIndicator())],
        error: (e, _) => [Text(messageLisible(e))],
        data: (tous) {
          final actifs = tous.where((l) => l.actif).toList();
          _lignes ??= [LigneSevrage(nouveauCode: prochainCodeLot(tous.map((l) => l.code)), quantite: p.effectif)];
          final total = _lignes!.fold<int>(0, (s, l) => s + l.quantite);
          return [
            Text('${DateTime.now().difference(p.dateNaissance).inDays} jours · ${p.effectif} lapereaux sous la mère',
                style: TextStyle(color: Theme.of(context).colorScheme.outline)),
            const SizedBox(height: 16),
            ChampDate(libelle: 'Date du sevrage', date: _date, premiere: p.dateNaissance, onChange: (d) => setState(() => _date = d)),
            const SizedBox(height: 16),
            for (final (i, l) in _lignes!.indexed) ...[
              _LigneSevrageWidget(
                key: ObjectKey(l),
                ligne: l,
                lots: actifs,
                onChange: () => setState(() {}),
                onSupprimer: _lignes!.length > 1 ? () => setState(() => _lignes!.removeAt(i)) : null,
              ),
              const SizedBox(height: 12),
            ],
            Row(children: [
              TextButton.icon(
                onPressed: () => setState(() => _lignes!.add(LigneSevrage(
                    lotId: actifs.isNotEmpty ? actifs.first.id : null,
                    nouveauCode: actifs.isEmpty ? prochainCodeLot([...tous.map((l) => l.code), ..._lignes!.map((l) => l.nouveauCode ?? '')]) : null))),
                icon: const Icon(Icons.add),
                label: const Text('Répartir dans un autre lot'),
              ),
              const Spacer(),
              Text('$total / ${p.effectif}',
                  style: TextStyle(color: total > p.effectif ? Theme.of(context).colorScheme.error : null, fontWeight: FontWeight.bold)),
            ]),
          ];
        },
      ),
    );
  }
}

class _LigneSevrageWidget extends StatelessWidget {
  const _LigneSevrageWidget({super.key, required this.ligne, required this.lots, required this.onChange, this.onSupprimer});

  final LigneSevrage ligne;
  final List<LotVue> lots;
  final VoidCallback onChange;
  final VoidCallback? onSupprimer;

  @override
  Widget build(BuildContext context) {
    const nouveau = '__nouveau__';
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Expanded(
        flex: 3,
        child: DropdownButtonFormField<String>(
          initialValue: ligne.lotId ?? nouveau,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Lot'),
          items: [
            const DropdownMenuItem(value: nouveau, child: Text('Nouveau lot')),
            for (final l in lots) DropdownMenuItem(value: l.id, child: Text('Lot ${l.code} (${l.effectif})')),
          ],
          onChanged: (v) {
            ligne.lotId = v == nouveau ? null : v;
            onChange();
          },
        ),
      ),
      if (ligne.lotId == null) ...[
        const SizedBox(width: 8),
        Expanded(
          flex: 2,
          child: TextFormField(
            initialValue: ligne.nouveauCode,
            decoration: const InputDecoration(labelText: 'Code'),
            onChanged: (v) => ligne.nouveauCode = v.trim(),
          ),
        ),
      ],
      const SizedBox(width: 8),
      SizedBox(
        width: 84,
        child: TextFormField(
          initialValue: '${ligne.quantite}',
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: const InputDecoration(labelText: 'Nombre'),
          onChanged: (v) {
            ligne.quantite = int.tryParse(v) ?? 0;
            onChange();
          },
        ),
      ),
      if (onSupprimer != null)
        IconButton(tooltip: tr('Retirer'), onPressed: onSupprimer, icon: const Icon(Icons.close)),
    ]);
  }
}

// ---------------------------------------------------------------------
// Adoption vers une autre portée
// ---------------------------------------------------------------------

class FormulaireAdoption extends ConsumerStatefulWidget {
  const FormulaireAdoption({super.key, required this.source});
  final PorteeVue source;

  @override
  ConsumerState<FormulaireAdoption> createState() => _FormulaireAdoptionState();
}

class _FormulaireAdoptionState extends ConsumerState<FormulaireAdoption> with _Saisie {
  final _quantite = TextEditingController(text: '1');
  String? _destination;
  String? _motif;
  DateTime _date = DateTime.now();

  @override
  void dispose() {
    _quantite.dispose();
    super.dispose();
  }

  void _valider(List<ValeurListe> motifs) {
    final q = int.tryParse(_quantite.text) ?? 0;
    if (_destination == null || q <= 0 || _motif == null) {
      afficherMessage(context, 'Choisissez la portée d\'accueil, le nombre et le motif.', erreur: true);
      return;
    }
    final ferme = ref.read(sessionProvider).ferme!;
    final libelle = motifs.where((m) => m.code == _motif).firstOrNull?.libelle ?? _motif!;
    executer(() async {
      await transferer(ref.read(supabaseProvider),
          operationId: operation, fermeId: ferme.id, type: 'adoption', sourceId: widget.source.id,
          destinationId: _destination!, quantite: q, date: _date, motif: libelle);
      return '$q lapereau(x) confié(s) à une autre mère.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final ferme = ref.watch(sessionProvider).ferme!;
    final portees = ref.watch(porteesProvider(ferme.id)).maybeWhen(data: (l) => l, orElse: () => const <PorteeVue>[]);
    final animaux = ref.watch(animauxProvider(ferme.id)).maybeWhen(data: (l) => l, orElse: () => const <Animal>[]);
    final motifs = ref.watch(listesProvider).maybeWhen(data: (m) => m['motif_adoption'] ?? const <ValeurListe>[], orElse: () => const <ValeurListe>[]);
    final codeMere = {for (final a in animaux) a.id: a.code};
    final accueil = portees.where((p) => p.statut == 'allaitement' && p.id != widget.source.id).toList();
    return FormulaireCadre(
      titre: 'Adoption depuis ${widget.source.code}',
      enCours: enCours,
      valider: () => _valider(motifs),
      enfants: [
        DropdownButtonFormField<String>(
          initialValue: _destination,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Portée d\'accueil'),
          items: [
            for (final p in accueil)
              DropdownMenuItem(value: p.id, child: Text('${p.code} · mère ${codeMere[p.mereId] ?? '?'} · ${p.effectif} lapereaux')),
          ],
          onChanged: (v) => setState(() => _destination = v),
        ),
        const SizedBox(height: 16),
        ChampNombre(controleur: _quantite, libelle: 'Nombre de lapereaux (sur ${widget.source.effectif})'),
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          initialValue: _motif,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Motif'),
          items: [for (final m in motifs) DropdownMenuItem(value: m.code, child: Text(m.libelle))],
          onChanged: (v) => setState(() => _motif = v),
        ),
        const SizedBox(height: 16),
        ChampDate(libelle: 'Date', date: _date, premiere: widget.source.dateNaissance, onChange: (d) => setState(() => _date = d)),
      ],
    );
  }
}

// ---------------------------------------------------------------------
// Mortalité (portée ou lot)
// ---------------------------------------------------------------------

class FormulaireMortalite extends ConsumerStatefulWidget {
  const FormulaireMortalite({super.key, required this.sujetType, required this.sujetId, required this.libelle, required this.effectif});
  final String sujetType;
  final String sujetId;
  final String libelle;
  final int effectif;

  @override
  ConsumerState<FormulaireMortalite> createState() => _FormulaireMortaliteState();
}

class _FormulaireMortaliteState extends ConsumerState<FormulaireMortalite> with _Saisie {
  final _quantite = TextEditingController(text: '1');
  final _observations = TextEditingController();
  String? _cause;
  DateTime _date = DateTime.now();

  @override
  void dispose() {
    _quantite.dispose();
    _observations.dispose();
    super.dispose();
  }

  void _valider() {
    final q = int.tryParse(_quantite.text) ?? 0;
    if (q <= 0 || _cause == null) {
      afficherMessage(context, 'Indiquez le nombre de morts et la cause présumée.', erreur: true);
      return;
    }
    final ferme = ref.read(sessionProvider).ferme!;
    executer(() async {
      final res = await enregistrerMortalite(ref.read(supabaseProvider),
          operationId: operation, fermeId: ferme.id, sujetType: widget.sujetType, sujetId: widget.sujetId,
          date: _date, quantite: q, cause: _cause!,
          observations: _observations.text.trim().isEmpty ? null : _observations.text.trim());
      return 'Mortalité enregistrée : il reste ${res['effectif_restant']} lapin(s) dans ${widget.libelle}.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final causes = ref.watch(listesProvider).maybeWhen(data: (m) => m['cause_mortalite'] ?? const <ValeurListe>[], orElse: () => const <ValeurListe>[]);
    return FormulaireCadre(
      titre: 'Mortalité · ${widget.libelle}',
      enCours: enCours,
      valider: _valider,
      enfants: [
        ChampDate(libelle: 'Date du décès', date: _date, onChange: (d) => setState(() => _date = d)),
        const SizedBox(height: 16),
        ChampNombre(controleur: _quantite, libelle: 'Nombre de morts (sur ${widget.effectif})'),
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          initialValue: _cause,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Cause présumée'),
          items: [for (final c in causes) DropdownMenuItem(value: c.code, child: Text(c.libelle))],
          onChanged: (v) => setState(() => _cause = v),
        ),
        const SizedBox(height: 16),
        TextField(controller: _observations, maxLines: 2, decoration: const InputDecoration(labelText: 'Observations (symptômes…)')),
      ],
    );
  }
}

// ---------------------------------------------------------------------
// Pesée d'un lot
// ---------------------------------------------------------------------

class FormulairePeseeLot extends ConsumerStatefulWidget {
  const FormulairePeseeLot({super.key, required this.lot});
  final LotVue lot;

  @override
  ConsumerState<FormulairePeseeLot> createState() => _FormulairePeseeLotState();
}

class _FormulairePeseeLotState extends ConsumerState<FormulairePeseeLot> with _Saisie {
  late final _nb = TextEditingController(text: '${widget.lot.effectif}');
  final _poids = TextEditingController();
  String _unite = 'kg';
  DateTime _date = DateTime.now();

  @override
  void dispose() {
    _nb.dispose();
    _poids.dispose();
    super.dispose();
  }

  void _valider() {
    final nb = int.tryParse(_nb.text) ?? 0;
    final poids = _nombre(_poids.text);
    if (nb <= 0 || poids == null || poids <= 0) {
      afficherMessage(context, 'Indiquez le nombre de lapins pesés et le poids total.', erreur: true);
      return;
    }
    final ferme = ref.read(sessionProvider).ferme!;
    executer(() async {
      final res = await peser(ref.read(supabaseProvider),
          operationId: operation, fermeId: ferme.id, sujetType: 'lot', sujetId: widget.lot.id,
          date: _date, nb: nb, poids: poids, unite: _unite);
      return 'Pesée enregistrée : ${poidsTexte((res['poids_moyen_kg'] as num).toDouble())} en moyenne.';
    });
  }

  @override
  Widget build(BuildContext context) => FormulaireCadre(
        titre: 'Pesée du lot ${widget.lot.code}',
        enCours: enCours,
        valider: _valider,
        enfants: [
          ChampDate(libelle: 'Date de la pesée', date: _date, premiere: widget.lot.dateConstitution, onChange: (d) => setState(() => _date = d)),
          const SizedBox(height: 16),
          ChampNombre(controleur: _nb, libelle: 'Nombre de lapins pesés'),
          const SizedBox(height: 16),
          _ChampPoids(controleur: _poids, unite: _unite, onUnite: (u) => setState(() => _unite = u)),
        ],
      );
}

// ---------------------------------------------------------------------
// Transfert entre lots
// ---------------------------------------------------------------------

class FormulaireTransfert extends ConsumerStatefulWidget {
  const FormulaireTransfert({super.key, required this.source});
  final LotVue source;

  @override
  ConsumerState<FormulaireTransfert> createState() => _FormulaireTransfertState();
}

class _FormulaireTransfertState extends ConsumerState<FormulaireTransfert> with _Saisie {
  final _quantite = TextEditingController(text: '1');
  final _motif = TextEditingController();
  String? _destination;
  DateTime _date = DateTime.now();

  @override
  void dispose() {
    _quantite.dispose();
    _motif.dispose();
    super.dispose();
  }

  void _valider() {
    final q = int.tryParse(_quantite.text) ?? 0;
    if (_destination == null || q <= 0) {
      afficherMessage(context, 'Choisissez le lot de destination et le nombre.', erreur: true);
      return;
    }
    final ferme = ref.read(sessionProvider).ferme!;
    executer(() async {
      await transferer(ref.read(supabaseProvider),
          operationId: operation, fermeId: ferme.id, type: 'transfert', sourceId: widget.source.id,
          destinationId: _destination!, quantite: q, date: _date,
          motif: _motif.text.trim().isEmpty ? null : _motif.text.trim());
      return '$q lapin(s) transféré(s).';
    });
  }

  @override
  Widget build(BuildContext context) {
    final ferme = ref.watch(sessionProvider).ferme!;
    final lots = ref.watch(lotsProvider(ferme.id)).maybeWhen(data: (l) => l, orElse: () => const <LotVue>[]);
    return FormulaireCadre(
      titre: 'Transfert depuis le lot ${widget.source.code}',
      enCours: enCours,
      valider: _valider,
      enfants: [
        DropdownButtonFormField<String>(
          initialValue: _destination,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Lot de destination'),
          items: [
            for (final l in lots.where((l) => l.actif && l.id != widget.source.id))
              DropdownMenuItem(value: l.id, child: Text('Lot ${l.code} (${l.effectif})')),
          ],
          onChanged: (v) => setState(() => _destination = v),
        ),
        const SizedBox(height: 16),
        ChampNombre(controleur: _quantite, libelle: 'Nombre de lapins (sur ${widget.source.effectif})'),
        const SizedBox(height: 16),
        ChampDate(libelle: 'Date', date: _date, premiere: widget.source.dateConstitution, onChange: (d) => setState(() => _date = d)),
        const SizedBox(height: 16),
        TextField(controller: _motif, decoration: const InputDecoration(labelText: 'Motif (facultatif)')),
      ],
    );
  }
}

// ---------------------------------------------------------------------
// Sélection d'un futur reproducteur (depuis un lot ou une portée)
// ---------------------------------------------------------------------

class FormulaireSelection extends ConsumerStatefulWidget {
  const FormulaireSelection({super.key, required this.sourceType, required this.sourceId, required this.libelle});
  final String sourceType; // lot, portee
  final String sourceId;
  final String libelle;

  @override
  ConsumerState<FormulaireSelection> createState() => _FormulaireSelectionState();
}

class _FormulaireSelectionState extends ConsumerState<FormulaireSelection> with _Saisie {
  final _code = TextEditingController();
  String _sexe = 'F';
  String? _couleur;
  DateTime _date = DateTime.now();
  DateTime? _naissance;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _valider() {
    final code = _code.text.trim().toUpperCase().replaceAll(' ', '');
    if (code.isEmpty || _couleur == null) {
      afficherMessage(context, 'Indiquez le numéro de boucle et la couleur.', erreur: true);
      return;
    }
    final ferme = ref.read(sessionProvider).ferme!;
    executer(() async {
      await selectionnerReproducteur(ref.read(supabaseProvider),
          operationId: operation, fermeId: ferme.id, sourceType: widget.sourceType, sourceId: widget.sourceId,
          code: code, sexe: _sexe, couleurId: _couleur!, dateEntree: _date, dateNaissance: _naissance);
      return '$code sélectionné(e) comme futur reproducteur.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final ferme = ref.watch(sessionProvider).ferme!;
    final couleurs = ref.watch(couleursProvider(ferme.id)).maybeWhen(data: (l) => l, orElse: () => const <CouleurBoucle>[]);
    return FormulaireCadre(
      titre: 'Futur reproducteur · ${widget.libelle}',
      libelle: 'Sélectionner',
      enCours: enCours,
      valider: _valider,
      enfants: [
        TextField(
          controller: _code,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(labelText: 'Numéro de boucle', hintText: 'ex. J-A120'),
        ),
        const SizedBox(height: 16),
        Defilant(child: SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'F', label: Text('Femelle'), icon: Icon(Icons.female)),
            ButtonSegment(value: 'M', label: Text('Mâle'), icon: Icon(Icons.male)),
          ],
          selected: {_sexe},
          onSelectionChanged: (s) => setState(() => _sexe = s.first),
        )),
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          initialValue: _couleur,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Couleur de boucle'),
          items: [
            for (final c in couleurs)
              DropdownMenuItem(
                value: c.id,
                child: Row(children: [
                  Icon(Icons.circle, size: 14, color: couleurDepuisHex(c.hex)),
                  const SizedBox(width: 8),
                  Text(c.nom),
                ]),
              ),
          ],
          onChanged: (v) => setState(() => _couleur = v),
        ),
        const SizedBox(height: 16),
        ChampDate(libelle: 'Date de sélection', date: _date, onChange: (d) => setState(() => _date = d)),
        if (widget.sourceType == 'lot') ...[
          const SizedBox(height: 16),
          InkWell(
            onTap: () async {
              final d = await showDatePicker(
                context: context,
                initialDate: _naissance ?? DateTime.now().subtract(const Duration(days: 90)),
                firstDate: DateTime.now().subtract(const Duration(days: 730)),
                lastDate: DateTime.now(),
              );
              if (d != null) setState(() => _naissance = d);
            },
            child: InputDecorator(
              decoration: const InputDecoration(
                labelText: 'Date de naissance (estimée)',
                helperText: 'À laisser vide si le lot vient d\'une seule portée',
                prefixIcon: Icon(Icons.cake_outlined),
              ),
              child: Text(_naissance == null ? '—' : dateFr(_naissance)),
            ),
          ),
        ],
      ],
    );
  }
}

// ---------------------------------------------------------------------
// Reproducteur acheté ou reçu en don
// ---------------------------------------------------------------------

/// Erreur déjà formulée pour l'utilisateur (lue par messageLisible via [message]).
class _ErreurSaisie implements Exception {
  const _ErreurSaisie(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Message clair si le numéro de boucle est déjà pris (contrainte unique de la base).
String _messageAnimal(Object e) {
  final brut = '$e';
  if (brut.contains('animaux_ferme_id_code_key') || brut.contains('duplicate key')) {
    return 'Ce numéro de boucle existe déjà dans la ferme (même pour un animal sorti).';
  }
  return messageLisible(e);
}

class FormulaireAjoutReproducteur extends ConsumerStatefulWidget {
  const FormulaireAjoutReproducteur({super.key});

  @override
  ConsumerState<FormulaireAjoutReproducteur> createState() => _FormulaireAjoutReproducteurState();
}

class _FormulaireAjoutReproducteurState extends ConsumerState<FormulaireAjoutReproducteur> with _Saisie {
  final _code = TextEditingController();
  final _observations = TextEditingController();
  String _sexe = 'F';
  String? _couleur;
  String _origine = 'achete';
  DateTime? _naissance;
  bool _estimee = true;
  DateTime _entree = DateTime.now();

  @override
  void dispose() {
    _code.dispose();
    _observations.dispose();
    super.dispose();
  }

  void _valider() {
    final code = _code.text.trim().toUpperCase().replaceAll(' ', '');
    if (code.isEmpty || _couleur == null || _naissance == null) {
      afficherMessage(context, 'Indiquez le numéro de boucle, la couleur et la date de naissance.', erreur: true);
      return;
    }
    if (_naissance!.isAfter(_entree)) {
      afficherMessage(context, 'La date d\'entrée ne peut pas précéder la naissance.', erreur: true);
      return;
    }
    final ferme = ref.read(sessionProvider).ferme!;
    final actifs = ref.read(animauxProvider(ferme.id)).maybeWhen(data: (l) => l, orElse: () => const <Animal>[]);
    if (actifs.any((a) => a.code == code)) {
      afficherMessage(context, 'Ce numéro de boucle existe déjà dans la ferme (même pour un animal sorti).', erreur: true);
      return;
    }
    executer(() async {
      try {
        await ajouterReproducteur(ref.read(supabaseProvider),
            operationId: operation, fermeId: ferme.id, code: code, sexe: _sexe, couleurId: _couleur!,
            origine: _origine, dateNaissance: _naissance!, naissanceEstimee: _estimee, dateEntree: _entree,
            observations: _observations.text.trim().isEmpty ? null : _observations.text.trim());
      } catch (e) {
        throw _ErreurSaisie(_messageAnimal(e));
      }
      return '$code ajouté(e) au cheptel.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final ferme = ref.watch(sessionProvider).ferme!;
    final couleurs = ref.watch(couleursProvider(ferme.id)).maybeWhen(data: (l) => l, orElse: () => const <CouleurBoucle>[]);
    final aujourdhui = DateTime.now();
    return FormulaireCadre(
      titre: 'Nouveau reproducteur',
      libelle: 'Ajouter',
      enCours: enCours,
      valider: _valider,
      enfants: [
        TextField(
          controller: _code,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(labelText: 'Numéro de boucle', hintText: 'ex. J-A120'),
        ),
        const SizedBox(height: 16),
        Defilant(child: SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'F', label: Text('Femelle'), icon: Icon(Icons.female)),
            ButtonSegment(value: 'M', label: Text('Mâle'), icon: Icon(Icons.male)),
          ],
          selected: {_sexe},
          onSelectionChanged: (s) => setState(() => _sexe = s.first),
        )),
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          initialValue: _couleur,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Couleur de boucle', helperText: 'Elle indique la race'),
          items: [
            for (final c in couleurs)
              DropdownMenuItem(
                value: c.id,
                child: Row(children: [
                  Icon(Icons.circle, size: 14, color: couleurDepuisHex(c.hex)),
                  const SizedBox(width: 8),
                  Text(c.nom),
                ]),
              ),
          ],
          onChanged: (v) => setState(() => _couleur = v),
        ),
        const SizedBox(height: 16),
        Defilant(child: SegmentedButton<String>(
          segments: [for (final e in originesReproducteur.entries) ButtonSegment(value: e.key, label: Text(e.value))],
          selected: {_origine},
          onSelectionChanged: (s) => setState(() => _origine = s.first),
        )),
        const SizedBox(height: 16),
        InkWell(
          onTap: () async {
            final d = await showDatePicker(
              context: context,
              initialDate: _naissance ?? aujourdhui.subtract(const Duration(days: 150)),
              firstDate: aujourdhui.subtract(const Duration(days: 365 * 6)),
              lastDate: aujourdhui,
            );
            if (d != null) setState(() => _naissance = d);
          },
          child: InputDecorator(
            decoration: const InputDecoration(labelText: 'Date de naissance', prefixIcon: Icon(Icons.cake_outlined)),
            child: Text(_naissance == null ? '—' : dateFr(_naissance)),
          ),
        ),
        CheckboxListTile(
          value: _estimee,
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: const Text('Date de naissance estimée'),
          onChanged: (v) => setState(() => _estimee = v ?? true),
        ),
        const SizedBox(height: 8),
        ChampDate(
          libelle: 'Date d\'entrée dans le cheptel',
          date: _entree,
          premiere: aujourdhui.subtract(const Duration(days: 365 * 6)),
          onChange: (d) => setState(() => _entree = d),
        ),
        const SizedBox(height: 16),
        TextField(controller: _observations, maxLines: 2, decoration: const InputDecoration(labelText: 'Observations (facultatif)')),
      ],
    );
  }
}

// ---------------------------------------------------------------------
// Sortie d'un reproducteur : mort, réforme, consommation, don
// ---------------------------------------------------------------------

class FormulaireSortieReproducteur extends ConsumerStatefulWidget {
  const FormulaireSortieReproducteur({super.key, required this.animal});
  final Animal animal;

  @override
  ConsumerState<FormulaireSortieReproducteur> createState() => _FormulaireSortieReproducteurState();
}

class _FormulaireSortieReproducteurState extends ConsumerState<FormulaireSortieReproducteur> with _Saisie {
  final _observations = TextEditingController();
  String? _motif;
  String? _cause;
  DateTime _date = DateTime.now();

  @override
  void dispose() {
    _observations.dispose();
    super.dispose();
  }

  void _valider(String motif) {
    if (motif == 'mort' && _cause == null) {
      afficherMessage(context, 'Choisissez la cause présumée du décès.', erreur: true);
      return;
    }
    final ferme = ref.read(sessionProvider).ferme!;
    final a = widget.animal;
    final obs = _observations.text.trim().isEmpty ? null : _observations.text.trim();
    executer(() async {
      final client = ref.read(supabaseProvider);
      if (motif == 'mort') {
        await enregistrerMortalite(client,
            operationId: operation, fermeId: ferme.id, sujetType: 'animal', sujetId: a.id,
            date: _date, quantite: 1, cause: _cause!, observations: obs);
        return 'Décès de ${a.code} enregistré : retiré(e) du cheptel.';
      }
      await sortirAnimal(client, operationId: operation, animalId: a.id, date: _date, motif: motif, observations: obs);
      return '${a.code} retiré(e) du cheptel (${(motifsSortie[motif] ?? motif).toLowerCase()}).';
    });
  }

  @override
  Widget build(BuildContext context) {
    final ferme = ref.watch(sessionProvider).ferme!;
    final a = widget.animal;
    final motifs = motifsSortiePour(ferme.role);
    final motif = _motif ?? (motifs.isEmpty ? null : motifs.first);
    final causes = ref.watch(listesProvider).maybeWhen(data: (m) => m['cause_mortalite'] ?? const <ValeurListe>[], orElse: () => const <ValeurListe>[]);
    return FormulaireCadre(
      titre: 'Retirer ${a.code} du cheptel',
      enCours: enCours,
      valider: motif == null ? () => Navigator.pop(context) : () => _valider(motif),
      libelle: motif == null ? 'Fermer' : 'Enregistrer',
      enfants: [
        if (motif == null)
          const Text('Votre rôle ne permet pas de retirer un reproducteur.')
        else ...[
          Defilant(child: SegmentedButton<String>(
            segments: [for (final m in motifs) ButtonSegment(value: m, label: Text(motifsSortie[m]!))],
            selected: {motif},
            onSelectionChanged: (s) => setState(() => _motif = s.first),
          )),
          const SizedBox(height: 16),
          ChampDate(
            libelle: motif == 'mort' ? 'Date du décès' : 'Date de sortie',
            date: _date,
            premiere: a.dateNaissance,
            onChange: (d) => setState(() => _date = d),
          ),
          if (motif == 'mort') ...[
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              initialValue: _cause,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Cause présumée'),
              items: [for (final c in causes) DropdownMenuItem(value: c.code, child: Text(c.libelle))],
              onChanged: (v) => setState(() => _cause = v),
            ),
          ],
          const SizedBox(height: 16),
          TextField(
            controller: _observations,
            maxLines: 2,
            decoration: InputDecoration(labelText: motif == 'mort' ? 'Observations (symptômes…)' : 'Observations (facultatif)'),
          ),
          const SizedBox(height: 12),
          Text(
            'Pour une vente, passez par Ventes (produit « Reproducteur »).',
            style: TextStyle(color: Theme.of(context).colorScheme.outline),
          ),
        ],
      ],
    );
  }
}
