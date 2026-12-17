// Formulaires de gestion : vente, encaissement, autre recette, dépense, règlement.
import 'package:flutter/material.dart' hide Text, InputDecoration;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/session.dart';
import '../data/depots.dart';
import '../data/elevage.dart';
import '../data/finances.dart';
import '../data/regroupement.dart';
import '../data/reproduction.dart';
import 'etats.dart';
import 'formulaires_reproduction.dart';
import 'defilant.dart';
import '../i18n/i18n.dart';
import '../data/abattage.dart';

Future<bool> _ouvrir(BuildContext context, Widget formulaire) async =>
    (await showDialog<bool>(context: context, builder: (_) => formulaire)) ?? false;

Future<bool> ouvrirVente(BuildContext context) => _ouvrir(context, const FormulaireVente());
Future<bool> ouvrirEncaissement(BuildContext context, {VenteVue? vente}) => _ouvrir(context, FormulaireEncaissement(vente: vente));
Future<bool> ouvrirDepense(BuildContext context) => _ouvrir(context, const FormulaireDepense());
Future<bool> ouvrirReglement(BuildContext context, Depense d) => _ouvrir(context, FormulaireReglement(depense: d));

double? _nombre(String t) => double.tryParse(t.trim().replaceAll(',', '.'));
String? _texte(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
List<T> _donnees<T>(AsyncValue<List<T>> v) => v.maybeWhen(data: (l) => l, orElse: () => <T>[]);
List<ValeurListe> _liste(WidgetRef ref, String nom) =>
    ref.watch(listesProvider).maybeWhen(data: (m) => m[nom] ?? const <ValeurListe>[], orElse: () => const <ValeurListe>[]);

final _decimal = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))];
final _entier = [FilteringTextInputFormatter.allow(RegExp(r'[0-9 ]'))];
const _clavierDecimal = TextInputType.numberWithOptions(decimal: true);

const _nouveau = '__nouveau__';
const _aucun = '__aucun__';

/// Exécute une saisie : sablier, message, fermeture, rafraîchissement. null = l'utilisateur a renoncé.
mixin _Saisie<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  final operation = nouvelleOperation();
  bool enCours = false;

  Future<void> executer(Future<String?> Function() action) async {
    setState(() => enCours = true);
    try {
      final message = await action();
      if (message == null) return;
      final ferme = ref.read(sessionProvider).ferme!;
      await rafraichirFinances(ref, ferme.id);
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

/// Choix d'un mode de paiement.
class _ModePaiement extends StatelessWidget {
  const _ModePaiement({required this.modes, required this.valeur, required this.onChange});
  final List<ValeurListe> modes;
  final String valeur;
  final ValueChanged<String> onChange;

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<String>(
        key: ValueKey('modes-${modes.length}'),
        initialValue: modes.any((m) => m.code == valeur) ? valeur : null,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Mode de paiement'),
        items: [for (final m in modes) DropdownMenuItem(value: m.code, child: Text(m.libelle))],
        onChanged: (v) => onChange(v ?? 'especes'),
      );
}

/// Choix d'un client ou d'un fournisseur existant, ou saisie d'un nouveau.
class _ChoixTiers extends StatelessWidget {
  const _ChoixTiers({
    required this.libelle,
    required this.tiers,
    required this.valeur,
    required this.onChange,
    required this.nom,
    required this.telephone,
    required this.libelleAucun,
  });
  final String libelle;
  final List<Tiers> tiers;
  final String valeur; // id, _nouveau ou _aucun
  final ValueChanged<String> onChange;
  final TextEditingController nom;
  final TextEditingController telephone;
  final String libelleAucun;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        DropdownButtonFormField<String>(
          key: ValueKey('tiers-${tiers.length}'),
          initialValue: valeur == _aucun || valeur == _nouveau || tiers.any((t) => t.id == valeur) ? valeur : _aucun,
          isExpanded: true,
          decoration: InputDecoration(labelText: libelle),
          items: [
            DropdownMenuItem(value: _aucun, child: Text(libelleAucun)),
            const DropdownMenuItem(value: _nouveau, child: Text('+ Nouveau…')),
            for (final t in tiers)
              DropdownMenuItem(value: t.id, child: Text(t.telephone == null ? t.nom : '${t.nom} · ${t.telephone}')),
          ],
          onChanged: (v) => onChange(v ?? _aucun),
        ),
        if (valeur == _nouveau) ...[
          const SizedBox(height: 12),
          Row(children: [
            Expanded(flex: 3, child: TextField(controller: nom, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Nom'))),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: TextField(
                controller: telephone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Téléphone (facultatif)'),
              ),
            ),
          ]),
        ],
      ]);
}

