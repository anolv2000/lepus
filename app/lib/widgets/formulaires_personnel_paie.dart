// Formulaires : fiche du personnel, compte de la ferme, rôle, avance, bulletin, paiement de salaire.
import 'package:flutter/material.dart' hide Text, InputDecoration;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/session.dart';
import '../data/depots.dart';
import '../data/elevage.dart';
import '../data/finances.dart';
import '../data/modeles.dart';
import '../data/personnel_paie.dart';
import '../data/regroupement.dart';
import '../data/reproduction.dart';
import 'etats.dart';
import 'formulaires_reproduction.dart';
import '../i18n/i18n.dart';
import 'mot_de_passe.dart';

Future<bool> _ouvrir(BuildContext context, Widget formulaire) async =>
    (await showDialog<bool>(context: context, builder: (_) => formulaire)) ?? false;

Future<bool> ouvrirFichePersonnel(BuildContext context, {FichePersonnel? fiche}) => _ouvrir(context, FormulairePersonnel(fiche: fiche));
Future<bool> ouvrirAjoutMembre(BuildContext context) => _ouvrir(context, const FormulaireMembre());
Future<bool> ouvrirRoleMembre(BuildContext context, Membre m) => _ouvrir(context, FormulaireRoleMembre(membre: m));
Future<bool> ouvrirAvance(BuildContext context, {String? personnelId}) => _ouvrir(context, FormulaireAvance(personnelId: personnelId));
Future<bool> ouvrirBulletin(BuildContext context, {required FichePersonnel personne, required DateTime mois, BulletinVue? existant}) =>
    _ouvrir(context, FormulaireBulletin(personne: personne, mois: mois, existant: existant));
Future<bool> ouvrirPaiementSalaire(BuildContext context, BulletinVue b) => _ouvrir(context, FormulairePaiementSalaire(bulletin: b));

