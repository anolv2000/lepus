// « Paramètres de la ferme » : ferme, délais et seuils, boucles et races, bâtiments et cages, listes.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/session.dart';
import '../data/modeles.dart';
import '../data/parametres.dart';
import '../data/regroupement.dart';
import '../widgets/etats.dart';
import '../widgets/formulaires_reproduction.dart';
import '../widgets/defilant.dart';
import '../widgets/lepus_ui.dart';

List<T> _donnees<T>(AsyncValue<List<T>> v) => v.maybeWhen(data: (l) => l, orElse: () => <T>[]);

Future<bool> _ouvrir(BuildContext context, Widget formulaire) async =>
    (await showDialog<bool>(context: context, builder: (_) => formulaire)) ?? false;

class ParametresPage extends ConsumerWidget {
  const ParametresPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ferme = ref.watch(sessionProvider).ferme;
    if (ferme == null) return const SizedBox.shrink();
    return DefaultTabController(
      length: 5,
      child: Column(children: [
        const TabBar(isScrollable: true, tabAlignment: TabAlignment.center, tabs: [
          Tab(text: 'Ferme'),
          Tab(text: 'Délais et seuils'),
          Tab(text: 'Boucles et races'),
          Tab(text: 'Bâtiments'),
          Tab(text: 'Listes'),
        ]),
        Expanded(
          child: TabBarView(children: [
            _OngletFerme(ferme: ferme),
            _OngletDelais(fermeId: ferme.id),
            _OngletBoucles(fermeId: ferme.id),
            _OngletBatiments(fermeId: ferme.id),
            _OngletListes(fermeId: ferme.id),
          ]),
        ),
      ]),
    );
  }
}

class _Titre extends StatelessWidget {
  const _Titre(this.texte);
  final String texte;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 6),
        child: Text(texte.toUpperCase(),
            style: TextStyle(color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.w600, letterSpacing: 1.1)),
      );
}

class _Aide extends StatelessWidget {
  const _Aide(this.texte);
  final String texte;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
        child: Text(texte, style: TextStyle(color: Theme.of(context).colorScheme.outline)),
      );
}