// ---------------------------------------------------------------------
// Vente
// ---------------------------------------------------------------------

class FormulaireVente extends ConsumerStatefulWidget {
  const FormulaireVente({super.key});

  @override
  ConsumerState<FormulaireVente> createState() => _FormulaireVenteState();
}

class _FormulaireVenteState extends ConsumerState<FormulaireVente> with _Saisie {
  DateTime _date = DateTime.now();
  String _client = _aucun;
  final _clientNom = TextEditingController();
  final _clientTel = TextEditingController();
  final _lignes = [LigneVenteSaisie()];
  String _paye = 'tout'; // tout, partie, rien
  final _recu = TextEditingController();
  String _mode = 'especes';
  final _reference = TextEditingController();

  @override
  void dispose() {
    for (final c in [_clientNom, _clientTel, _recu, _reference]) {
      c.dispose();
    }
    super.dispose();
  }

  double get _total => _lignes.fold<double>(0, (s, l) => s + (l.montant ?? 0));

  void _valider() {
    final erreur = verifierVente(_lignes);
    if (erreur != null) {
      afficherMessage(context, erreur, erreur: true);
      return;
    }
    if (_client == _nouveau && _texte(_clientNom) == null) {
      afficherMessage(context, 'Indiquez le nom du nouveau client.', erreur: true);
      return;
    }
    final total = _total;
    final recu = switch (_paye) { 'tout' => total, 'rien' => 0.0, _ => lireMontant(_recu.text) ?? -1.0 };
    if (recu < 0 || recu > total) {
      afficherMessage(context, 'Le montant reçu doit être compris entre 0 et ${montantTexte(total)}.', erreur: true);
      return;
    }
    final ferme = ref.read(sessionProvider).ferme!;
    final vente = <String, dynamic>{
      'date_vente': dateIso(_date),
      if (_client == _nouveau) 'client_nom': _texte(_clientNom),
      if (_client == _nouveau) 'client_telephone': ?_texte(_clientTel),
      if (_client != _nouveau && _client != _aucun) 'client_id': _client,
      'lignes': _lignes.map((l) => l.versJson()).toList(),
      if (recu > 0) 'encaissement': {'montant': recu, 'mode_paiement_code': _mode, 'reference': ?_texte(_reference)},
    };
    executer(() async {
      final client = ref.read(supabaseProvider);
      Future<Map<String, dynamic>> envoyer(String? motif) =>
          enregistrerVente(client, operationId: operation, fermeId: ferme.id, vente: {...vente, 'motif_derogation': ?motif});
      Map<String, dynamic> res;
      try {
        res = await envoyer(null);
      } catch (e) {
        // Délai d'attente d'un médicament : le propriétaire, l'administrateur ou le comptable peut passer outre, avec un motif
        if (codeErreur(e) != 'DELAI_ATTENTE' || !peutAnnulerVente(ferme.role)) rethrow;
        if (!mounted) return null;
        final motif = await demanderMotif(context, '${messageLisible(e)}.\n\nVendre quand même ? Le motif est gardé dans l\'historique.',
            titre: 'Délai d\'attente en cours');
        if (motif == null) return null;
        res = await envoyer(motif);
      }
      rafraichirCongelateur(ref, ferme.id); // carcasses sorties du congélateur
      final reste = (res['reste_du'] as num?)?.toDouble() ?? 0;
      return 'Vente ${res['code']} enregistrée : ${montantTexte(res['montant'] as num)}'
          '${reste > 0 ? ', reste à encaisser ${montantTexte(reste)}' : ', payée'}.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final ferme = ref.watch(sessionProvider).ferme!;
    final clients = _donnees(ref.watch(tiersProvider(ferme.id))).where((t) => t.client).toList();
    final lots = _donnees(ref.watch(lotsProvider(ferme.id))).where((l) => l.actif && l.effectif > 0).toList();
    final portees = _donnees(ref.watch(porteesProvider(ferme.id))).where((p) => p.statut == 'allaitement' && p.effectif > 0).toList();
    final animaux = _donnees(ref.watch(animauxProvider(ferme.id)));
    final modes = _liste(ref, 'mode_paiement');
    // Viande : carcasses vendables à la date de la vente, les plus proches de leur date limite d'abord
    final carcasses = carcassesVendables(_donnees(ref.watch(carcassesStockProvider(ferme.id))), _date);
    for (final l in _lignes.where((l) => l.estViande)) {
      l.disponible = carcasses.length;
      final q = l.quantite;
      l.poidsKg = q == null ? null : poidsPremieresCarcasses(carcasses, q.round());
    }
    final total = _total;
    return FormulaireCadre(
      titre: 'Nouvelle vente',
      enCours: enCours,
      valider: _valider,
      enfants: [
        ChampDate(libelle: 'Date de la vente', date: _date, onChange: (d) => setState(() => _date = d)),
        const SizedBox(height: 16),
        _ChoixTiers(
          libelle: 'Client',
          libelleAucun: 'Client de passage',
          tiers: clients,
          valeur: _client,
          onChange: (v) => setState(() => _client = v),
          nom: _clientNom,
          telephone: _clientTel,
        ),
        const SizedBox(height: 16),
        for (final (i, l) in _lignes.indexed) ...[
          _LigneVenteWidget(
            key: ObjectKey(l),
            ligne: l,
            lots: lots,
            portees: portees,
            animaux: animaux,
            carcasses: carcasses,
            onChange: () => setState(() {}),
            onSupprimer: _lignes.length > 1 ? () => setState(() => _lignes.removeAt(i)) : null,
          ),
          const SizedBox(height: 8),
        ],
        Row(children: [
          TextButton.icon(
            onPressed: () => setState(() => _lignes.add(LigneVenteSaisie())),
            icon: const Icon(Icons.add),
            label: const Text('Ajouter une ligne'),
          ),
          const Spacer(),
          Text('Total : ${montantTexte(total)}', style: const TextStyle(fontWeight: FontWeight.bold)),
        ]),
        const SizedBox(height: 16),
        Defilant(child: SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'tout', label: Text('Payé')),
            ButtonSegment(value: 'partie', label: Text('Une partie')),
            ButtonSegment(value: 'rien', label: Text('À crédit')),
          ],
          selected: {_paye},
          onSelectionChanged: (s) => setState(() => _paye = s.first),
        )),
        if (_paye == 'partie') ...[
          const SizedBox(height: 12),
          TextField(
            controller: _recu,
            keyboardType: TextInputType.number,
            inputFormatters: _entier,
            decoration: const InputDecoration(labelText: 'Montant reçu', suffixText: 'FCFA'),
          ),
        ],
        if (_paye != 'rien') ...[
          const SizedBox(height: 12),
          _ModePaiement(modes: modes, valeur: _mode, onChange: (v) => setState(() => _mode = v)),
          const SizedBox(height: 12),
          TextField(controller: _reference, decoration: const InputDecoration(labelText: 'Référence (n° de transaction…, facultatif)')),
        ],
        const SizedBox(height: 8),
        Text('Les lapins vendus sortent de leur lot, de leur portée ou de l\'élevage dès l\'enregistrement.',
            style: TextStyle(color: Theme.of(context).colorScheme.outline)),
      ],
    );
  }
}