String? _texte(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
List<T> _donnees<T>(AsyncValue<List<T>> v) => v.maybeWhen(data: (l) => l, orElse: () => <T>[]);
List<ValeurListe> _liste(WidgetRef ref, String nom) =>
    ref.watch(listesProvider).maybeWhen(data: (m) => m[nom] ?? const <ValeurListe>[], orElse: () => const <ValeurListe>[]);
final _entier = [FilteringTextInputFormatter.allow(RegExp(r'[0-9 ]'))];

/// Exécute une saisie : sablier, message, fermeture, rafraîchissement.
mixin _Saisie<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  final operation = nouvelleOperation();
  bool enCours = false;

  Future<void> executer(Future<String> Function() action) async {
    setState(() => enCours = true);
    try {
      final message = await action();
      final ferme = ref.read(sessionProvider).ferme!;
      rafraichirPersonnel(ref, ferme.id);
      ref.invalidate(lignesDepensesProvider(ferme.id)); // un salaire payé devient une dépense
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

class _Liste extends StatelessWidget {
  const _Liste({required this.libelle, required this.valeurs, required this.valeur, required this.onChange, this.actif = true});
  final String libelle;
  final List<ValeurListe> valeurs;
  final String? valeur;
  final ValueChanged<String?> onChange;
  final bool actif;

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<String>(
        key: ValueKey('$libelle-${valeurs.length}'),
        initialValue: valeurs.any((v) => v.code == valeur) ? valeur : null,
        isExpanded: true,
        decoration: InputDecoration(labelText: libelle),
        items: [for (final v in valeurs) DropdownMenuItem(value: v.code, child: Text(v.libelle))],
        onChanged: actif ? onChange : null,
      );
}

class _ChampMontant extends StatelessWidget {
  const _ChampMontant({required this.controleur, required this.libelle});
  final TextEditingController controleur;
  final String libelle;

  @override
  Widget build(BuildContext context) => TextField(
        controller: controleur,
        keyboardType: TextInputType.number,
        inputFormatters: _entier,
        decoration: InputDecoration(labelText: libelle, suffixText: 'FCFA'),
      );
}

// ---------------------------------------------------------------------
// Fiche du personnel
// ---------------------------------------------------------------------

class FormulairePersonnel extends ConsumerStatefulWidget {
  const FormulairePersonnel({super.key, this.fiche});
  final FichePersonnel? fiche; // null = nouvelle fiche

  @override
  ConsumerState<FormulairePersonnel> createState() => _FormulairePersonnelState();
}

class _FormulairePersonnelState extends ConsumerState<FormulairePersonnel> with _Saisie {
  late final _prenom = TextEditingController(text: widget.fiche?.prenom ?? '');
  late final _nom = TextEditingController(text: widget.fiche?.nom ?? '');
  late final _telephone = TextEditingController(text: widget.fiche?.telephone ?? '');
  late final _email = TextEditingController(text: widget.fiche?.email ?? '');
  late final _adresse = TextEditingController(text: widget.fiche?.adresse ?? '');
  late final _salaire = TextEditingController(text: widget.fiche?.salaire?.round().toString() ?? '');
  late String? _fonction = widget.fiche?.fonction;
  late String? _contrat = widget.fiche?.contrat;
  late DateTime _debut = widget.fiche?.dateDebut ?? DateTime.now();
  late DateTime? _fin = widget.fiche?.dateFin;

  @override
  void dispose() {
    for (final c in [_prenom, _nom, _telephone, _email, _adresse, _salaire]) {
      c.dispose();
    }
    super.dispose();
  }

  void _valider(String role) {
    final admin = peutGererPersonnel(role);
    final paie = peutGererPaie(role);
    final salaire = lireMontant(_salaire.text);
    if (admin && (_texte(_prenom) == null || _texte(_nom) == null || _fonction == null || _contrat == null)) {
      afficherMessage(context, 'Prénom, nom, fonction et type de contrat sont obligatoires.', erreur: true);
      return;
    }
    final f = widget.fiche;
    final salaireChange = paie && salaire != f?.salaire && !(salaire == null && f?.salaire == null);
    final fiche = <String, dynamic>{
      'id': ?f?.id,
      if (admin) ...{
        'prenom': _texte(_prenom),
        'nom': _texte(_nom),
        'fonction_code': _fonction,
        'type_contrat_code': _contrat,
        'telephone': _texte(_telephone),
        'email': _texte(_email),
        'adresse': _texte(_adresse),
        'date_debut': dateIso(_debut),
        'date_fin': _fin == null ? null : dateIso(_fin!),
      },
      if (salaireChange) 'salaire_base': salaire,
    };
    if (fiche.length == (f == null ? 0 : 1)) {
      Navigator.pop(context, false); // rien à enregistrer
      return;
    }
    final ferme = ref.read(sessionProvider).ferme!;
    executer(() async {
      final res = await enregistrerPersonnel(ref.read(supabaseProvider), operationId: operation, fermeId: ferme.id, fiche: fiche);
      final nom = '${_texte(_prenom) ?? f?.prenom ?? ''} ${_texte(_nom) ?? f?.nom ?? ''}'.trim();
      if (res['actif'] == false) return 'Fiche de $nom enregistrée : départ noté, la fiche reste dans l\'historique.';
      return '${f == null ? 'Fiche créée' : 'Fiche enregistrée'} : $nom'
          '${res['compte_relie'] == true ? ' (reliée à son compte de l\'application)' : ''}.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final ferme = ref.watch(sessionProvider).ferme!;
    final admin = peutGererPersonnel(ferme.role);
    final paie = peutGererPaie(ferme.role);
    return FormulaireCadre(
      titre: widget.fiche == null ? 'Nouvelle fiche du personnel' : widget.fiche!.nomComplet,
      enCours: enCours,
      valider: () => _valider(ferme.role),
      enfants: [
        Row(children: [
          Expanded(child: TextField(controller: _prenom, enabled: admin, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Prénom'))),
          const SizedBox(width: 12),
          Expanded(child: TextField(controller: _nom, enabled: admin, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Nom'))),
        ]),
        const SizedBox(height: 16),
        _Liste(libelle: 'Fonction', valeurs: _liste(ref, 'fonction_personnel'), valeur: _fonction, actif: admin, onChange: (v) => setState(() => _fonction = v)),
        const SizedBox(height: 16),
        _Liste(libelle: 'Type de contrat', valeurs: _liste(ref, 'type_contrat'), valeur: _contrat, actif: admin, onChange: (v) => setState(() => _contrat = v)),
        const SizedBox(height: 16),
        Row(children: [
          Expanded(child: TextField(controller: _telephone, enabled: admin, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Téléphone'))),
          const SizedBox(width: 12),
          Expanded(
            child: TextField(
              controller: _email,
              enabled: admin,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'E-mail', helperText: 'Relie la fiche à son compte'),
            ),
          ),
        ]),
        const SizedBox(height: 16),
        TextField(controller: _adresse, enabled: admin, decoration: const InputDecoration(labelText: 'Adresse (facultatif)')),
        const SizedBox(height: 16),
        if (admin) ...[
          ChampDate(
              libelle: 'Arrivée', date: _debut, premiere: DateTime(2015), onChange: (d) => setState(() => _debut = d)),
          const SizedBox(height: 16),
          InkWell(
            onTap: () async {
              final d = await showDatePicker(
                  context: context,
                  initialDate: _fin ?? DateTime.now(),
                  firstDate: _debut,
                  lastDate: DateTime.now().add(const Duration(days: 365)));
              if (d != null) setState(() => _fin = d);
            },
            child: InputDecorator(
              decoration: InputDecoration(
                labelText: 'Départ (facultatif)',
                helperText: 'La fiche devient inactive ; elle n\'est jamais supprimée',
                prefixIcon: const Icon(Icons.logout),
                suffixIcon: _fin == null
                    ? null
                    : IconButton(tooltip: tr('Effacer'), icon: const Icon(Icons.close), onPressed: () => setState(() => _fin = null)),
              ),
              child: Text(_fin == null ? '—' : dateFr(_fin)),
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (paie)
          _ChampMontant(controleur: _salaire, libelle: 'Salaire mensuel de base')
        else
          Text('Le salaire est fixé par le propriétaire ou le comptable.', style: TextStyle(color: Theme.of(context).colorScheme.outline)),
      ],
    );
  }
}

// ---------------------------------------------------------------------
// Comptes de la ferme
// ---------------------------------------------------------------------

List<DropdownMenuItem<String>> _roles(String monRole) => [
      for (final r in rolesComptes)
        if (r != 'proprietaire' || monRole == 'proprietaire') DropdownMenuItem(value: r, child: Text(libellesRoles[r] ?? r)),
    ];

class FormulaireMembre extends ConsumerStatefulWidget {
  const FormulaireMembre({super.key});

  @override
  ConsumerState<FormulaireMembre> createState() => _FormulaireMembreState();
}

class _FormulaireMembreState extends ConsumerState<FormulaireMembre> with _Saisie {
  final _email = TextEditingController();
  String _role = 'animalier';

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  void _valider() {
    final email = _texte(_email);
    if (email == null || !email.contains('@')) {
      afficherMessage(context, 'Indiquez l\'adresse e-mail du compte.', erreur: true);
      return;
    }
    final ferme = ref.read(sessionProvider).ferme!;
    executer(() async {
      final res = await ajouterMembre(ref.read(supabaseProvider), operationId: operation, fermeId: ferme.id, email: email, role: _role);
      return 'Compte ajouté (${libellesRoles[_role]})${res['personnel_relie'] != null ? ' et relié à sa fiche du personnel' : ''}. '
          'La ferme apparaît à sa prochaine connexion.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final ferme = ref.watch(sessionProvider).ferme!;
    return FormulaireCadre(
      titre: 'Ajouter un compte à la ferme',
      libelle: 'Ajouter',
      enCours: enCours,
      valider: _valider,
      enfants: [
        Text('La personne crée d\'abord son compte dans l\'application (« Créer un compte »), avec son e-mail. '
            'Vous l\'ajoutez ensuite ici avec son rôle.',
            style: TextStyle(color: Theme.of(context).colorScheme.outline)),
        const SizedBox(height: 16),
        TextField(controller: _email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'E-mail de son compte')),
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          initialValue: _role,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Rôle'),
          items: _roles(ferme.role),
          onChanged: (v) => setState(() => _role = v ?? 'animalier'),
        ),
      ],
    );
  }
}

class FormulaireRoleMembre extends ConsumerStatefulWidget {
  const FormulaireRoleMembre({super.key, required this.membre});
  final Membre membre;

  @override
  ConsumerState<FormulaireRoleMembre> createState() => _FormulaireRoleMembreState();
}

class _FormulaireRoleMembreState extends ConsumerState<FormulaireRoleMembre> with _Saisie {
  late String _role = widget.membre.role;
  late bool _actif = widget.membre.actif;

  void _valider() {
    final ferme = ref.read(sessionProvider).ferme!;
    final m = widget.membre;
    executer(() async {
      await modifierMembre(ref.read(supabaseProvider), operationId: operation, fermeId: ferme.id, membreId: m.id, role: _role, actif: _actif);
      return _actif ? '${m.nomComplet} : ${libellesRoles[_role]}.' : 'Accès de ${m.nomComplet} retiré (le compte reste dans l\'historique).';
    });
  }

  @override
  Widget build(BuildContext context) {
    final ferme = ref.watch(sessionProvider).ferme!;
    final m = widget.membre;
    return FormulaireCadre(
      titre: m.nomComplet,
      enCours: enCours,
      valider: _valider,
      enfants: [
        if (m.email != null) Text(m.email!, style: TextStyle(color: Theme.of(context).colorScheme.outline)),
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          initialValue: _role,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Rôle'),
          items: [
            ..._roles(ferme.role),
            // rôle actuel toujours affichable (ex. propriétaire vu par un administrateur)
            if (!_roles(ferme.role).any((i) => i.value == m.role)) DropdownMenuItem(value: m.role, child: Text(libellesRoles[m.role] ?? m.role)),
          ],
          onChanged: (v) => setState(() => _role = v ?? m.role),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Accès à la ferme'),
          subtitle: Text(_actif ? 'Actif' : 'Retiré : la personne ne voit plus la ferme'),
          value: _actif,
          onChanged: (v) => setState(() => _actif = v),
        ),
        // Mot de passe oublié : un mot de passe temporaire, à donner à la personne
        if (m.actif &&
            m.profilId != ref.watch(sessionProvider).utilisateur?.id &&
            (ferme.role == 'proprietaire' || !const ['proprietaire', 'administrateur'].contains(m.role)))
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: enCours ? null : () => donnerMotDePasseTemporaire(context, ref, fermeId: ferme.id, membre: m),
              icon: const Icon(Icons.key_outlined),
              label: const Text('Donner un mot de passe temporaire'),
            ),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------
// Avance sur salaire
// ---------------------------------------------------------------------

class FormulaireAvance extends ConsumerStatefulWidget {
  const FormulaireAvance({super.key, this.personnelId});
  final String? personnelId;

  @override
  ConsumerState<FormulaireAvance> createState() => _FormulaireAvanceState();
}

class _FormulaireAvanceState extends ConsumerState<FormulaireAvance> with _Saisie {
  late String? _personne = widget.personnelId;
  final _montant = TextEditingController();
  String _mode = 'especes';
  DateTime _date = DateTime.now();

  @override
  void dispose() {
    _montant.dispose();
    super.dispose();
  }

  void _valider() {
    final montant = lireMontant(_montant.text);
    if (_personne == null || montant == null || montant <= 0) {
      afficherMessage(context, 'Choisissez la personne et le montant.', erreur: true);
      return;
    }
    final ferme = ref.read(sessionProvider).ferme!;
    executer(() async {
      await enregistrerAvance(ref.read(supabaseProvider),
          operationId: operation, fermeId: ferme.id, personnelId: _personne!, montant: montant, mode: _mode, date: _date);
      return 'Avance de ${montantTexte(montant)} enregistrée (comptée dans les dépenses). Déduisez-la dans un prochain bulletin.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final ferme = ref.watch(sessionProvider).ferme!;
    final personnes = _donnees(ref.watch(personnelProvider(ferme.id))).where((p) => p.actif).toList();
    return FormulaireCadre(
      titre: 'Avance sur salaire',
      enCours: enCours,
      valider: _valider,
      enfants: [
        DropdownButtonFormField<String>(
          key: ValueKey('pers-${personnes.length}'),
          initialValue: personnes.any((p) => p.id == _personne) ? _personne : null,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Personne'),
          items: [for (final p in personnes) DropdownMenuItem(value: p.id, child: Text(p.nomComplet))],
          onChanged: (v) => setState(() => _personne = v),
        ),
        const SizedBox(height: 16),
        _ChampMontant(controleur: _montant, libelle: 'Montant'),
        const SizedBox(height: 16),
        _Liste(libelle: 'Mode de paiement', valeurs: _liste(ref, 'mode_paiement'), valeur: _mode, onChange: (v) => setState(() => _mode = v ?? 'especes')),
        const SizedBox(height: 16),
        ChampDate(libelle: 'Date', date: _date, onChange: (d) => setState(() => _date = d)),
      ],
    );
  }
}

// ---------------------------------------------------------------------
// Bulletin de paie (préparation ou correction d'un brouillon)
// ---------------------------------------------------------------------

class FormulaireBulletin extends ConsumerStatefulWidget {
  const FormulaireBulletin({super.key, required this.personne, required this.mois, this.existant});
  final FichePersonnel personne;
  final DateTime mois;
  final BulletinVue? existant; // brouillon à corriger

  @override
  ConsumerState<FormulaireBulletin> createState() => _FormulaireBulletinState();
}

class _FormulaireBulletinState extends ConsumerState<FormulaireBulletin> with _Saisie {
  late final _base = TextEditingController(
      text: (widget.existant?.salaireBase ?? widget.personne.salaire)?.round().toString() ?? '');
  List<LignePaieSaisie>? _lignes;
  Map<String, double>? _avances; // avance_id → montant déduit
  final _controleursAvance = <String, TextEditingController>{};

  @override
  void dispose() {
    _base.dispose();
    for (final c in _controleursAvance.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _valider(Map<String, double> restes) {
    final base = lireMontant(_base.text);
    final lignes = _lignes ?? const <LignePaieSaisie>[];
    final avances = _avances ?? const <String, double>{};
    final erreur = verifierBulletin(salaireBase: base, lignes: lignes, avances: avances, restesAvances: restes);
    if (erreur != null) {
      afficherMessage(context, erreur, erreur: true);
      return;
    }
    final ferme = ref.read(sessionProvider).ferme!;
    executer(() async {
      final res = await calculerBulletin(ref.read(supabaseProvider),
          operationId: operation, fermeId: ferme.id, personnelId: widget.personne.id, mois: widget.mois,
          salaireBase: base!, lignes: lignes, avances: avances);
      return 'Bulletin calculé : net à payer ${montantTexte(res['net_a_payer'] as num)} (brouillon). Validez-le pour le payer.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final ferme = ref.watch(sessionProvider).ferme!;
    final e = widget.existant;
    final AsyncValue<List<LignePaie>> lignesExistantes =
        e == null ? const AsyncValue<List<LignePaie>>.data(<LignePaie>[]) : ref.watch(lignesPaieProvider(e.id));
    final avances = _donnees(ref.watch(avancesProvider(ferme.id))).where((a) => a.personnelId == widget.personne.id).toList();

    // Avances déjà déduites dans CE brouillon : elles redeviennent disponibles quand on le recalcule
    final dejaIci = <String, double>{};
    for (final x in lignesExistantes.maybeWhen(data: (l) => l, orElse: () => const <LignePaie>[])) {
      if (x.avanceId != null) dejaIci[x.avanceId!] = (dejaIci[x.avanceId!] ?? 0) + x.montant.abs();
    }
    // Pré-remplissage une fois les lignes du brouillon chargées
    if (_lignes == null && lignesExistantes.hasValue) {
      _lignes = [
        for (final x in lignesExistantes.value!.where((x) => const {'prime', 'heures_supp', 'indemnite', 'retenue'}.contains(x.type)))
          LignePaieSaisie(type: x.type, libelle: x.libelle, montant: x.montant.abs()),
      ];
      _avances = Map.of(dejaIci);
    }
    final restes = {for (final a in avances) a.id: a.reste + (dejaIci[a.id] ?? 0)};
    final disponibles = avances.where((a) => (restes[a.id] ?? 0) > 0).toList();
    final base = lireMontant(_base.text) ?? 0;
    final net = netEstime(base, _lignes ?? const [], _avances ?? const {});

    return FormulaireCadre(
      titre: 'Bulletin de ${moisTexte(widget.mois).toLowerCase()} · ${widget.personne.nomComplet}',
      libelle: 'Calculer',
      enCours: enCours,
      valider: () => _valider(restes),
      enfants: [
        TextField(
          controller: _base,
          keyboardType: TextInputType.number,
          inputFormatters: _entier,
          decoration: const InputDecoration(labelText: 'Salaire de base du mois', suffixText: 'FCFA'),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 16),
        Text('Primes, heures supplémentaires, indemnités, retenues', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        for (final (i, l) in (_lignes ?? const <LignePaieSaisie>[]).indexed)
          Padding(
            key: ObjectKey(l),
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(children: [
              SizedBox(
                width: 150,
                child: DropdownButtonFormField<String>(
                  initialValue: l.type,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Type'),
                  items: [
                    for (final t in ['prime', 'heures_supp', 'indemnite', 'retenue'])
                      DropdownMenuItem(value: t, child: Text(libellesTypesPaie[t]!)),
                  ],
                  onChanged: (v) => setState(() => l.type = v ?? 'prime'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextFormField(
                  initialValue: l.libelle,
                  decoration: const InputDecoration(labelText: 'Libellé'),
                  onChanged: (v) => l.libelle = v,
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 110,
                child: TextFormField(
                  initialValue: l.montant == null ? '' : l.montant!.round().toString(),
                  keyboardType: TextInputType.number,
                  inputFormatters: _entier,
                  decoration: const InputDecoration(labelText: 'Montant'),
                  onChanged: (v) => setState(() => l.montant = lireMontant(v)),
                ),
              ),
              IconButton(tooltip: tr('Retirer'), onPressed: () => setState(() => _lignes!.removeAt(i)), icon: const Icon(Icons.close)),
            ]),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => setState(() => (_lignes ??= []).add(LignePaieSaisie())),
            icon: const Icon(Icons.add),
            label: const Text('Ajouter une ligne'),
          ),
        ),
        if (disponibles.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('Avances à déduire', style: Theme.of(context).textTheme.titleSmall),
          for (final a in disponibles)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: (_avances ?? const {}).containsKey(a.id),
              title: Text('${montantTexte(a.montant)} le ${dateFr(a.date)}'),
              subtitle: (_avances ?? const {}).containsKey(a.id)
                  ? TextField(
                      controller: _controleursAvance.putIfAbsent(a.id, () => TextEditingController(text: restes[a.id]!.round().toString())),
                      keyboardType: TextInputType.number,
                      inputFormatters: _entier,
                      decoration: InputDecoration(labelText: 'Montant déduit (reste ${montantTexte(restes[a.id]!)})', suffixText: 'FCFA'),
                      onChanged: (v) => setState(() => _avances![a.id] = lireMontant(v) ?? 0),
                    )
                  : Text('Reste à déduire : ${montantTexte(restes[a.id]!)}'),
              onChanged: (coche) => setState(() {
                _avances ??= {};
                if (coche == true) {
                  final c = _controleursAvance.putIfAbsent(a.id, () => TextEditingController(text: restes[a.id]!.round().toString()));
                  _avances![a.id] = lireMontant(c.text) ?? restes[a.id]!;
                } else {
                  _avances!.remove(a.id);
                }
              }),
            ),
        ],
        const Divider(height: 32),
        Row(children: [
          const Text('Net estimé'),
          const Spacer(),
          Text(montantTexte(net), style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
        ]),
        Text('Les cotisations et l\'impôt, s\'ils sont paramétrés pour la ferme, sont ajoutés par le calcul.',
            style: TextStyle(color: Theme.of(context).colorScheme.outline)),
        if (e != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('Recalculer remplace les lignes et les avances déduites de ce brouillon.',
                style: TextStyle(color: Theme.of(context).colorScheme.outline)),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------
// Paiement d'un salaire
// ---------------------------------------------------------------------

class FormulairePaiementSalaire extends ConsumerStatefulWidget {
  const FormulairePaiementSalaire({super.key, required this.bulletin});
  final BulletinVue bulletin;

  @override
  ConsumerState<FormulairePaiementSalaire> createState() => _FormulairePaiementSalaireState();
}

class _FormulairePaiementSalaireState extends ConsumerState<FormulairePaiementSalaire> with _Saisie {
  late final _montant = TextEditingController(text: widget.bulletin.reste.round().toString());
  final _reference = TextEditingController();
  String _mode = 'especes';
  DateTime _date = DateTime.now();

  @override
  void dispose() {
    _montant.dispose();
    _reference.dispose();
    super.dispose();
  }

  void _valider() {
    final b = widget.bulletin;
    final montant = lireMontant(_montant.text);
    if (montant == null || montant <= 0 || montant > b.reste) {
      afficherMessage(context, 'Le montant doit être compris entre 1 et ${montantTexte(b.reste)}.', erreur: true);
      return;
    }
    executer(() async {
      final res = await payerBulletin(ref.read(supabaseProvider),
          operationId: operation, bulletinId: b.id, montant: montant, mode: _mode, date: _date, reference: _texte(_reference));
      final reste = (res['reste_a_payer'] as num?)?.toDouble() ?? 0;
      return reste > 0
          ? '${montantTexte(montant)} payés à ${b.personnelNom} ; reste ${montantTexte(reste)}.'
          : 'Salaire de ${b.personnelNom} payé. La dépense est enregistrée.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.bulletin;
    return FormulaireCadre(
      titre: 'Payer ${b.code}',
      libelle: 'Payer',
      enCours: enCours,
      valider: _valider,
      enfants: [
        Text('${b.personnelNom} · net ${montantTexte(b.net)} · déjà payé ${montantTexte(b.paye)}',
            style: TextStyle(color: Theme.of(context).colorScheme.outline)),
        const SizedBox(height: 16),
        _ChampMontant(controleur: _montant, libelle: 'Montant payé'),
        const SizedBox(height: 16),
        _Liste(libelle: 'Mode de paiement', valeurs: _liste(ref, 'mode_paiement'), valeur: _mode, onChange: (v) => setState(() => _mode = v ?? 'especes')),
        const SizedBox(height: 16),
        ChampDate(libelle: 'Date', date: _date, premiere: b.debut, onChange: (d) => setState(() => _date = d)),
        const SizedBox(height: 16),
        TextField(controller: _reference, decoration: const InputDecoration(labelText: 'Référence (facultatif)')),
      ],
    );
  }
}