/// Saisie commune : sablier, message, fermeture, rafraîchissement des paramètres.
mixin _Saisie<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  bool enCours = false;

  Future<void> executer(Future<String> Function() action) async {
    setState(() => enCours = true);
    try {
      final message = await action();
      rafraichirParametres(ref, ref.read(sessionProvider).ferme!.id);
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

// =====================================================================
// Ferme
// =====================================================================

class _OngletFerme extends StatelessWidget {
  const _OngletFerme({required this.ferme});
  final MaFerme ferme;

  @override
  Widget build(BuildContext context) => ListView(padding: EdgeInsets.fromLTRB(margeContenu(context), 0, margeContenu(context), 28), children: [
        const _Titre('La ferme'),
        Card(
          margin: EdgeInsets.zero,
          child: ListTile(
            leading: const Icon(Icons.agriculture),
            title: Text(ferme.nom),
            subtitle: Text(ferme.localite ?? 'Localité non renseignée'),
            trailing: const Icon(Icons.edit_outlined),
            onTap: () => _ouvrir(context, _FormulaireFerme(ferme: ferme)),
          ),
        ),
        const _Aide('Les membres et leurs rôles se gèrent dans Personnel › Comptes de l\'application.'),
      ]);
}

class _FormulaireFerme extends ConsumerStatefulWidget {
  const _FormulaireFerme({required this.ferme});
  final MaFerme ferme;

  @override
  ConsumerState<_FormulaireFerme> createState() => _FormulaireFermeState();
}

class _FormulaireFermeState extends ConsumerState<_FormulaireFerme> with _Saisie {
  late final _nom = TextEditingController(text: widget.ferme.nom);
  late final _localite = TextEditingController(text: widget.ferme.localite ?? '');

  @override
  void dispose() {
    _nom.dispose();
    _localite.dispose();
    super.dispose();
  }

  void _valider() {
    final nom = _nom.text.trim();
    final localite = _localite.text.trim().isEmpty ? null : _localite.text.trim();
    if (nom.isEmpty) {
      afficherMessage(context, 'Le nom de la ferme est obligatoire.', erreur: true);
      return;
    }
    final f = widget.ferme;
    executer(() async {
      await modifierFerme(ref.read(supabaseProvider), fermeId: f.id, nom: nom, localite: localite);
      ref.read(sessionProvider).choisirFerme(MaFerme(id: f.id, nom: nom, localite: localite, role: f.role));
      return 'Ferme enregistrée.';
    });
  }

  @override
  Widget build(BuildContext context) => FormulaireCadre(
        titre: 'La ferme',
        enCours: enCours,
        valider: _valider,
        enfants: [
          TextField(controller: _nom, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Nom de la ferme')),
          const SizedBox(height: 16),
          TextField(controller: _localite, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Localité')),
        ],
      );
}

// =====================================================================
// Délais et seuils
// =====================================================================

class _OngletDelais extends ConsumerWidget {
  const _OngletDelais({required this.fermeId});
  final String fermeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ref.watch(parametresDetailProvider(fermeId)).when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => EtatErreur(erreur: e, reessayer: () => ref.invalidate(parametresDetailProvider(fermeId))),
        data: (parametres) => ListView(padding: EdgeInsets.fromLTRB(margeContenu(context), 0, margeContenu(context), 28), children: [
          const _Aide('Valeurs utilisées pour les tâches, les alertes et la paie. Une valeur modifiée s\'applique à cette ferme '
              'seulement ; « standard » est la valeur recommandée par LEPUS.'),
          for (final (groupe, liste) in grouperParametres(parametres)) ...[
            _Titre(groupe),
            Card(
              margin: EdgeInsets.zero,
              child: Column(children: [
                for (final p in liste)
                  ListTile(
                    title: Text(p.libelle),
                    subtitle: Text(p.personnalise ? 'Standard : ${valeurTexte(p.defaut, p.unite)}' : 'Valeur standard'),
                    trailing: Text(valeurTexte(p.valeur, p.unite),
                        style: TextStyle(
                            fontWeight: FontWeight.w600, color: p.personnalise ? Theme.of(context).colorScheme.primary : null)),
                    onTap: () => _ouvrir(context, _FormulaireParametre(parametre: p)),
                  ),
              ]),
            ),
          ],
        ]),
      );
}

class _FormulaireParametre extends ConsumerStatefulWidget {
  const _FormulaireParametre({required this.parametre});
  final ParametreDetail parametre;

  @override
  ConsumerState<_FormulaireParametre> createState() => _FormulaireParametreState();
}

class _FormulaireParametreState extends ConsumerState<_FormulaireParametre> with _Saisie {
  late final _valeur = TextEditingController(text: valeurSaisie(widget.parametre.valeur, widget.parametre.unite));

  @override
  void dispose() {
    _valeur.dispose();
    super.dispose();
  }

  void _enregistrer({bool standard = false}) {
    final p = widget.parametre;
    final v = standard ? null : lireValeur(_valeur.text, p.unite);
    if (!standard && v == null) {
      afficherMessage(context, 'Valeur invalide.', erreur: true);
      return;
    }
    final ferme = ref.read(sessionProvider).ferme!;
    executer(() async {
      final r = await modifierParametre(ref.read(supabaseProvider), fermeId: ferme.id, cle: p.cle, valeur: v);
      final valeur = (r['valeur'] as num).toDouble();
      return '${p.libelle} : ${valeurTexte(valeur, p.unite)}${r['standard'] == true ? ' (standard)' : ''}.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.parametre;
    final suffixe = switch (p.unite) { 'ratio' => '%', 'jours' => 'jours', 'lapins' => 'lapins', _ => null };
    return FormulaireCadre(
      titre: p.libelle,
      enCours: enCours,
      valider: _enregistrer,
      enfants: [
        TextField(
          controller: _valeur,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
          decoration: InputDecoration(labelText: 'Valeur pour cette ferme', suffixText: suffixe),
        ),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: Text('Standard LEPUS : ${valeurTexte(p.defaut, p.unite)}', style: TextStyle(color: Theme.of(context).colorScheme.outline)),
          ),
          if (p.personnalise)
            TextButton(onPressed: enCours ? null : () => _enregistrer(standard: true), child: const Text('Revenir au standard')),
        ]),
      ],
    );
  }
}

// =====================================================================
// Boucles et races
// =====================================================================

class _OngletBoucles extends ConsumerWidget {
  const _OngletBoucles({required this.fermeId});
  final String fermeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final couleurs = ref.watch(couleursDetailProvider(fermeId));
    final races = _donnees(ref.watch(racesProvider(fermeId)));
    final nomRace = {for (final r in races) r.id: r.nom};
    return couleurs.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => EtatErreur(erreur: e, reessayer: () => ref.invalidate(couleursDetailProvider(fermeId))),
      data: (liste) => ListView(padding: EdgeInsets.fromLTRB(margeContenu(context), 0, margeContenu(context), 28), children: [
        Padding(
          padding: const EdgeInsets.only(top: 14),
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.icon(
                onPressed: () => _ouvrir(context, const _FormulaireCouleur()), icon: const Icon(Icons.add), label: const Text('Couleur de boucle')),
            OutlinedButton.icon(
                onPressed: () => _ouvrir(context, const _FormulaireRace()), icon: const Icon(Icons.add), label: const Text('Race')),
          ]),
        ),
        const _Aide('Chaque couleur de boucle correspond à une race : la couleur d\'un lapin indique sa race. '
            'Une couleur qui ne sert plus se désactive ; les animaux qui la portent la gardent.'),
        const _Titre('Couleurs de boucle'),
        if (liste.isEmpty) const ListTile(title: Text('Aucune couleur de boucle.')),
        for (final c in liste)
          Card(
            margin: const EdgeInsets.symmetric(vertical: 3),
            child: ListTile(
              leading: CircleAvatar(backgroundColor: couleurHex(c.hex), radius: 14),
              title: Text(c.nom, style: c.actif ? null : TextStyle(color: Theme.of(context).colorScheme.outline)),
              subtitle: Text('${nomRace[c.raceId] ?? '?'}${c.actif ? '' : ' · désactivée'}'),
              trailing: const Icon(Icons.edit_outlined),
              onTap: () => _ouvrir(context, _FormulaireCouleur(existante: c)),
            ),
          ),
        const _Titre('Races'),
        for (final r in races)
          ListTile(
            dense: true,
            leading: Icon(r.standard ? Icons.lock_outline : Icons.home_outlined, size: 18),
            title: Text(r.nom),
            subtitle: Text('${libellesTypesRace[r.type] ?? r.type} · ${r.standard ? 'catalogue LEPUS' : 'propre à votre organisation'}'),
          ),
      ]),
    );
  }
}