class _LigneVenteWidget extends StatelessWidget {
  const _LigneVenteWidget({
    super.key,
    required this.ligne,
    required this.lots,
    required this.portees,
    required this.animaux,
    required this.carcasses,
    required this.onChange,
    this.onSupprimer,
  });

  final LigneVenteSaisie ligne;
  final List<LotVue> lots;
  final List<PorteeVue> portees;
  final List<Animal> animaux;
  final List<CarcasseStock> carcasses;
  final VoidCallback onChange;
  final VoidCallback? onSupprimer;

  @override
  Widget build(BuildContext context) {
    final l = ligne;
    final sources = <DropdownMenuItem<String>>[
      if (l.sourceType == 'lot')
        for (final x in lots) DropdownMenuItem(value: x.id, child: Text('Lot ${x.code} (${x.effectif} lapins)')),
      if (l.sourceType == 'portee')
        for (final x in portees) DropdownMenuItem(value: x.id, child: Text('${x.code} (${x.effectif})')),
      if (l.sourceType == 'animal')
        for (final x in animaux) DropdownMenuItem(value: x.id, child: Text('${x.code} (${x.sexe == 'F' ? 'femelle' : 'mâle'})')),
    ];
    final montant = l.montant;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: l.type,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Produit vendu'),
                items: [
                  // « Carcasses » (lot abattu à la vente) : remplacé par la viande du congélateur
                  for (final e in libellesTypesVente.entries)
                    // « Viande (congélateur) » : seulement s'il reste des carcasses
                    if ((e.key != 'carcasse' || l.type == 'carcasse') && (e.key != 'viande' || l.type == 'viande' || carcasses.isNotEmpty))
                      DropdownMenuItem(value: e.key, child: Text(e.value)),
                ],
                onChanged: (v) {
                  l.type = v ?? 'lapin_vif';
                  if (l.type == 'reproducteur' && l.sourceType == 'portee') l.sourceType = 'animal';
                  if (l.estViande) l.parKg = true;
                  if (l.estAbattu) l.parKg = false;
                  if (!l.avecLapins && !l.estViande && !l.estAbattu) l.parKg = false;
                  onChange();
                },
              ),
            ),
            if (onSupprimer != null) IconButton(tooltip: tr('Retirer la ligne'), onPressed: onSupprimer, icon: const Icon(Icons.close)),
          ]),
          if (l.avecLapins) ...[
            const SizedBox(height: 12),
            Defilant(child: SegmentedButton<String>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 'lot', label: Text('Lot')),
                ButtonSegment(value: 'portee', label: Text('Portée')),
                ButtonSegment(value: 'animal', label: Text('Animal')),
              ],
              selected: {l.sourceType},
              onSelectionChanged: (s) {
                l.sourceType = s.first;
                l.sourceId = null;
                if (s.first == 'animal') l.quantite = 1;
                onChange();
              },
            )),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              key: ValueKey('source-${l.sourceType}-${sources.length}'),
              initialValue: sources.any((i) => i.value == l.sourceId) ? l.sourceId : null,
              isExpanded: true,
              decoration: InputDecoration(labelText: switch (l.sourceType) { 'portee' => 'Portée', 'animal' => 'Animal', _ => 'Lot' }),
              items: sources,
              onChanged: (v) {
                l.sourceId = v;
                onChange();
              },
            ),
          ],
          if (l.estViande) ...[
            const SizedBox(height: 10),
            Text(
              carcasses.isEmpty
                  ? 'Congélateur vide : enregistrez d\'abord un abattage.'
                  : 'Au congélateur : ${carcasses.length} carcasse(s) · ${poidsTexte(carcasses.fold<double>(0, (s, c) => s + c.poidsKg))}',
              style: TextStyle(color: Theme.of(context).colorScheme.outline),
            ),
          ],
          // Lapins vivants ou abattus : vendus au nombre (prix par lapin) ou au poids (prix du kg)
          if (l.avecLapins || l.estAbattu) ...[
            const SizedBox(height: 12),
            Defilant(child: SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: false, label: Text('Au nombre')),
                ButtonSegment(value: true, label: Text('Au poids')),
              ],
              selected: {l.parKg},
              onSelectionChanged: (s) {
                l.parKg = s.first;
                onChange();
              },
            )),
          ],
          const SizedBox(height: 12),
          Row(children: [
            if (!(l.estAbattu && l.parKg))
              Expanded(
                child: TextFormField(
                  key: ValueKey('q-${l.sourceType}-${l.type}'),
                  initialValue: l.quantite == null ? '' : _sansZero(l.quantite!),
                  keyboardType: l.avecLapins || l.estViande || l.estAbattu ? TextInputType.number : _clavierDecimal,
                  inputFormatters: l.avecLapins || l.estViande || l.estAbattu ? [FilteringTextInputFormatter.digitsOnly] : _decimal,
                  decoration: InputDecoration(
                    labelText: l.estViande
                        ? 'Nombre de carcasses'
                        : l.avecLapins || l.estAbattu
                            ? 'Nombre de lapins'
                            : 'Quantité',
                    helperText: l.avecLapins && l.parKg ? 'Sortent de l\'effectif' : null,
                  ),
                  onChanged: (v) {
                    l.quantite = _nombre(v);
                    onChange();
                  },
                ),
              ),
            if (l.estViande) ...[
              const SizedBox(width: 12),
              Expanded(
                child: InputDecorator(
                  decoration: const InputDecoration(labelText: 'Poids', helperText: 'Carcasses les plus anciennes'),
                  child: Text(l.poidsKg == null ? '—' : poidsTexte(l.poidsKg!)),
                ),
              ),
            ],
            if ((l.avecLapins || l.estAbattu) && l.parKg) ...[
              if (!l.estAbattu) const SizedBox(width: 12),
              Expanded(
                child: TextFormField(
                  key: ValueKey('p-${l.type}'),
                  initialValue: l.poidsKg == null ? '' : _sansZero(l.poidsKg!),
                  keyboardType: _clavierDecimal,
                  inputFormatters: _decimal,
                  decoration: const InputDecoration(labelText: 'Poids vendu', suffixText: 'kg'),
                  onChanged: (v) {
                    l.poidsKg = _nombre(v);
                    onChange();
                  },
                ),
              ),
            ],
          ]),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: TextFormField(
                initialValue: l.prix == null ? '' : _sansZero(l.prix!),
                keyboardType: TextInputType.number,
                inputFormatters: _entier,
                decoration: InputDecoration(
                  labelText: l.parKg
                      ? 'Prix du kg'
                      : l.estViande
                          ? 'Prix par carcasse'
                          : l.avecLapins || l.estAbattu
                              ? 'Prix par lapin'
                              : 'Prix unitaire',
                  suffixText: 'FCFA',
                ),
                onChanged: (v) {
                  l.prix = lireMontant(v);
                  onChange();
                },
              ),
            ),
            if (l.estViande) ...[
              const SizedBox(width: 12),
              Defilant(child: SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: false, label: Text('/ carcasse')),
                  ButtonSegment(value: true, label: Text('/ kg')),
                ],
                selected: {l.parKg},
                onSelectionChanged: (s) {
                  l.parKg = s.first;
                  onChange();
                },
              )),
            ],
          ]),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Text(montant == null ? 'Montant : —' : 'Montant : ${montantTexte(montant)}',
                  style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
          ),
        ]),
      ),
    );
  }
}

