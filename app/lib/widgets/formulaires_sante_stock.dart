// Formulaires de santé (soin, investigation, action corrective) et de stock
// (ration du jour, achat, inventaire, perte, nouveau produit).
import 'package:flutter/material.dart' hide Text, InputDecoration;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/session.dart';
import '../data/depots.dart';
import '../data/elevage.dart';
import '../data/regroupement.dart';
import '../data/reproduction.dart';
import '../data/sante_stock.dart';
import 'etats.dart';
import 'formulaires_reproduction.dart';
import 'defilant.dart';
import '../i18n/i18n.dart';

Future<bool> _ouvrir(BuildContext context, Widget formulaire) async =>
    (await showDialog<bool>(context: context, builder: (_) => formulaire)) ?? false;

Future<bool> ouvrirSoin(BuildContext context, {String? sujetType, String? sujetId, Intervention? rappelDe}) =>
    _ouvrir(context, FormulaireSoin(sujetType: sujetType, sujetId: sujetId, rappelDe: rappelDe));
Future<bool> ouvrirRation(BuildContext context) => _ouvrir(context, const FormulaireRation());
Future<bool> ouvrirInventaire(BuildContext context) => _ouvrir(context, const FormulaireInventaire());
Future<bool> ouvrirPerte(BuildContext context, Produit p) => _ouvrir(context, FormulairePerte(produit: p));
Future<bool> ouvrirAchat(BuildContext context, {Produit? produit}) => _ouvrir(context, FormulaireAchat(produit: produit));
Future<bool> ouvrirNouveauProduit(BuildContext context) => _ouvrir(context, const FormulaireProduit());
Future<bool> ouvrirInvestigation(BuildContext context, {String? perimetre, String? sujetId, String? alerteId}) =>
    _ouvrir(context, FormulaireInvestigation(perimetre: perimetre, sujetId: sujetId, alerteId: alerteId));
Future<bool> ouvrirSuiviInvestigation(BuildContext context, Investigation i) =>
    _ouvrir(context, FormulaireSuiviInvestigation(investigation: i));
Future<bool> ouvrirClotureInvestigation(BuildContext context, Investigation i) =>
    _ouvrir(context, FormulaireClotureInvestigation(investigation: i));
Future<bool> ouvrirNouvelleAction(BuildContext context, Investigation i) =>
    _ouvrir(context, FormulaireAction(investigation: i));
Future<bool> ouvrirSuiviAction(BuildContext context, ActionCorrective a) =>
    _ouvrir(context, FormulaireSuiviAction(action: a));

double? _nombre(String texte) => double.tryParse(texte.trim().replaceAll(',', '.'));
String? _texte(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
List<T> _donnees<T>(AsyncValue<List<T>> v) => v.maybeWhen(data: (l) => l, orElse: () => <T>[]);

final _decimal = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))];
const _clavierDecimal = TextInputType.numberWithOptions(decimal: true);

/// Exécute une saisie : sablier, message, fermeture, rafraîchissement.
mixin _Saisie<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  final operation = nouvelleOperation();
  bool enCours = false;

  Future<void> executer(Future<String> Function() action) async {
    setState(() => enCours = true);
    try {
      final message = await action();
      final ferme = ref.read(sessionProvider).ferme!;
      await rafraichirSanteStock(ref, ferme.id);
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

/// Date facultative ou dans le futur (rappel, échéance, péremption).
class _ChampDateLibre extends StatelessWidget {
  const _ChampDateLibre({
    required this.libelle,
    required this.date,
    required this.onChange,
    required this.premiere,
    required this.derniere,
    this.effacable = false,
    this.aide,
  });

  final String libelle;
  final DateTime? date;
  final ValueChanged<DateTime?> onChange;
  final DateTime premiere;
  final DateTime derniere;
  final bool effacable;
  final String? aide;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: () async {
          final initiale = date ?? (premiere.isAfter(DateTime.now()) ? premiere : DateTime.now());
          final d = await showDatePicker(context: context, initialDate: initiale, firstDate: premiere, lastDate: derniere);
          if (d != null) onChange(d);
        },
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: libelle,
            helperText: aide,
            prefixIcon: const Icon(Icons.event),
            suffixIcon: effacable && date != null
                ? IconButton(tooltip: tr('Effacer'), icon: const Icon(Icons.close), onPressed: () => onChange(null))
                : null,
          ),
          child: Text(date == null ? '—' : dateFr(date)),
        ),
      );
}

/// Choix d'une personne du personnel (intervenant, responsable).
class _ChoixPersonne extends StatelessWidget {
  const _ChoixPersonne({required this.libelle, required this.personnes, required this.valeur, required this.onChange});

  final String libelle;
  final List<Intervenant> personnes;
  final String? valeur;
  final ValueChanged<String?> onChange;

  @override
  Widget build(BuildContext context) {
    if (personnes.isEmpty) {
      return InputDecorator(
        decoration: InputDecoration(labelText: libelle, errorText: 'Aucune fiche du personnel : ajoutez le personnel (rubrique Personnel).'),
        child: const Text('—'),
      );
    }
    return DropdownButtonFormField<String>(
      initialValue: valeur,
      isExpanded: true,
      decoration: InputDecoration(labelText: libelle),
      items: [
        for (final p in personnes) DropdownMenuItem(value: p.id, child: Text(p.moi ? '${p.nom} (moi)' : p.nom)),
      ],
      onChanged: onChange,
    );
  }
}

/// Personne retenue par défaut : soi-même si le compte est relié au personnel.
String? _parDefaut(List<Intervenant> l) => l.where((p) => p.moi).firstOrNull?.id;

// ---------------------------------------------------------------------
// Soin (traitement, vaccin, vitamine…)
// ---------------------------------------------------------------------

class FormulaireSoin extends ConsumerStatefulWidget {
  const FormulaireSoin({super.key, this.sujetType, this.sujetId, this.rappelDe});
  final String? sujetType; // lot, portee, animal, batiment ; null = aucun
  final String? sujetId;

  /// Soin dont celui-ci est le rappel (sujet et produit repris).
  final Intervention? rappelDe;

  @override
  ConsumerState<FormulaireSoin> createState() => _FormulaireSoinState();
}

class _FormulaireSoinState extends ConsumerState<FormulaireSoin> with _Saisie {
  late String _sujetType = widget.rappelDe?.sujetType ?? widget.sujetType ?? 'lot';
  late String? _sujetId = widget.rappelDe?.sujetId ?? widget.sujetId;
  late String? _type = widget.rappelDe?.typeCode;
  late String? _produit = widget.rappelDe?.produitId;
  String? _lotFabrication; // null = automatique (péremption la plus proche)
  String? _intervenant;
  bool _intervenantChoisi = false;
  late bool _nbAuto = widget.rappelDe == null; // nombre pré-rempli une fois avec l'effectif du sujet
  DateTime _date = DateTime.now();
  DateTime? _rappel;
  late final _nb = TextEditingController(text: widget.rappelDe == null ? '' : '${widget.rappelDe!.nbSujets}');
  late final _quantite = TextEditingController(
      text: widget.rappelDe?.quantiteProduit == null ? '' : nombreTexte(widget.rappelDe!.quantiteProduit!));
  late final _dose = TextEditingController(text: widget.rappelDe?.dose ?? '');
  final _symptomes = TextEditingController();
  final _diagnostic = TextEditingController();