class _FormulaireCouleur extends ConsumerStatefulWidget {
  const _FormulaireCouleur({this.existante});
  final CouleurDetail? existante;

  @override
  ConsumerState<_FormulaireCouleur> createState() => _FormulaireCouleurState();
}

class _FormulaireCouleurState extends ConsumerState<_FormulaireCouleur> with _Saisie {
  late final _nom = TextEditingController(text: widget.existante?.nom ?? '');
  late String _hex = widget.existante?.hex ?? paletteBoucles.values.first;
  late String? _race = widget.existante?.raceId;
  late bool _actif = widget.existante?.actif ?? true;

  @override
  void dispose() {
    _nom.dispose();
    super.dispose();
  }

  void _valider() {
    final nom = _nom.text.trim();
    if (nom.isEmpty || _race == null) {
      afficherMessage(context, 'Indiquez le nom de la couleur et la race.', erreur: true);
      return;
    }
    final ferme = ref.read(sessionProvider).ferme!;
    executer(() async {
      await enregistrerCouleur(ref.read(supabaseProvider),
          fermeId: ferme.id, id: widget.existante?.id, nom: nom, hex: _hex, raceId: _race!, actif: _actif);
      return 'Couleur « $nom » enregistrée.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final ferme = ref.watch(sessionProvider).ferme!;
    final races = _donnees(ref.watch(racesProvider(ferme.id)));
    return FormulaireCadre(
      titre: widget.existante == null ? 'Nouvelle couleur de boucle' : 'Couleur ${widget.existante!.nom}',
      enCours: enCours,
      valider: _valider,
      enfants: [
        TextField(controller: _nom, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(labelText: 'Nom (ex. Jaune)')),
        const SizedBox(height: 16),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final e in paletteBoucles.entries)
            Tooltip(
              message: e.key,
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () => setState(() {
                  _hex = e.value;
                  if (_nom.text.trim().isEmpty) _nom.text = e.key;
                }),
                child: CircleAvatar(
                  radius: 16,
                  backgroundColor: Theme.of(context).colorScheme.outline,
                  child: CircleAvatar(
                    radius: _hex == e.value ? 12 : 15,
                    backgroundColor: couleurHex(e.value),
                  ),
                ),
              ),
            ),
        ]),
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          key: ValueKey('races-${races.length}'),
          initialValue: races.any((r) => r.id == _race) ? _race : null,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Race'),
          items: [for (final r in races) DropdownMenuItem(value: r.id, child: Text(r.nom))],
          onChanged: (v) => setState(() => _race = v),
        ),
        if (widget.existante != null)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Couleur en usage'),
            value: _actif,
            onChanged: (v) => setState(() => _actif = v),
          ),
      ],
    );
  }
}