String _sansZero(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString().replaceAll('.', ',');

// ---------------------------------------------------------------------
// Encaissement (reste d'une vente) ou autre recette
// ---------------------------------------------------------------------

class FormulaireEncaissement extends ConsumerStatefulWidget {
  const FormulaireEncaissement({super.key, this.vente});
  final VenteVue? vente; // null = autre recette (subvention…)

  @override
  ConsumerState<FormulaireEncaissement> createState() => _FormulaireEncaissementState();
}

class _FormulaireEncaissementState extends ConsumerState<FormulaireEncaissement> with _Saisie {
  late final _montant = TextEditingController(text: widget.vente == null ? '' : widget.vente!.resteDu.round().toString());
  final _reference = TextEditingController();
  String _mode = 'especes';
  String? _categorie;
  DateTime _date = DateTime.now();

  @override
  void dispose() {
    _montant.dispose();
    _reference.dispose();
    super.dispose();
  }

  void _valider() {
    final montant = lireMontant(_montant.text);
    final v = widget.vente;
    if (montant == null || montant <= 0) {
      afficherMessage(context, 'Indiquez le montant reçu.', erreur: true);
      return;
    }
    if (v != null && montant > v.resteDu) {
      afficherMessage(context, 'Il ne reste que ${montantTexte(v.resteDu)} à encaisser.', erreur: true);
      return;
    }
    if (v == null && _categorie == null) {
      afficherMessage(context, 'Choisissez la nature de la recette.', erreur: true);
      return;
    }
    final ferme = ref.read(sessionProvider).ferme!;
    executer(() async {
      final res = await encaisser(ref.read(supabaseProvider),
          operationId: operation, fermeId: ferme.id, montant: montant, mode: _mode, date: _date,
          venteId: v?.id, categorie: v == null ? _categorie! : 'vente', reference: _texte(_reference));
      if (v == null) return 'Recette de ${montantTexte(montant)} enregistrée.';
      final reste = (res['reste_du'] as num?)?.toDouble() ?? 0;
      return reste > 0 ? '${montantTexte(montant)} encaissés ; reste ${montantTexte(reste)}.' : 'Vente ${v.code} soldée.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.vente;
    final modes = _liste(ref, 'mode_paiement');
    final categories = _liste(ref, 'categorie_recette').where((c) => c.code != 'vente').toList();
    return FormulaireCadre(
      titre: v == null ? 'Autre recette' : 'Encaisser ${v.code}',
      enCours: enCours,
      valider: _valider,
      enfants: [
        if (v != null)
          Text('${v.clientNom ?? 'Client de passage'} · total ${montantTexte(v.montant)} · déjà reçu ${montantTexte(v.encaisse)}',
              style: TextStyle(color: Theme.of(context).colorScheme.outline))
        else
          DropdownButtonFormField<String>(
            initialValue: _categorie,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Nature'),
            items: [for (final c in categories) DropdownMenuItem(value: c.code, child: Text(c.libelle))],
            onChanged: (x) => setState(() => _categorie = x),
          ),
        const SizedBox(height: 16),
        TextField(
          controller: _montant,
          keyboardType: TextInputType.number,
          inputFormatters: _entier,
          decoration: const InputDecoration(labelText: 'Montant reçu', suffixText: 'FCFA'),
        ),
        const SizedBox(height: 16),
        _ModePaiement(modes: modes, valeur: _mode, onChange: (x) => setState(() => _mode = x)),
        const SizedBox(height: 16),
        ChampDate(libelle: 'Date', date: _date, premiere: v?.date, onChange: (d) => setState(() => _date = d)),
        const SizedBox(height: 16),
        TextField(controller: _reference, decoration: const InputDecoration(labelText: 'Référence (facultatif)')),
      ],
    );
  }
}

// ---------------------------------------------------------------------
// Dépense
// ---------------------------------------------------------------------

class FormulaireDepense extends ConsumerStatefulWidget {
  const FormulaireDepense({super.key});

  @override
  ConsumerState<FormulaireDepense> createState() => _FormulaireDepenseState();
}

class _FormulaireDepenseState extends ConsumerState<FormulaireDepense> with _Saisie {
  DateTime _date = DateTime.now();
  String _fournisseur = _aucun;
  final _fournisseurNom = TextEditingController();
  final _fournisseurTel = TextEditingController();
  final _reference = TextEditingController();
  final _lignes = [LigneDepenseSaisie()];
  bool _payee = true;
  String _mode = 'especes';

  @override
  void dispose() {
    for (final c in [_fournisseurNom, _fournisseurTel, _reference]) {
      c.dispose();
    }
    super.dispose();
  }

  void _valider() {
    final erreur = verifierDepense(_lignes);
    if (erreur != null) {
      afficherMessage(context, erreur, erreur: true);
      return;
    }
    if (_fournisseur == _nouveau && _texte(_fournisseurNom) == null) {
      afficherMessage(context, 'Indiquez le nom du nouveau fournisseur.', erreur: true);
      return;
    }
    final ferme = ref.read(sessionProvider).ferme!;
    final total = _lignes.fold<double>(0, (s, l) => s + l.montant!);
    executer(() async {
      final client = ref.read(supabaseProvider);
      String? fournisseurId = _fournisseur == _aucun ? null : _fournisseur;
      if (_fournisseur == _nouveau) {
        fournisseurId = await creerTiers(client,
            fermeId: ferme.id, nom: _texte(_fournisseurNom)!, telephone: _texte(_fournisseurTel), fournisseur: true);
      }
      await enregistrerDepense(client, operationId: operation, fermeId: ferme.id, depense: {
        'date_depense': dateIso(_date),
        'fournisseur_id': ?fournisseurId,
        'reference_facture': ?_texte(_reference),
        'statut_paiement': _payee ? 'payee' : 'a_payer',
        'mode_paiement_code': _payee ? _mode : 'autre',
        'lignes': _lignes.map((l) => l.versJson()).toList(),
      });
      return 'Dépense de ${montantTexte(total)} enregistrée${_payee ? '' : ' (à payer)'}.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final ferme = ref.watch(sessionProvider).ferme!;
    final fournisseurs = _donnees(ref.watch(tiersProvider(ferme.id))).where((t) => t.fournisseur).toList();
    final categories = _liste(ref, 'categorie_depense').where((c) => c.code != 'personnel').toList();
    final modes = _liste(ref, 'mode_paiement');
    final total = _lignes.fold<double>(0, (s, l) => s + (l.montant ?? 0));
    return FormulaireCadre(
      titre: 'Nouvelle dépense',
      enCours: enCours,
      valider: _valider,
      enfants: [
        ChampDate(libelle: 'Date', date: _date, onChange: (d) => setState(() => _date = d)),
        const SizedBox(height: 16),
        _ChoixTiers(
          libelle: 'Fournisseur',
          libelleAucun: 'Sans fournisseur',
          tiers: fournisseurs,
          valeur: _fournisseur,
          onChange: (v) => setState(() => _fournisseur = v),
          nom: _fournisseurNom,
          telephone: _fournisseurTel,
        ),
        const SizedBox(height: 16),
        for (final (i, l) in _lignes.indexed) ...[
          _LigneDepenseWidget(
            key: ObjectKey(l),
            ligne: l,
            categories: categories,
            onChange: () => setState(() {}),
            onSupprimer: _lignes.length > 1 ? () => setState(() => _lignes.removeAt(i)) : null,
          ),
          const SizedBox(height: 8),
        ],
        Row(children: [
          TextButton.icon(
            onPressed: () => setState(() => _lignes.add(LigneDepenseSaisie())),
            icon: const Icon(Icons.add),
            label: const Text('Ajouter une ligne'),
          ),
          const Spacer(),
          Text('Total : ${montantTexte(total)}', style: const TextStyle(fontWeight: FontWeight.bold)),
        ]),
        const SizedBox(height: 16),
        Defilant(child: SegmentedButton<bool>(
          segments: const [ButtonSegment(value: true, label: Text('Payée')), ButtonSegment(value: false, label: Text('À payer'))],
          selected: {_payee},
          onSelectionChanged: (s) => setState(() => _payee = s.first),
        )),
        if (_payee) ...[
          const SizedBox(height: 12),
          _ModePaiement(modes: modes, valeur: _mode, onChange: (v) => setState(() => _mode = v)),
        ],
        const SizedBox(height: 12),
        TextField(controller: _reference, decoration: const InputDecoration(labelText: 'N° de facture ou reçu (facultatif)')),
        const SizedBox(height: 8),
        Text('Aliments et médicaments à mettre en stock : passez par Stock › Achat.',
            style: TextStyle(color: Theme.of(context).colorScheme.outline)),
      ],
    );
  }
}

class _LigneDepenseWidget extends StatelessWidget {
  const _LigneDepenseWidget({super.key, required this.ligne, required this.categories, required this.onChange, this.onSupprimer});
  final LigneDepenseSaisie ligne;
  final List<ValeurListe> categories;
  final VoidCallback onChange;
  final VoidCallback? onSupprimer;

  @override
  Widget build(BuildContext context) {
    final l = ligne;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                key: ValueKey('cat-${categories.length}'),
                initialValue: categories.any((c) => c.code == l.categorie) ? l.categorie : null,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Catégorie'),
                items: [for (final c in categories) DropdownMenuItem(value: c.code, child: Text(c.libelle))],
                onChanged: (v) {
                  l.categorie = v;
                  onChange();
                },
              ),
            ),
            if (onSupprimer != null) IconButton(tooltip: tr('Retirer la ligne'), onPressed: onSupprimer, icon: const Icon(Icons.close)),
          ]),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: TextFormField(
              initialValue: l.description,
              decoration: const InputDecoration(labelText: 'Description', hintText: 'ex. Abreuvoirs, transport des sacs'),
              onChanged: (v) => l.description = v,
            ),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Row(children: [
              Expanded(
                flex: 3,
                child: TextFormField(
                  initialValue: l.montant == null ? '' : l.montant!.round().toString(),
                  keyboardType: TextInputType.number,
                  inputFormatters: _entier,
                  decoration: const InputDecoration(labelText: 'Montant', suffixText: 'FCFA'),
                  onChanged: (v) {
                    l.montant = lireMontant(v);
                    onChange();
                  },
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: TextFormField(
                  initialValue: l.quantite == null ? '' : _sansZero(l.quantite!),
                  keyboardType: _clavierDecimal,
                  inputFormatters: _decimal,
                  decoration: const InputDecoration(labelText: 'Quantité (facult.)'),
                  onChanged: (v) => l.quantite = _nombre(v),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: TextFormField(
                  initialValue: l.unite ?? '',
                  decoration: const InputDecoration(labelText: 'Unité'),
                  onChanged: (v) => l.unite = v,
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------------
// Règlement d'une dépense « à payer »
// ---------------------------------------------------------------------

class FormulaireReglement extends ConsumerStatefulWidget {
  const FormulaireReglement({super.key, required this.depense});
  final Depense depense;

  @override
  ConsumerState<FormulaireReglement> createState() => _FormulaireReglementState();
}

class _FormulaireReglementState extends ConsumerState<FormulaireReglement> with _Saisie {
  String _mode = 'especes';
  DateTime _date = DateTime.now();

  void _valider() {
    final ferme = ref.read(sessionProvider).ferme!;
    executer(() async {
      await reglerDepense(ref.read(supabaseProvider),
          operationId: operation, fermeId: ferme.id, depenseId: widget.depense.id, mode: _mode, date: _date);
      return 'Dépense de ${montantTexte(widget.depense.total)} réglée.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.depense;
    return FormulaireCadre(
      titre: 'Régler la dépense',
      libelle: 'Régler',
      enCours: enCours,
      valider: _valider,
      enfants: [
        Text('${d.fournisseur ?? 'Sans fournisseur'} · ${dateFr(d.date)} · ${montantTexte(d.total)}',
            style: Theme.of(context).textTheme.bodyLarge),
        const SizedBox(height: 16),
        _ModePaiement(modes: _liste(ref, 'mode_paiement'), valeur: _mode, onChange: (v) => setState(() => _mode = v)),
        const SizedBox(height: 16),
        ChampDate(libelle: 'Date du paiement', date: _date, premiere: d.date, onChange: (x) => setState(() => _date = x)),
      ],
    );
  }
}