  @override
  void dispose() {
    for (final c in [_nb, _quantite, _dose, _symptomes, _diagnostic]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Effectif du sujet choisi (pré-remplit le nombre de sujets).
  int? _effectif(List<LotVue> lots, List<PorteeVue> portees) => switch (_sujetType) {
        'lot' => lots.where((l) => l.id == _sujetId).firstOrNull?.effectif,
        'portee' => portees.where((p) => p.id == _sujetId).firstOrNull?.effectif,
        'animal' => 1,
        _ => null,
      };

  void _valider(List<Produit> produits) {
    if (_type == null) {
      afficherMessage(context, 'Choisissez le type de soin.', erreur: true);
      return;
    }
    if (_sujetType != 'aucun' && _sujetId == null) {
      afficherMessage(context, 'Choisissez le sujet soigné (ou « Aucun »).', erreur: true);
      return;
    }
    final nb = int.tryParse(_nb.text) ?? (_sujetType == 'animal' ? 1 : 0);
    if (nb <= 0) {
      afficherMessage(context, 'Indiquez le nombre de lapins soignés.', erreur: true);
      return;
    }
    final produit = produits.where((p) => p.id == _produit).firstOrNull;
    final quantite = _nombre(_quantite.text);
    if (produit != null && (quantite == null || quantite <= 0)) {
      afficherMessage(context, 'Indiquez la quantité de produit utilisée (en ${uniteTexte(produit.uniteStock, 2)}).', erreur: true);
      return;
    }
    final ferme = ref.read(sessionProvider).ferme!;
    final soin = <String, dynamic>{
      'date_intervention': dateIso(_date),
      'type_code': _type,
      'nb_sujets': nb,
      if (_sujetType != 'aucun') '${_sujetType}_id': _sujetId,
      if (produit != null) 'produit_id': produit.id,
      if (produit != null) 'quantite_produit': quantite,
      if (produit != null && _lotFabrication != null) 'lot_fabrication_id': _lotFabrication,
      'dose': ?_texte(_dose),
      'symptomes': ?_texte(_symptomes),
      'diagnostic': ?_texte(_diagnostic),
      if (_rappel != null) 'date_rappel': dateIso(_rappel!),
      'intervenant_id': ?_intervenant,
      if (widget.rappelDe != null) 'rappel_de': widget.rappelDe!.id,
    };
    executer(() async {
      final res = await enregistrerSoin(ref.read(supabaseProvider), operationId: operation, fermeId: ferme.id, soin: soin);
      final fin = dateOuNull(res['fin_delai_attente']);
      return fin == null ? 'Soin enregistré.' : 'Soin enregistré : vente interdite jusqu\'au ${dateFr(fin)}.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final ferme = ref.watch(sessionProvider).ferme!;
    final types = ref.watch(listesProvider).maybeWhen(data: (m) => m['type_intervention'] ?? const <ValeurListe>[], orElse: () => const <ValeurListe>[]);
    final lots = _donnees(ref.watch(lotsProvider(ferme.id))).where((l) => l.actif).toList();
    final portees = _donnees(ref.watch(porteesProvider(ferme.id))).where((p) => p.statut == 'allaitement' && p.effectif > 0).toList();
    final animaux = _donnees(ref.watch(animauxProvider(ferme.id)));
    final batiments = _donnees(ref.watch(batimentsProvider(ferme.id)));
    final produits = _donnees(ref.watch(produitsProvider(ferme.id))).where((p) => p.actif && !p.estAliment).toList();
    final lotsFab = _donnees(ref.watch(lotsFabricationProvider(ferme.id)));
    final personnes = _donnees(ref.watch(intervenantsProvider(ferme.id)));
    if (!_intervenantChoisi && personnes.isNotEmpty) {
      _intervenant = _parDefaut(personnes);
      _intervenantChoisi = true;
    }
    if (_nbAuto) {
      final e = _effectif(lots, portees);
      if (e != null) {
        _nb.text = '$e';
        _nbAuto = false;
      }
    }
    final produit = produits.where((p) => p.id == _produit).firstOrNull;
    final lotsProduit = lotsFab.where((l) => l.produitId == _produit && l.quantite > 0).toList();
    final codeMere = {for (final a in animaux) a.id: a.code};

    final sujets = <DropdownMenuItem<String>>[
      if (_sujetType == 'lot')
        for (final l in lots) DropdownMenuItem(value: l.id, child: Text('Lot ${l.code} (${l.effectif})')),
      if (_sujetType == 'portee')
        for (final p in portees)
          DropdownMenuItem(value: p.id, child: Text('${p.code} · mère ${codeMere[p.mereId] ?? '?'} (${p.effectif})')),
      if (_sujetType == 'animal')
        for (final a in animaux) DropdownMenuItem(value: a.id, child: Text('${a.code} (${a.sexe == 'F' ? 'femelle' : 'mâle'})')),
      if (_sujetType == 'batiment')
        for (final b in batiments) DropdownMenuItem(value: b.id, child: Text(b.nom)),
    ];

    return FormulaireCadre(
      titre: widget.rappelDe == null ? 'Nouveau soin' : 'Rappel de soin',
      enCours: enCours,
      valider: () => _valider(produits),
      enfants: [
        ChampDate(libelle: 'Date du soin', date: _date, onChange: (d) => setState(() => _date = d)),
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          key: ValueKey('types-${types.length}'),
          initialValue: types.any((t) => t.code == _type) ? _type : null,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Type de soin'),
          items: [for (final t in types) DropdownMenuItem(value: t.code, child: Text(t.libelle))],
          onChanged: (v) => setState(() => _type = v),
        ),
        const SizedBox(height: 16),
        Defilant(child: SegmentedButton<String>(
          showSelectedIcon: false,
          segments: [
            const ButtonSegment(value: 'lot', label: Text('Lot')),
            const ButtonSegment(value: 'portee', label: Text('Portée')),
            const ButtonSegment(value: 'animal', label: Text('Animal')),
            if (batiments.isNotEmpty) const ButtonSegment(value: 'batiment', label: Text('Bâtiment')),
            const ButtonSegment(value: 'aucun', label: Text('Aucun')),
          ],
          selected: {_sujetType},
          onSelectionChanged: widget.rappelDe != null
              ? null
              : (s) => setState(() {
                    _sujetType = s.first;
                    _sujetId = null;
                    _nb.text = s.first == 'animal' ? '1' : '';
                  }),
        )),
        if (_sujetType != 'aucun') ...[
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            key: ValueKey('sujet-$_sujetType'),
            initialValue: sujets.any((i) => i.value == _sujetId) ? _sujetId : null,
            isExpanded: true,
            decoration: InputDecoration(labelText: libellesPerimetres[_sujetType] ?? 'Animal'),
            items: sujets,
            onChanged: widget.rappelDe != null
                ? null
                : (v) => setState(() {
                      _sujetId = v;
                      final e = _effectif(lots, portees);
                      _nb.text = e == null ? '' : '$e';
                    }),
          ),
        ],
        const SizedBox(height: 16),
        ChampNombre(controleur: _nb, libelle: 'Nombre de lapins soignés'),
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          // Liste chargée en différé : la valeur n'est retenue que si le produit y figure
          key: ValueKey('produits-${produits.length}'),
          initialValue: produit?.id,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Produit utilisé'),
          hint: const Text('Aucun produit'),
          items: [
            const DropdownMenuItem<String>(value: null, child: Text('Aucun produit')),
            for (final p in produits)
              DropdownMenuItem(value: p.id, child: Text('${p.nom} · ${quantiteTexte(p.quantite, p.uniteStock)} en stock')),
          ],
          onChanged: (v) => setState(() {
            _produit = v;
            _lotFabrication = null;
          }),
        ),
        if (produit != null) ...[
          const SizedBox(height: 16),
          TextField(
            controller: _quantite,
            keyboardType: _clavierDecimal,
            inputFormatters: _decimal,
            decoration: InputDecoration(labelText: 'Quantité utilisée', suffixText: uniteTexte(produit.uniteStock, 2)),
          ),
          if (produit.suiviPeremption && lotsProduit.isNotEmpty) ...[
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              initialValue: _lotFabrication,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Lot du produit'),
              hint: const Text('Automatique (péremption la plus proche)'),
              items: [
                const DropdownMenuItem<String>(value: null, child: Text('Automatique (péremption la plus proche)')),
                for (final l in lotsProduit)
                  DropdownMenuItem(
                      value: l.id,
                      child: Text('${l.numero} · ${quantiteTexte(l.quantite, produit.uniteStock)}'
                          '${l.peremption == null ? '' : ' · périme le ${dateFr(l.peremption)}'}')),
              ],
              onChanged: (v) => setState(() => _lotFabrication = v),
            ),
          ],
          if (produit.delaiAttenteJours != null && produit.delaiAttenteJours! > 0)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Délai d\'attente : ${produit.delaiAttenteJours} jours, vente pour la consommation interdite '
                'jusqu\'au ${dateFr(_date.add(Duration(days: produit.delaiAttenteJours!)))}.',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          const SizedBox(height: 16),
          TextField(controller: _dose, decoration: const InputDecoration(labelText: 'Dose et durée', hintText: 'ex. 1 ml/L d\'eau pendant 5 jours')),
        ],
        const SizedBox(height: 16),
        TextField(controller: _symptomes, maxLines: 2, decoration: const InputDecoration(labelText: 'Symptômes observés (facultatif)')),
        const SizedBox(height: 16),
        TextField(controller: _diagnostic, decoration: const InputDecoration(labelText: 'Diagnostic (facultatif)')),
        const SizedBox(height: 16),
        _ChampDateLibre(
          libelle: 'Rappel prévu le (facultatif)',
          date: _rappel,
          effacable: true,
          premiere: _date,
          derniere: DateTime.now().add(const Duration(days: 365)),
          aide: 'Une tâche de rappel sera créée',
          onChange: (d) => setState(() => _rappel = d),
        ),
        const SizedBox(height: 16),
        _ChoixPersonne(
          libelle: 'Soin réalisé par',
          personnes: personnes,
          valeur: _intervenant,
          onChange: (v) => setState(() => _intervenant = v),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------
// Ration du jour (aliments)
// ---------------------------------------------------------------------

class FormulaireRation extends ConsumerStatefulWidget {
  const FormulaireRation({super.key});

  @override
  ConsumerState<FormulaireRation> createState() => _FormulaireRationState();
}

class _FormulaireRationState extends ConsumerState<FormulaireRation> with _Saisie {
  DateTime _date = DateTime.now();
  String _moment = DateTime.now().hour < 12 ? 'matin' : 'soir';
  String _cible = 'reproducteurs';
  String? _lot;
  final _quantites = <String, TextEditingController>{};
  final _unites = <String, String>{};

  @override
  void dispose() {
    for (final c in _quantites.values) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _champ(String id) => _quantites.putIfAbsent(id, TextEditingController.new);

  void _valider(List<Produit> aliments) {
    if (_cible == 'lot' && _lot == null) {
      afficherMessage(context, 'Choisissez le lot nourri.', erreur: true);
      return;
    }
    final lignes = <Map<String, dynamic>>[];
    for (final p in aliments) {
      final q = _nombre(_champ(p.id).text);
      if (q == null || q == 0) continue;
      if (q < 0) {
        afficherMessage(context, 'Quantité invalide pour ${p.nom}.', erreur: true);
        return;
      }
      lignes.add({'produit_id': p.id, 'quantite': q, 'unite': _unites[p.id] ?? p.uniteStock});
    }
    if (lignes.isEmpty) {
      afficherMessage(context, 'Indiquez la quantité distribuée d\'au moins un aliment.', erreur: true);
      return;
    }
    final ferme = ref.read(sessionProvider).ferme!;
    executer(() async {
      await mouvementStock(ref.read(supabaseProvider), operationId: operation, fermeId: ferme.id, mode: 'ration', donnees: {
        'date': dateIso(_date),
        'moment': _moment,
        'cible': _cible,
        if (_cible == 'lot') 'lot_id': _lot,
        'lignes': lignes,
      });
      return 'Aliments servis (${libellesMoments[_moment]!.toLowerCase()}) enregistrés.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final ferme = ref.watch(sessionProvider).ferme!;
    final aliments = _donnees(ref.watch(produitsProvider(ferme.id))).where((p) => p.actif && p.estAliment).toList();
    final lots = _donnees(ref.watch(lotsProvider(ferme.id))).where((l) => l.actif).toList();
    return FormulaireCadre(
      titre: 'Aliments servis',
      enCours: enCours,
      valider: () => _valider(aliments),
      enfants: [
        ChampDate(libelle: 'Date', date: _date, onChange: (d) => setState(() => _date = d)),
        const SizedBox(height: 16),
        Defilant(child: SegmentedButton<String>(
          segments: [for (final e in libellesMoments.entries) ButtonSegment(value: e.key, label: Text(e.value))],
          selected: {_moment},
          onSelectionChanged: (s) => setState(() => _moment = s.first),
        )),
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          initialValue: _cible,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Animaux nourris'),
          items: [
            for (final c in ['reproducteurs', 'maternite', 'engraissement', 'lot'])
              DropdownMenuItem(value: c, child: Text(libellesCibles[c]!)),
          ],
          onChanged: (v) => setState(() => _cible = v ?? 'reproducteurs'),
        ),
        if (_cible == 'lot') ...[
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            initialValue: _lot,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Lot'),
            items: [for (final l in lots) DropdownMenuItem(value: l.id, child: Text('Lot ${l.code} (${l.effectif})'))],
            onChanged: (v) => setState(() => _lot = v),
          ),
        ],
        const SizedBox(height: 20),
        if (aliments.isEmpty) const Text('Aucun aliment enregistré dans les produits de la ferme.'),
        for (final p in aliments) ...[
          Row(children: [
            Expanded(
              child: TextField(
                controller: _champ(p.id),
                keyboardType: _clavierDecimal,
                inputFormatters: _decimal,
                decoration: InputDecoration(labelText: p.nom, helperText: 'En stock : ${stockTexte(p)}'),
              ),
            ),
            if (p.uniteAchat != null) ...[
              const SizedBox(width: 12),
              Defilant(child: SegmentedButton<String>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(value: p.uniteStock, label: Text(p.uniteStock)),
                  ButtonSegment(value: p.uniteAchat!, label: Text(p.uniteAchat!)),
                ],
                selected: {_unites[p.id] ?? p.uniteStock},
                onSelectionChanged: (s) => setState(() => _unites[p.id] = s.first),
              )),
            ],
          ]),
          const SizedBox(height: 12),
        ],
      ],
    );
  }
}

// ---------------------------------------------------------------------
// Inventaire (comptage physique)
// ---------------------------------------------------------------------

/// Ligne d'inventaire : un produit, ou un lot de fabrication d'un produit suivi en péremption.
class _LigneInventaire {
  _LigneInventaire(this.produit, this.theorique, {this.lot});
  final Produit produit;
  final LotFabrication? lot;
  final double theorique;
  final controleur = TextEditingController();
}

class FormulaireInventaire extends ConsumerStatefulWidget {
  const FormulaireInventaire({super.key});

  @override
  ConsumerState<FormulaireInventaire> createState() => _FormulaireInventaireState();
}

class _FormulaireInventaireState extends ConsumerState<FormulaireInventaire> with _Saisie {
  DateTime _date = DateTime.now();
  final _motif = TextEditingController();
  List<_LigneInventaire>? _lignes;

  @override
  void dispose() {
    _motif.dispose();
    for (final l in _lignes ?? const <_LigneInventaire>[]) {
      l.controleur.dispose();
    }
    super.dispose();
  }

  void _valider() {
    final saisies = <Map<String, dynamic>>[];
    for (final l in _lignes ?? const <_LigneInventaire>[]) {
      if (l.controleur.text.trim().isEmpty) continue;
      final q = _nombre(l.controleur.text);
      if (q == null || q < 0) {
        afficherMessage(context, 'Quantité comptée invalide pour ${l.produit.nom}.', erreur: true);
        return;
      }
      saisies.add({'produit_id': l.produit.id, 'quantite_comptee': q, if (l.lot != null) 'lot_fabrication_id': l.lot!.id});
    }
    if (saisies.isEmpty) {
      afficherMessage(context, 'Saisissez au moins une quantité comptée.', erreur: true);
      return;
    }
    final ferme = ref.read(sessionProvider).ferme!;
    executer(() async {
      final res = await mouvementStock(ref.read(supabaseProvider), operationId: operation, fermeId: ferme.id, mode: 'inventaire',
          donnees: {'date': dateIso(_date), 'motif': ?_texte(_motif), 'lignes': saisies});
      final ecarts = (res['mouvements'] as List?)?.length ?? 0;
      return ecarts == 0
          ? 'Inventaire enregistré : aucun écart.'
          : 'Inventaire enregistré : $ecarts écart(s) corrigé(s) dans le stock.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final ferme = ref.watch(sessionProvider).ferme!;
    final produits = ref.watch(produitsProvider(ferme.id));
    final lotsFab = ref.watch(lotsFabricationProvider(ferme.id));
    return FormulaireCadre(
      titre: 'Inventaire du stock',
      enCours: enCours,
      valider: _valider,
      enfants: switch ((produits, lotsFab)) {
        (AsyncData(value: final ps), AsyncData(value: final lfs)) => () {
            _lignes ??= [
              for (final p in trierProduits(ps.where((p) => p.actif && p.stockable)))
                if (p.suiviPeremption && lfs.any((l) => l.produitId == p.id && l.quantite > 0))
                  for (final l in lfs.where((l) => l.produitId == p.id && l.quantite > 0)) _LigneInventaire(p, l.quantite, lot: l)
                else
                  _LigneInventaire(p, p.quantite),
            ];
            return <Widget>[
              Text('Comptez ce qui est réellement au magasin. Laissez vide ce qui n\'a pas été compté.',
                  style: TextStyle(color: Theme.of(context).colorScheme.outline)),
              const SizedBox(height: 16),
              ChampDate(libelle: 'Date du comptage', date: _date, onChange: (d) => setState(() => _date = d)),
              const SizedBox(height: 16),
              for (final l in _lignes!) ...[
                TextField(
                  controller: l.controleur,
                  keyboardType: _clavierDecimal,
                  inputFormatters: _decimal,
                  decoration: InputDecoration(
                    labelText: l.lot == null ? l.produit.nom : '${l.produit.nom} · lot ${l.lot!.numero}',
                    helperText: 'Attendu : ${quantiteTexte(l.theorique, l.produit.uniteStock)}',
                    suffixText: uniteTexte(l.produit.uniteStock, 2),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              TextField(controller: _motif, decoration: const InputDecoration(labelText: 'Commentaire (facultatif)')),
            ];
          }(),
        (AsyncError(:final error), _) || (_, AsyncError(:final error)) => [Text(messageLisible(error))],
        _ => [const Center(child: CircularProgressIndicator())],
      },
    );
  }
}

// ---------------------------------------------------------------------
// Perte (sac abîmé, produit périmé…)
// ---------------------------------------------------------------------

class FormulairePerte extends ConsumerStatefulWidget {
  const FormulairePerte({super.key, required this.produit});
  final Produit produit;

  @override
  ConsumerState<FormulairePerte> createState() => _FormulairePerteState();
}

class _FormulairePerteState extends ConsumerState<FormulairePerte> with _Saisie {
  final _quantite = TextEditingController();
  final _motif = TextEditingController();
  String? _lot;
  DateTime _date = DateTime.now();

  @override
  void dispose() {
    _quantite.dispose();
    _motif.dispose();
    super.dispose();
  }

  void _valider() {
    final q = _nombre(_quantite.text);
    if (q == null || q <= 0 || _texte(_motif) == null) {
      afficherMessage(context, 'Indiquez la quantité perdue et le motif.', erreur: true);
      return;
    }
    final ferme = ref.read(sessionProvider).ferme!;
    final p = widget.produit;
    executer(() async {
      await mouvementStock(ref.read(supabaseProvider), operationId: operation, fermeId: ferme.id, mode: 'perte', donnees: {
        'date': dateIso(_date),
        'produit_id': p.id,
        'quantite': q,
        'lot_fabrication_id': ?_lot,
        'motif': _texte(_motif),
      });
      return 'Perte de ${quantiteTexte(q, p.uniteStock)} de ${p.nom} enregistrée.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final ferme = ref.watch(sessionProvider).ferme!;
    final p = widget.produit;
    final lots = _donnees(ref.watch(lotsFabricationProvider(ferme.id))).where((l) => l.produitId == p.id && l.quantite > 0).toList();
    return FormulaireCadre(
      titre: 'Perte · ${p.nom}',
      enCours: enCours,
      valider: _valider,
      enfants: [
        Text('En stock : ${stockTexte(p)}', style: TextStyle(color: Theme.of(context).colorScheme.outline)),
        const SizedBox(height: 16),
        ChampDate(libelle: 'Date', date: _date, onChange: (d) => setState(() => _date = d)),
        const SizedBox(height: 16),
        TextField(
          controller: _quantite,
          keyboardType: _clavierDecimal,
          inputFormatters: _decimal,
          decoration: InputDecoration(labelText: 'Quantité perdue', suffixText: uniteTexte(p.uniteStock, 2)),
        ),
        if (p.suiviPeremption && lots.isNotEmpty) ...[
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            initialValue: _lot,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Lot du produit'),
            hint: const Text('Automatique'),
            items: [
              const DropdownMenuItem<String>(value: null, child: Text('Automatique')),
              for (final l in lots)
                DropdownMenuItem(
                    value: l.id,
                    child: Text('${l.numero} · ${quantiteTexte(l.quantite, p.uniteStock)}'
                        '${l.peremption == null ? '' : ' · périme le ${dateFr(l.peremption)}'}')),
            ],
            onChanged: (v) => setState(() => _lot = v),
          ),
        ],
        const SizedBox(height: 16),
        TextField(controller: _motif, decoration: const InputDecoration(labelText: 'Motif', hintText: 'ex. sac mouillé, produit périmé')),
      ],
    );
  }
}

// ---------------------------------------------------------------------
// Achat (dépense + entrée en stock)
// ---------------------------------------------------------------------

class FormulaireAchat extends ConsumerStatefulWidget {
  const FormulaireAchat({super.key, this.produit});
  final Produit? produit;

  @override
  ConsumerState<FormulaireAchat> createState() => _FormulaireAchatState();
}

class _FormulaireAchatState extends ConsumerState<FormulaireAchat> with _Saisie {
  late String? _produit = widget.produit?.id;
  String? _unite;
  final _quantite = TextEditingController();
  final _montant = TextEditingController();
  final _numeroLot = TextEditingController();
  final _reference = TextEditingController();
  DateTime _date = DateTime.now();
  DateTime? _peremption;

  @override
  void dispose() {
    for (final c in [_quantite, _montant, _numeroLot, _reference]) {
      c.dispose();
    }
    super.dispose();
  }

  void _valider(List<Produit> produits) {
    final p = produits.where((x) => x.id == _produit).firstOrNull;
    final q = _nombre(_quantite.text);
    final montant = double.tryParse(_montant.text.replaceAll(RegExp(r'[\s.]'), ''));
    if (p == null || q == null || q <= 0 || montant == null || montant <= 0) {
      afficherMessage(context, 'Choisissez le produit, la quantité et le montant payé.', erreur: true);
      return;
    }
    if (p.suiviPeremption && (_texte(_numeroLot) == null || _peremption == null)) {
      afficherMessage(context, 'Indiquez le numéro de lot et la date de péremption (inscrits sur l\'emballage).', erreur: true);
      return;
    }
    final unite = _unite ?? p.uniteAchat ?? p.uniteStock;
    final ferme = ref.read(sessionProvider).ferme!;
    executer(() async {
      await enregistrerAchat(ref.read(supabaseProvider),
          operationId: operation, fermeId: ferme.id, produit: p, date: _date, quantite: q, unite: unite,
          montant: montant, numeroLot: _texte(_numeroLot), peremption: _peremption, reference: _texte(_reference));
      return 'Achat enregistré : ${quantiteTexte(enUniteStock(p, q, unite), p.uniteStock)} de ${p.nom} entrés en stock.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final ferme = ref.watch(sessionProvider).ferme!;
    final produits = _donnees(ref.watch(produitsProvider(ferme.id))).where((p) => p.actif && p.stockable).toList();
    final p = produits.where((x) => x.id == _produit).firstOrNull;
    final unite = _unite ?? p?.uniteAchat ?? p?.uniteStock;
    return FormulaireCadre(
      titre: 'Achat',
      enCours: enCours,
      valider: () => _valider(produits),
      enfants: [
        DropdownButtonFormField<String>(
          key: ValueKey('produits-${produits.length}'),
          initialValue: p?.id,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Produit'),
          items: [for (final x in produits) DropdownMenuItem(value: x.id, child: Text(x.nom))],
          onChanged: (v) => setState(() {
            _produit = v;
            _unite = null;
          }),
        ),
        if (p != null) ...[
          const SizedBox(height: 16),
          Row(children: [
            Expanded(
              child: TextField(
                controller: _quantite,
                keyboardType: _clavierDecimal,
                inputFormatters: _decimal,
                decoration: const InputDecoration(labelText: 'Quantité achetée'),
              ),
            ),
            const SizedBox(width: 12),
            if (p.uniteAchat != null)
              Defilant(child: SegmentedButton<String>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(value: p.uniteAchat!, label: Text(p.uniteAchat!)),
                  ButtonSegment(value: p.uniteStock, label: Text(p.uniteStock)),
                ],
                selected: {unite!},
                onSelectionChanged: (s) => setState(() => _unite = s.first),
              ))
            else
              Text(uniteTexte(p.uniteStock, 2)),
          ]),
          if (p.uniteAchat != null && p.facteurAchat != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('1 ${p.uniteAchat} = ${quantiteTexte(p.facteurAchat!, p.uniteStock)}',
                  style: TextStyle(color: Theme.of(context).colorScheme.outline)),
            ),
          const SizedBox(height: 16),
          TextField(
            controller: _montant,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: const InputDecoration(labelText: 'Montant payé', suffixText: 'FCFA'),
          ),
          if (p.suiviPeremption) ...[
            const SizedBox(height: 16),
            TextField(controller: _numeroLot, decoration: const InputDecoration(labelText: 'Numéro de lot (sur l\'emballage)')),
            const SizedBox(height: 16),
            _ChampDateLibre(
              libelle: 'Date de péremption',
              date: _peremption,
              premiere: DateTime.now().subtract(const Duration(days: 30)),
              derniere: DateTime.now().add(const Duration(days: 365 * 5)),
              onChange: (d) => setState(() => _peremption = d),
            ),
          ],
          const SizedBox(height: 16),
          ChampDate(libelle: 'Date de l\'achat', date: _date, onChange: (d) => setState(() => _date = d)),
          const SizedBox(height: 16),
          TextField(controller: _reference, decoration: const InputDecoration(labelText: 'N° de facture ou reçu (facultatif)')),
          const SizedBox(height: 8),
          Text('L\'achat est aussi enregistré dans les dépenses.', style: TextStyle(color: Theme.of(context).colorScheme.outline)),
        ],
      ],
    );
  }
}

// ---------------------------------------------------------------------
// Nouveau produit
// ---------------------------------------------------------------------

class FormulaireProduit extends ConsumerStatefulWidget {
  const FormulaireProduit({super.key});

  @override
  ConsumerState<FormulaireProduit> createState() => _FormulaireProduitState();
}

class _FormulaireProduitState extends ConsumerState<FormulaireProduit> with _Saisie {
  final _nom = TextEditingController();
  final _uniteAchat = TextEditingController();
  final _facteur = TextEditingController();
  final _seuil = TextEditingController(text: '0');
  final _delai = TextEditingController();
  String _categorie = 'medicament';
  String _uniteStock = 'ml';
  String? _destination;
  bool _peremption = true;

  static const _unites = {
    'kg': 'kilogramme (kg)', 'g': 'gramme (g)', 'L': 'litre (L)', 'ml': 'millilitre (ml)',
    'dose': 'dose', 'comprime': 'comprimé', 'sachet': 'sachet', 'piece': 'pièce',
  };

  @override
  void dispose() {
    for (final c in [_nom, _uniteAchat, _facteur, _seuil, _delai]) {
      c.dispose();
    }
    super.dispose();
  }

  void _valider() {
    final nom = _texte(_nom);
    final uniteAchat = _texte(_uniteAchat);
    final facteur = _nombre(_facteur.text);
    final seuil = _nombre(_seuil.text) ?? 0;
    final delai = int.tryParse(_delai.text.trim());
    if (nom == null) {
      afficherMessage(context, 'Indiquez le nom du produit.', erreur: true);
      return;
    }
    if ((uniteAchat == null) != (facteur == null) || (facteur != null && facteur <= 0)) {
      afficherMessage(context, 'Indiquez à la fois l\'unité d\'achat et son contenu (ex. sac = 25 kg), ou aucun des deux.', erreur: true);
      return;
    }
    final ferme = ref.read(sessionProvider).ferme!;
    final sanitaire = const {'medicament', 'vaccin', 'vitamine', 'desinfectant'}.contains(_categorie);
    executer(() async {
      await creerProduit(ref.read(supabaseProvider), fermeId: ferme.id, produit: {
        'nom': nom,
        'categorie': _categorie,
        'unite_stock': _uniteStock,
        'unite_achat': uniteAchat,
        'facteur_achat': facteur,
        'seuil_min': seuil,
        'suivi_peremption': _peremption,
        'delai_attente_jours': sanitaire ? delai : null,
        'destination': _categorie == 'aliment' ? _destination : null,
      });
      return 'Produit « $nom » ajouté. Enregistrez un achat pour le mettre en stock.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final sanitaire = const {'medicament', 'vaccin', 'vitamine', 'desinfectant'}.contains(_categorie);
    return FormulaireCadre(
      titre: 'Nouveau produit',
      enCours: enCours,
      valider: _valider,
      enfants: [
        TextField(controller: _nom, decoration: const InputDecoration(labelText: 'Nom', hintText: 'ex. Oxytétracycline 20 %')),
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          initialValue: _categorie,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Catégorie'),
          items: [for (final e in libellesCategories.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
          onChanged: (v) => setState(() {
            _categorie = v ?? 'medicament';
            _peremption = const {'medicament', 'vaccin', 'vitamine'}.contains(_categorie);
            if (_categorie == 'aliment') _uniteStock = 'kg';
            if (_categorie == 'vaccin') _uniteStock = 'dose';
          }),
        ),
        if (_categorie == 'aliment') ...[
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            initialValue: _destination,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Pour'),
            items: const [
              DropdownMenuItem(value: 'reproducteurs', child: Text('Reproducteurs')),
              DropdownMenuItem(value: 'maternite', child: Text('Maternité')),
              DropdownMenuItem(value: 'engraissement', child: Text('Engraissement')),
              DropdownMenuItem(value: 'tous', child: Text('Tous')),
            ],
            onChanged: (v) => setState(() => _destination = v),
          ),
        ],
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          key: ValueKey('unite-$_uniteStock'),
          initialValue: _uniteStock,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Unité de stock (unité utilisée pour les sorties)'),
          items: [for (final e in _unites.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
          onChanged: (v) => setState(() => _uniteStock = v ?? 'piece'),
        ),
        const SizedBox(height: 16),
        Row(children: [
          Expanded(child: TextField(controller: _uniteAchat, decoration: const InputDecoration(labelText: 'Unité d\'achat', hintText: 'ex. sac, flacon'))),
          const SizedBox(width: 12),
          Expanded(
            child: TextField(
              controller: _facteur,
              keyboardType: _clavierDecimal,
              inputFormatters: _decimal,
              decoration: InputDecoration(labelText: 'Contenu', suffixText: _uniteStock),
            ),
          ),
        ]),
        const SizedBox(height: 16),
        TextField(
          controller: _seuil,
          keyboardType: _clavierDecimal,
          inputFormatters: _decimal,
          decoration: InputDecoration(labelText: 'Seuil d\'alerte (stock minimum)', suffixText: _uniteStock),
        ),
        if (sanitaire) ...[
          const SizedBox(height: 16),
          TextField(
            controller: _delai,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: const InputDecoration(
                labelText: 'Délai d\'attente avant vente (jours)', helperText: 'Indiqué sur la notice ; vide si aucun'),
          ),
        ],
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Suivre les lots et la péremption'),
          value: _peremption,
          onChanged: (v) => setState(() => _peremption = v),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------
// Investigation de mortalité
// ---------------------------------------------------------------------

class FormulaireInvestigation extends ConsumerStatefulWidget {
  const FormulaireInvestigation({super.key, this.perimetre, this.sujetId, this.alerteId});
  final String? perimetre;
  final String? sujetId;
  final String? alerteId;

  @override
  ConsumerState<FormulaireInvestigation> createState() => _FormulaireInvestigationState();
}

class _FormulaireInvestigationState extends ConsumerState<FormulaireInvestigation> with _Saisie {
  late String _perimetre = widget.perimetre ?? 'lot';
  late String? _sujet = widget.sujetId;
  String? _responsable;
  bool _responsableChoisi = false;
  DateTime _date = DateTime.now();
  final _hypotheses = TextEditingController();
  final _examens = TextEditingController();

  @override
  void dispose() {
    _hypotheses.dispose();
    _examens.dispose();
    super.dispose();
  }

  void _valider() {
    if (_perimetre != 'ferme' && _sujet == null) {
      afficherMessage(context, 'Choisissez le sujet de l\'investigation.', erreur: true);
      return;
    }
    final ferme = ref.read(sessionProvider).ferme!;
    executer(() async {
      final res = await ouvrirInvestigationRpc(ref.read(supabaseProvider), operationId: operation, fermeId: ferme.id, donnees: {
        'perimetre': _perimetre,
        if (_perimetre != 'ferme') '${_perimetre}_id': _sujet,
        'ouverte_le': dateIso(_date),
        'alerte_id': ?widget.alerteId,
        'hypotheses': ?_texte(_hypotheses),
        'examens': ?_texte(_examens),
        'responsable_id': ?_responsable,
      });
      final n = (res['mortalites_rattachees'] as num?)?.toInt() ?? 0;
      return 'Investigation ${res['code']} ouverte${n > 0 ? ' : $n décès récent(s) rattaché(s)' : ''}.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final ferme = ref.watch(sessionProvider).ferme!;
    final lots = _donnees(ref.watch(lotsProvider(ferme.id)));
    final portees = _donnees(ref.watch(porteesProvider(ferme.id)));
    final batiments = _donnees(ref.watch(batimentsProvider(ferme.id)));
    final personnes = _donnees(ref.watch(intervenantsProvider(ferme.id)));
    if (!_responsableChoisi && personnes.isNotEmpty) {
      _responsable = _parDefaut(personnes);
      _responsableChoisi = true;
    }
    final sujets = <DropdownMenuItem<String>>[
      if (_perimetre == 'lot')
        for (final l in lots.where((l) => l.actif || l.id == _sujet))
          DropdownMenuItem(value: l.id, child: Text('Lot ${l.code} · ${l.morts} mort(s)')),
      if (_perimetre == 'portee')
        for (final p in portees.where((p) => p.statut == 'allaitement' || p.id == _sujet))
          DropdownMenuItem(value: p.id, child: Text(p.code)),
      if (_perimetre == 'batiment')
        for (final b in batiments) DropdownMenuItem(value: b.id, child: Text(b.nom)),
    ];
    return FormulaireCadre(
      titre: 'Investigation de mortalité',
      libelle: 'Ouvrir',
      enCours: enCours,
      valider: _valider,
      enfants: [
        Defilant(child: SegmentedButton<String>(
          showSelectedIcon: false,
          segments: [
            const ButtonSegment(value: 'lot', label: Text('Lot')),
            const ButtonSegment(value: 'portee', label: Text('Portée')),
            if (batiments.isNotEmpty) const ButtonSegment(value: 'batiment', label: Text('Bâtiment')),
            const ButtonSegment(value: 'ferme', label: Text('Ferme')),
          ],
          selected: {_perimetre},
          onSelectionChanged: widget.alerteId != null
              ? null
              : (s) => setState(() {
                    _perimetre = s.first;
                    _sujet = null;
                  }),
        )),
        if (_perimetre != 'ferme') ...[
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            key: ValueKey('perimetre-$_perimetre'),
            initialValue: sujets.any((i) => i.value == _sujet) ? _sujet : null,
            isExpanded: true,
            decoration: InputDecoration(labelText: libellesPerimetres[_perimetre]),
            items: sujets,
            onChanged: widget.alerteId != null ? null : (v) => setState(() => _sujet = v),
          ),
        ],
        const SizedBox(height: 8),
        Text('Les décès des 30 derniers jours de ce périmètre y seront rattachés.',
            style: TextStyle(color: Theme.of(context).colorScheme.outline)),
        const SizedBox(height: 16),
        ChampDate(libelle: 'Date d\'ouverture', date: _date, onChange: (d) => setState(() => _date = d)),
        const SizedBox(height: 16),
        TextField(controller: _hypotheses, maxLines: 3, decoration: const InputDecoration(labelText: 'Hypothèses (facultatif)', hintText: 'ex. coccidiose, chaleur, aliment')),
        const SizedBox(height: 16),
        TextField(controller: _examens, maxLines: 2, decoration: const InputDecoration(labelText: 'Examens demandés (facultatif)')),
        const SizedBox(height: 16),
        _ChoixPersonne(libelle: 'Responsable', personnes: personnes, valeur: _responsable, onChange: (v) => setState(() => _responsable = v)),
      ],
    );
  }
}

class FormulaireSuiviInvestigation extends ConsumerStatefulWidget {
  const FormulaireSuiviInvestigation({super.key, required this.investigation});
  final Investigation investigation;

  @override
  ConsumerState<FormulaireSuiviInvestigation> createState() => _FormulaireSuiviInvestigationState();
}

class _FormulaireSuiviInvestigationState extends ConsumerState<FormulaireSuiviInvestigation> with _Saisie {
  late final _hypotheses = TextEditingController(text: widget.investigation.hypotheses ?? '');
  late final _examens = TextEditingController(text: widget.investigation.examens ?? '');

  @override
  void dispose() {
    _hypotheses.dispose();
    _examens.dispose();
    super.dispose();
  }

  void _valider() {
    final ferme = ref.read(sessionProvider).ferme!;
    executer(() async {
      await suivreInvestigation(ref.read(supabaseProvider),
          operationId: operation, fermeId: ferme.id, investigationId: widget.investigation.id,
          hypotheses: _texte(_hypotheses), examens: _texte(_examens));
      return 'Investigation ${widget.investigation.code} mise à jour.';
    });
  }

  @override
  Widget build(BuildContext context) => FormulaireCadre(
        titre: 'Suivi · ${widget.investigation.code}',
        enCours: enCours,
        valider: _valider,
        enfants: [
          TextField(controller: _hypotheses, maxLines: 4, decoration: const InputDecoration(labelText: 'Hypothèses')),
          const SizedBox(height: 16),
          TextField(controller: _examens, maxLines: 4, decoration: const InputDecoration(labelText: 'Examens et résultats')),
        ],
      );
}

class FormulaireClotureInvestigation extends ConsumerStatefulWidget {
  const FormulaireClotureInvestigation({super.key, required this.investigation});
  final Investigation investigation;

  @override
  ConsumerState<FormulaireClotureInvestigation> createState() => _FormulaireClotureInvestigationState();
}

class _FormulaireClotureInvestigationState extends ConsumerState<FormulaireClotureInvestigation> with _Saisie {
  final _conclusion = TextEditingController();
  String? _cause;
  DateTime _date = DateTime.now();

  @override
  void dispose() {
    _conclusion.dispose();
    super.dispose();
  }

  void _valider() {
    if (_cause == null || _texte(_conclusion) == null) {
      afficherMessage(context, 'Choisissez la cause retenue et rédigez la conclusion.', erreur: true);
      return;
    }
    final ferme = ref.read(sessionProvider).ferme!;
    executer(() async {
      final res = await cloturerInvestigation(ref.read(supabaseProvider),
          operationId: operation, fermeId: ferme.id, investigationId: widget.investigation.id,
          cause: _cause!, conclusion: _texte(_conclusion)!, date: _date);
      final ouvertes = (res['actions_ouvertes'] as num?)?.toInt() ?? 0;
      return ouvertes == 0
          ? 'Investigation ${widget.investigation.code} close.'
          : 'Investigation close ; $ouvertes action(s) corrective(s) restent à suivre.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final causes = ref.watch(listesProvider).maybeWhen(data: (m) => m['cause_mortalite'] ?? const <ValeurListe>[], orElse: () => const <ValeurListe>[]);
    return FormulaireCadre(
      titre: 'Clôture · ${widget.investigation.code}',
      libelle: 'Clore',
      enCours: enCours,
      valider: _valider,
      enfants: [
        DropdownButtonFormField<String>(
          initialValue: _cause,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Cause retenue'),
          items: [for (final c in causes) DropdownMenuItem(value: c.code, child: Text(c.libelle))],
          onChanged: (v) => setState(() => _cause = v),
        ),
        const SizedBox(height: 16),
        TextField(controller: _conclusion, maxLines: 4, decoration: const InputDecoration(labelText: 'Conclusion')),
        const SizedBox(height: 16),
        ChampDate(libelle: 'Date de clôture', date: _date, premiere: widget.investigation.ouverteLe, onChange: (d) => setState(() => _date = d)),
        const SizedBox(height: 8),
        Text('Les alertes de mortalité de ce sujet seront marquées résolues.',
            style: TextStyle(color: Theme.of(context).colorScheme.outline)),
      ],
    );
  }
}

class FormulaireAction extends ConsumerStatefulWidget {
  const FormulaireAction({super.key, required this.investigation});
  final Investigation investigation;

  @override
  ConsumerState<FormulaireAction> createState() => _FormulaireActionState();
}

class _FormulaireActionState extends ConsumerState<FormulaireAction> with _Saisie {
  final _description = TextEditingController();
  DateTime? _echeance = DateTime.now().add(const Duration(days: 7));
  String? _responsable;
  bool _responsableChoisi = false;

  @override
  void dispose() {
    _description.dispose();
    super.dispose();
  }

  void _valider() {
    if (_texte(_description) == null || _echeance == null) {
      afficherMessage(context, 'Décrivez l\'action et choisissez l\'échéance.', erreur: true);
      return;
    }
    final ferme = ref.read(sessionProvider).ferme!;
    executer(() async {
      await ajouterActionCorrective(ref.read(supabaseProvider), operationId: operation, fermeId: ferme.id, donnees: {
        'investigation_id': widget.investigation.id,
        'description': _texte(_description),
        'echeance': dateIso(_echeance!),
        'responsable_id': ?_responsable,
      });
      return 'Action corrective ajoutée (échéance ${dateFr(_echeance)}).';
    });
  }

  @override
  Widget build(BuildContext context) {
    final ferme = ref.watch(sessionProvider).ferme!;
    final personnes = _donnees(ref.watch(intervenantsProvider(ferme.id)));
    if (!_responsableChoisi && personnes.isNotEmpty) {
      _responsable = _parDefaut(personnes);
      _responsableChoisi = true;
    }
    return FormulaireCadre(
      titre: 'Action corrective · ${widget.investigation.code}',
      enCours: enCours,
      valider: _valider,
      enfants: [
        TextField(controller: _description, maxLines: 3, decoration: const InputDecoration(labelText: 'Action à mener', hintText: 'ex. désinfecter les cages du bâtiment B')),
        const SizedBox(height: 16),
        _ChampDateLibre(
          libelle: 'Échéance',
          date: _echeance,
          premiere: DateTime.now().subtract(const Duration(days: 30)),
          derniere: DateTime.now().add(const Duration(days: 365)),
          onChange: (d) => setState(() => _echeance = d),
        ),
        const SizedBox(height: 16),
        _ChoixPersonne(libelle: 'Responsable', personnes: personnes, valeur: _responsable, onChange: (v) => setState(() => _responsable = v)),
      ],
    );
  }
}

class FormulaireSuiviAction extends ConsumerStatefulWidget {
  const FormulaireSuiviAction({super.key, required this.action});
  final ActionCorrective action;

  @override
  ConsumerState<FormulaireSuiviAction> createState() => _FormulaireSuiviActionState();
}

class _FormulaireSuiviActionState extends ConsumerState<FormulaireSuiviAction> with _Saisie {
  String _statut = 'faite';
  final _resultat = TextEditingController();
  DateTime _date = DateTime.now();

  @override
  void dispose() {
    _resultat.dispose();
    super.dispose();
  }

  void _valider() {
    if (_statut == 'abandonnee' && _texte(_resultat) == null) {
      afficherMessage(context, 'Expliquez pourquoi l\'action est abandonnée.', erreur: true);
      return;
    }
    final ferme = ref.read(sessionProvider).ferme!;
    executer(() async {
      await suivreActionCorrective(ref.read(supabaseProvider),
          operationId: operation, fermeId: ferme.id, actionId: widget.action.id, statut: _statut,
          resultat: _texte(_resultat), date: _date);
      return 'Action « ${widget.action.description} » : ${libellesStatutsAction[_statut]!.toLowerCase()}.';
    });
  }

  @override
  Widget build(BuildContext context) => FormulaireCadre(
        titre: 'Suivi de l\'action',
        enCours: enCours,
        valider: _valider,
        enfants: [
          Text(widget.action.description, style: Theme.of(context).textTheme.bodyLarge),
          const SizedBox(height: 16),
          Defilant(child: SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'en_cours', label: Text('En cours')),
              ButtonSegment(value: 'faite', label: Text('Faite')),
              ButtonSegment(value: 'abandonnee', label: Text('Abandonnée')),
            ],
            selected: {_statut},
            onSelectionChanged: (s) => setState(() => _statut = s.first),
          )),
          const SizedBox(height: 16),
          TextField(
            controller: _resultat,
            maxLines: 3,
            decoration: InputDecoration(labelText: _statut == 'abandonnee' ? 'Pourquoi ?' : 'Résultat (facultatif)'),
          ),
          if (_statut == 'faite') ...[
            const SizedBox(height: 16),
            ChampDate(libelle: 'Faite le', date: _date, onChange: (d) => setState(() => _date = d)),
          ],
        ],
      );
}