class _FormulaireRace extends ConsumerStatefulWidget {
  const _FormulaireRace();

  @override
  ConsumerState<_FormulaireRace> createState() => _FormulaireRaceState();
}

class _FormulaireRaceState extends ConsumerState<_FormulaireRace> with _Saisie {
  final _nom = TextEditingController();
  String _type = 'locale';

  @override
  void dispose() {
    _nom.dispose();
    super.dispose();
  }

  void _valider() {
    final nom = _nom.text.trim();
    if (codeRace(nom).isEmpty) {
      afficherMessage(context, 'Indiquez le nom de la race.', erreur: true);
      return;
    }
    final ferme = ref.read(sessionProvider).ferme!;
    executer(() async {
      await creerRace(ref.read(supabaseProvider), fermeId: ferme.id, nom: nom, type: _type);
      return 'Race « $nom » ajoutée.';
    });
  }

  @override
  Widget build(BuildContext context) => FormulaireCadre(
        titre: 'Nouvelle race',
        enCours: enCours,
        valider: _valider,
        enfants: [
          TextField(controller: _nom, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Nom')),
          const SizedBox(height: 16),
          Defilant(child: SegmentedButton<String>(
            segments: [for (final e in libellesTypesRace.entries) ButtonSegment(value: e.key, label: Text(e.value))],
            selected: {_type},
            onSelectionChanged: (s) => setState(() => _type = s.first),
          )),
        ],
      );
}

// =====================================================================
// Bâtiments et cages
// =====================================================================

class _OngletBatiments extends ConsumerWidget {
  const _OngletBatiments({required this.fermeId});
  final String fermeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ref.watch(batimentsDetailProvider(fermeId)).when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => EtatErreur(erreur: e, reessayer: () => ref.invalidate(batimentsDetailProvider(fermeId))),
        data: (batiments) => ListView(padding: EdgeInsets.fromLTRB(margeContenu(context), 0, margeContenu(context), 28), children: [
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Wrap(children: [
              FilledButton.icon(
                  onPressed: () => _ouvrir(context, const _FormulaireBatiment()), icon: const Icon(Icons.add), label: const Text('Bâtiment')),
            ]),
          ),
          const _Aide('Les bâtiments servent à cibler les soins et les investigations ; les cages, à ranger les animaux.'),
          if (batiments.isEmpty) const EtatVide(icone: Icons.warehouse_outlined, message: 'Aucun bâtiment enregistré.'),
          for (final b in batiments)
            Card(
              margin: const EdgeInsets.only(top: 8),
              child: ExpansionTile(
                leading: Icon(Icons.warehouse_outlined, color: b.actif ? null : Theme.of(context).colorScheme.outline),
                title: Text(b.nom),
                subtitle: Text([
                  libellesTypesBatiment[b.type] ?? 'Type non précisé',
                  '${b.cages.where((c) => c.actif).length} cage(s)',
                  if (!b.actif) 'désactivé',
                ].join(' · ')),
                children: [
                  for (final c in b.cages)
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.grid_view, size: 18),
                      title: Text(c.code, style: c.actif ? null : TextStyle(color: Theme.of(context).colorScheme.outline)),
                      subtitle: Text([
                        libellesUsagesCage[c.usage] ?? 'Usage non précisé',
                        'capacité ${c.capacite}',
                        if (!c.actif) 'désactivée',
                      ].join(' · ')),
                      onTap: () => _ouvrir(context, _FormulaireCage(batiment: b, existante: c)),
                    ),
                  OverflowBar(alignment: MainAxisAlignment.end, children: [
                    TextButton.icon(
                        onPressed: () => _ouvrir(context, _FormulaireBatiment(existant: b)),
                        icon: const Icon(Icons.edit_outlined),
                        label: const Text('Modifier')),
                    TextButton.icon(
                        onPressed: () => _ouvrir(context, _FormulaireCage(batiment: b)), icon: const Icon(Icons.add), label: const Text('Cage')),
                  ]),
                ],
              ),
            ),
        ]),
      );
}

class _FormulaireBatiment extends ConsumerStatefulWidget {
  const _FormulaireBatiment({this.existant});
  final BatimentVue? existant;

  @override
  ConsumerState<_FormulaireBatiment> createState() => _FormulaireBatimentState();
}

class _FormulaireBatimentState extends ConsumerState<_FormulaireBatiment> with _Saisie {
  late final _nom = TextEditingController(text: widget.existant?.nom ?? '');
  late String? _type = widget.existant?.type;
  late bool _actif = widget.existant?.actif ?? true;

  @override
  void dispose() {
    _nom.dispose();
    super.dispose();
  }

  void _valider() {
    final nom = _nom.text.trim();
    if (nom.isEmpty) {
      afficherMessage(context, 'Indiquez le nom du bâtiment.', erreur: true);
      return;
    }
    final ferme = ref.read(sessionProvider).ferme!;
    executer(() async {
      await enregistrerBatiment(ref.read(supabaseProvider), fermeId: ferme.id, id: widget.existant?.id, nom: nom, type: _type, actif: _actif);
      return 'Bâtiment « $nom » enregistré.';
    });
  }

  @override
  Widget build(BuildContext context) => FormulaireCadre(
        titre: widget.existant == null ? 'Nouveau bâtiment' : widget.existant!.nom,
        enCours: enCours,
        valider: _valider,
        enfants: [
          TextField(controller: _nom, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(labelText: 'Nom (ex. Bâtiment A)')),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            initialValue: _type,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Type'),
            items: [for (final e in libellesTypesBatiment.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
            onChanged: (v) => setState(() => _type = v),
          ),
          if (widget.existant != null)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Bâtiment en usage'),
              value: _actif,
              onChanged: (v) => setState(() => _actif = v),
            ),
        ],
      );
}

class _FormulaireCage extends ConsumerStatefulWidget {
  const _FormulaireCage({required this.batiment, this.existante});
  final BatimentVue batiment;
  final CageVue? existante;

  @override
  ConsumerState<_FormulaireCage> createState() => _FormulaireCageState();
}

class _FormulaireCageState extends ConsumerState<_FormulaireCage> with _Saisie {
  late final _code = TextEditingController(text: widget.existante?.code ?? '');
  late final _capacite = TextEditingController(text: '${widget.existante?.capacite ?? 1}');
  late String? _usage = widget.existante?.usage;
  late bool _actif = widget.existante?.actif ?? true;

  @override
  void dispose() {
    _code.dispose();
    _capacite.dispose();
    super.dispose();
  }

  void _valider() {
    final code = _code.text.trim().toUpperCase();
    final capacite = int.tryParse(_capacite.text) ?? 0;
    if (code.isEmpty || capacite <= 0) {
      afficherMessage(context, 'Indiquez le code de la cage et sa capacité.', erreur: true);
      return;
    }
    final ferme = ref.read(sessionProvider).ferme!;
    executer(() async {
      await enregistrerCage(ref.read(supabaseProvider),
          fermeId: ferme.id, id: widget.existante?.id, batimentId: widget.batiment.id, code: code, usage: _usage,
          capacite: capacite, actif: _actif);
      return 'Cage $code enregistrée.';
    });
  }

  @override
  Widget build(BuildContext context) => FormulaireCadre(
        titre: widget.existante == null ? 'Nouvelle cage · ${widget.batiment.nom}' : 'Cage ${widget.existante!.code}',
        enCours: enCours,
        valider: _valider,
        enfants: [
          TextField(controller: _code, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'Code (ex. A-01)')),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            initialValue: _usage,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Usage'),
            items: [for (final e in libellesUsagesCage.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
            onChanged: (v) => setState(() => _usage = v),
          ),
          const SizedBox(height: 16),
          ChampNombre(controleur: _capacite, libelle: 'Capacité (lapins)'),
          if (widget.existante != null)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Cage en usage'),
              value: _actif,
              onChanged: (v) => setState(() => _actif = v),
            ),
        ],
      );
}

// =====================================================================
// Listes
// =====================================================================

class _OngletListes extends ConsumerWidget {
  const _OngletListes({required this.fermeId});
  final String fermeId;

  Future<void> _activer(BuildContext context, WidgetRef ref, ValeurListeDetail v, bool actif) async {
    try {
      await activerValeurListe(ref.read(supabaseProvider), fermeId: fermeId, valeurId: v.id, actif: actif);
      rafraichirParametres(ref, fermeId);
    } catch (e) {
      if (context.mounted) afficherMessage(context, messageLisible(e), erreur: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => ref.watch(valeursListesProvider(fermeId)).when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => EtatErreur(erreur: e, reessayer: () => ref.invalidate(valeursListesProvider(fermeId))),
        data: (valeurs) => ListView(padding: EdgeInsets.fromLTRB(margeContenu(context), 0, margeContenu(context), 28), children: [
          const _Aide('Les valeurs standard (🔒) sont communes à toutes les fermes LEPUS. Ajoutez les vôtres : '
              'elles apparaissent dans les formulaires ; une valeur ajoutée peut être désactivée.'),
          for (final e in listesModifiables.entries)
            Card(
              margin: const EdgeInsets.only(top: 8),
              child: ExpansionTile(
                title: Text(e.value),
                subtitle: Text('${valeurs.where((v) => v.liste == e.key && v.actif).length} valeurs'),
                children: [
                  for (final v in valeurs.where((v) => v.liste == e.key))
                    v.standard
                        ? ListTile(dense: true, leading: const Icon(Icons.lock_outline, size: 18), title: Text(v.libelle))
                        : SwitchListTile(
                            dense: true,
                            secondary: const Icon(Icons.home_outlined, size: 18),
                            title: Text(v.libelle),
                            value: v.actif,
                            onChanged: (actif) => _activer(context, ref, v, actif),
                          ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: () => _ouvrir(context, _FormulaireValeur(liste: e.key, titre: e.value)),
                      icon: const Icon(Icons.add),
                      label: const Text('Ajouter'),
                    ),
                  ),
                ],
              ),
            ),
        ]),
      );
}

class _FormulaireValeur extends ConsumerStatefulWidget {
  const _FormulaireValeur({required this.liste, required this.titre});
  final String liste;
  final String titre;

  @override
  ConsumerState<_FormulaireValeur> createState() => _FormulaireValeurState();
}

class _FormulaireValeurState extends ConsumerState<_FormulaireValeur> with _Saisie {
  final _libelle = TextEditingController();

  @override
  void dispose() {
    _libelle.dispose();
    super.dispose();
  }

  void _valider() {
    final libelle = _libelle.text.trim();
    if (libelle.isEmpty) {
      afficherMessage(context, 'Indiquez la valeur à ajouter.', erreur: true);
      return;
    }
    final ferme = ref.read(sessionProvider).ferme!;
    executer(() async {
      final r = await ajouterValeurListe(ref.read(supabaseProvider), fermeId: ferme.id, liste: widget.liste, libelle: libelle);
      return r['reactivee'] == true ? '« $libelle » réactivée.' : '« $libelle » ajoutée.';
    });
  }

  @override
  Widget build(BuildContext context) => FormulaireCadre(
        titre: widget.titre,
        libelle: 'Ajouter',
        enCours: enCours,
        valider: _valider,
        enfants: [
          TextField(
            controller: _libelle,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Nouvelle valeur', hintText: 'ex. Coccidiose'),
          ),
        ],
      );
}
