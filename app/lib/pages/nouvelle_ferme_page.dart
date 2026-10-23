// Assistant de démarrage d'une nouvelle ferme : ferme, bâtiments et cages, couleurs de boucle, récapitulatif.
// Une première ferme attend la validation de l'équipe LEPUS ; une ferme ajoutée à une organisation
// déjà validée est ouverte tout de suite.
import 'package:flutter/material.dart' hide Text, InputDecoration;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app/session.dart';
import '../app/theme.dart';
import '../data/comptes.dart';
import '../data/parametres.dart';
import '../data/regroupement.dart';
import '../widgets/etats.dart';
import '../widgets/lepus_ui.dart';
import '../widgets/logo_ferme.dart';
import '../widgets/panneau_inscription.dart';
import '../i18n/i18n.dart';

class NouvelleFermePage extends ConsumerStatefulWidget {
  const NouvelleFermePage({super.key, this.organisationId});

  /// Organisation à laquelle ajouter la ferme (propriétaire d'une organisation déjà validée).
  final String? organisationId;

  @override
  ConsumerState<NouvelleFermePage> createState() => _NouvelleFermePageState();
}

class _NouvelleFermePageState extends ConsumerState<NouvelleFermePage> {
  final _formulaireFerme = GlobalKey<FormState>();
  // Ferme saisie à l'inscription (« Je crée ma ferme ») : reprise tant que le compte n'a encore aucune ferme
  late final Map<String, dynamic>? _creation = _ajoutOrganisation ||
          (ref.read(monCompteProvider).value?.fermes.isNotEmpty ?? false)
      ? null
      : (ref.read(sessionProvider).utilisateur?.userMetadata?['creation'] as Map?)?.cast<String, dynamic>();
  late final _nom = TextEditingController(text: _creation?['nom_ferme'] as String? ?? '');
  late final _localite = TextEditingController(text: _creation?['localite'] as String? ?? '');
  late LogoChoisi? _logo = _ajoutOrganisation ? null : logoEnAttente;
  late final _organisation = TextEditingController();
  late final _telephone = TextEditingController(
      text: ref.read(sessionProvider).utilisateur?.userMetadata?['telephone'] as String? ?? '');
  int _etape = 0;
  bool _enCours = false;

  final _batiments = <BatimentDemarrage>[
    BatimentDemarrage(nom: 'Maternité', type: 'maternite', cages: 10, prefixe: 'M', usage: 'maternite', capacite: 1),
    BatimentDemarrage(nom: 'Engraissement', type: 'engraissement', cages: 6, prefixe: 'E', usage: 'engraissement', capacite: 8),
  ];
  final _couleurs = <CouleurDemarrage>[];

  @override
  void dispose() {
    for (final c in [_nom, _localite, _organisation, _telephone]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _ajoutOrganisation => widget.organisationId != null;

  void _suivant() {
    if (_etape == 0 && !_formulaireFerme.currentState!.validate()) return;
    if (_etape == 2 && _couleurs.any((c) => c.nom.trim().isNotEmpty && c.raceId == null)) {
      afficherMessage(context, 'Choisissez la race de chaque couleur de boucle.', erreur: true);
      return;
    }
    if (_etape < 3) setState(() => _etape++);
  }

  Future<void> _creer() async {
    setState(() => _enCours = true);
    try {
      final r = await creerFermeDemarrage(
        ref.read(supabaseProvider),
        nomFerme: _nom.text.trim(),
        localite: _localite.text.trim().isEmpty ? null : _localite.text.trim(),
        nomOrganisation: _organisation.text.trim().isEmpty ? null : _organisation.text.trim(),
        organisationId: widget.organisationId,
        telephone: _telephone.text.trim().isEmpty ? null : _telephone.text.trim(),
        batiments: _batiments,
        couleurs: _couleurs,
      );
      // Logo : déposé une fois la ferme créée ; un échec n'annule pas la création
      String? erreurLogo;
      if (_logo != null) {
        try {
          await deposerLogo(ref.read(supabaseProvider), fermeId: r.fermeId, logo: _logo!);
          logoEnAttente = null;
        } catch (e) {
          erreurLogo = 'Le logo n\'a pas pu être enregistré (${messageLisible(e)}) : ajoutez-le dans Paramètres › Ferme.';
        }
      }
      rafraichirCompte(ref);
      if (!mounted) return;
      final active = r.statut == 'active';
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          icon: Icon(active ? Icons.check_circle : Icons.hourglass_top, size: 40),
          title: Text(active ? 'Ferme ouverte' : 'Ferme créée'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(
              active
                  ? '« ${_nom.text.trim()} » est prête : vous pouvez l\'ouvrir dans « Mes fermes ».'
                  : '« ${_nom.text.trim()} » attend la validation de l\'équipe LEPUS. Vous serez prévenu dès qu\'elle est ouverte.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            const Text('Code de la ferme, à donner à votre personnel :', textAlign: TextAlign.center),
            const SizedBox(height: 6),
            _CodeFerme(code: r.code),
            if (erreurLogo != null) ...[
              const SizedBox(height: 12),
              Text(erreurLogo, textAlign: TextAlign.center, style: TextStyle(color: couleurV2(context, TonV2.terre))),
            ],
          ]),
          actions: [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Terminer'))],
        ),
      );
      if (mounted) context.go('/fermes');
    } catch (e) {
      if (mounted) afficherMessage(context, messageLisible(e), erreur: true);
    } finally {
      if (mounted) setState(() => _enCours = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final etapes = [
      Step(
        title: const Text('La ferme'),
        isActive: _etape >= 0,
        state: _etape > 0 ? StepState.complete : StepState.indexed,
        content: Form(
          key: _formulaireFerme,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextFormField(
              controller: _nom,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Nom de la ferme', hintText: 'ex. Ferme Bénin Lapin'),
              onChanged: (_) => setState(() {}),
              validator: (v) => (v == null || v.trim().isEmpty) ? tr('Le nom est obligatoire') : null,
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _localite,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Localité', hintText: 'ex. Tori-Bossito'),
            ),
            const SizedBox(height: 16),
            ChoixLogo(nomFerme: _nom.text.trim(), logo: _logo, onChoix: (l) => setState(() => _logo = l)),
            if (!_ajoutOrganisation) ...[
              const SizedBox(height: 14),
              TextFormField(
                controller: _organisation,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Organisation (facultatif)',
                  helperText: 'Votre entreprise ou exploitation ; par défaut, le nom de la ferme',
                ),
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _telephone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'Votre téléphone',
                  helperText: 'Pour que l\'équipe LEPUS puisse vous joindre lors de la validation',
                ),
              ),
            ],
          ]),
        ),
      ),
      Step(
        title: const Text('Bâtiments et cages'),
        subtitle: Text(_resumeBatiments()),
        isActive: _etape >= 1,
        state: _etape > 1 ? StepState.complete : StepState.indexed,
        content: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _Aide('Les cages sont numérotées automatiquement (M01, M02…). Vous pourrez en ajouter ou en modifier '
              'plus tard dans Paramètres › Bâtiments.'),
          for (final b in _batiments)
            _EditeurBatiment(
              key: ObjectKey(b),
              batiment: b,
              onChange: () => setState(() {}),
              onRetirer: () => setState(() => _batiments.remove(b)),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => setState(() => _batiments.add(BatimentDemarrage(nom: '', type: 'autre', capacite: 1))),
              icon: const Icon(Icons.add),
              label: const Text('Ajouter un bâtiment'),
            ),
          ),
        ]),
      ),
      Step(
        title: const Text('Couleurs de boucle'),
        subtitle: Text(_couleurs.isEmpty ? 'Facultatif' : '${_couleurs.length} couleur${_couleurs.length > 1 ? 's' : ''}'),
        isActive: _etape >= 2,
        state: _etape > 2 ? StepState.complete : StepState.indexed,
        content: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _Aide('Chaque couleur de boucle correspond à une race : la couleur d\'un lapin indique sa race. '
              'Facultatif : vous pourrez les ajouter plus tard dans Paramètres › Boucles et races.'),
          for (final c in _couleurs)
            _EditeurCouleur(
              key: ObjectKey(c),
              couleur: c,
              onChange: () => setState(() {}),
              onRetirer: () => setState(() => _couleurs.remove(c)),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () {
                final libre = paletteBoucles.entries.firstWhere((e) => !_couleurs.any((c) => c.hex == e.value),
                    orElse: () => paletteBoucles.entries.first);
                setState(() => _couleurs.add(CouleurDemarrage(nom: libre.key, hex: libre.value)));
              },
              icon: const Icon(Icons.add),
              label: const Text('Ajouter une couleur'),
            ),
          ),
        ]),
      ),
      Step(
        title: const Text('Récapitulatif'),
        isActive: _etape >= 3,
        content: _Recapitulatif(
          logo: _logo,
          nom: _nom.text.trim(),
          localite: _localite.text.trim(),
          batiments: _batiments.where((b) => b.nom.trim().isNotEmpty).toList(),
          couleurs: _couleurs.where((c) => c.nom.trim().isNotEmpty).toList(),
          ajoutOrganisation: _ajoutOrganisation,
        ),
      ),
    ];

    final stepper = Stepper(
      currentStep: _etape,
      onStepTapped: (i) {
        if (i <= _etape || _formulaireFerme.currentState?.validate() == true) setState(() => _etape = i);
      },
      onStepContinue: _etape == 3 ? (_enCours ? null : _creer) : _suivant,
      onStepCancel: _etape == 0 ? null : () => setState(() => _etape--),
      controlsBuilder: (context, details) => Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Row(children: [
          FilledButton(
            onPressed: details.onStepContinue,
            child: _enCours
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : Text(_etape == 3 ? (_ajoutOrganisation ? 'Créer la ferme' : 'Créer et envoyer pour validation') : 'Continuer'),
          ),
          const SizedBox(width: 8),
          if (details.onStepCancel != null) TextButton(onPressed: details.onStepCancel, child: const Text('Retour')),
        ]),
      ),
      steps: etapes,
    );
    final titre = _ajoutOrganisation ? 'Ajouter une ferme' : 'Créer ma ferme';
    void retour() => context.canPop() ? context.pop() : context.go('/fermes');

    return Scaffold(
      body: LayoutBuilder(builder: (context, c) {
        // Grand écran : même mise en page que « Créer un compte » (photo de la grange à gauche)
        if (c.maxWidth >= 1000) {
          return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Expanded(
              flex: 46,
              child: Padding(padding: EdgeInsets.fromLTRB(24, 24, 0, 24), child: PanneauInscription(rejoindre: false)),
            ),
            Expanded(
              flex: 54,
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 680),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(36, 34, 36, 4),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: retour,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              const Icon(Icons.arrow_back, size: 22),
                              const SizedBox(width: 12),
                              Text(titre, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w500)),
                            ]),
                          ),
                        ),
                      ),
                    ),
                    Expanded(child: stepper),
                  ]),
                ),
              ),
            ),
          ]);
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          AppBar(
            title: Text(titre),
            leading: IconButton(tooltip: tr('Retour'), icon: const Icon(Icons.arrow_back), onPressed: retour),
          ),
          Expanded(
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 760), child: stepper),
            ),
          ),
        ]);
      }),
    );
  }

  String _resumeBatiments() {
    final b = _batiments.where((x) => x.nom.trim().isNotEmpty).toList();
    final cages = b.fold<int>(0, (s, x) => s + x.cages);
    return '${b.length} bâtiment${b.length > 1 ? 's' : ''}, $cages cage${cages > 1 ? 's' : ''}';
  }
}

class _Aide extends StatelessWidget {
  const _Aide(this.texte);
  final String texte;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Text(texte, style: TextStyle(fontSize: 13, height: 1.4, color: context.tons.texteDiscret)),
      );
}

String _codesCages(BatimentDemarrage b) {
  if (b.cages <= 0) return 'aucune cage';
  final p = b.prefixe.trim().isNotEmpty ? b.prefixe.trim().toUpperCase() : (b.nom.trim().isEmpty ? '?' : b.nom.trim()[0].toUpperCase());
  String code(int i) => '$p${i.toString().padLeft(2, '0')}';
  return b.cages == 1 ? 'cage ${code(1)}' : 'cages ${code(1)} à ${code(b.cages)}';
}

class _EditeurBatiment extends StatelessWidget {
  const _EditeurBatiment({super.key, required this.batiment, required this.onChange, required this.onRetirer});

  final BatimentDemarrage batiment;
  final VoidCallback onChange;
  final VoidCallback onRetirer;

  @override
  Widget build(BuildContext context) {
    final b = batiment;
    final chiffres = [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(3)];
    return CarteVerre(
      marge: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: TextFormField(
              initialValue: b.nom,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Nom du bâtiment'),
              onChanged: (v) {
                b.nom = v;
                onChange();
              },
            ),
          ),
          IconButton(tooltip: tr('Retirer'), icon: const Icon(Icons.delete_outline), onPressed: onRetirer),
        ]),
        const SizedBox(height: 10),
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: Wrap(spacing: 10, runSpacing: 10, children: [
            SizedBox(
              width: 170,
              child: DropdownButtonFormField<String>(
                initialValue: b.type,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Type'),
                items: [for (final e in libellesTypesBatiment.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                onChanged: (v) {
                  b.type = v;
                  onChange();
                },
              ),
            ),
            SizedBox(
              width: 100,
              child: TextFormField(
                initialValue: '${b.cages}',
                keyboardType: TextInputType.number,
                inputFormatters: chiffres,
                decoration: const InputDecoration(labelText: 'Cages'),
                onChanged: (v) {
                  b.cages = (int.tryParse(v) ?? 0).clamp(0, 200);
                  onChange();
                },
              ),
            ),
            SizedBox(
              width: 90,
              child: TextFormField(
                initialValue: b.prefixe,
                textCapitalization: TextCapitalization.characters,
                inputFormatters: [LengthLimitingTextInputFormatter(3)],
                decoration: const InputDecoration(labelText: 'Préfixe'),
                onChanged: (v) {
                  b.prefixe = v;
                  onChange();
                },
              ),
            ),
            SizedBox(
              width: 170,
              child: DropdownButtonFormField<String>(
                initialValue: b.usage,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Usage des cages'),
                items: [for (final e in libellesUsagesCage.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                onChanged: (v) {
                  b.usage = v;
                  onChange();
                },
              ),
            ),
            SizedBox(
              width: 120,
              child: TextFormField(
                initialValue: '${b.capacite}',
                keyboardType: TextInputType.number,
                inputFormatters: chiffres,
                decoration: const InputDecoration(labelText: 'Lapins / cage'),
                onChanged: (v) {
                  b.capacite = (int.tryParse(v) ?? 1).clamp(1, 99);
                  onChange();
                },
              ),
            ),
          ]),
        ),
        const SizedBox(height: 8),
        Text(_codesCages(b), style: TextStyle(fontSize: 12, color: context.tons.texteDiscret)),
      ]),
    );
  }
}

class _EditeurCouleur extends ConsumerWidget {
  const _EditeurCouleur({super.key, required this.couleur, required this.onChange, required this.onRetirer});

  final CouleurDemarrage couleur;
  final VoidCallback onChange;
  final VoidCallback onRetirer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = couleur;
    // Catalogue standard des races (lisible avant que la ferme existe)
    final races = ref.watch(racesProvider('')).maybeWhen(data: (l) => l, orElse: () => const <RaceVue>[]);
    return CarteVerre(
      marge: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(10, 10, 6, 10),
      child: Row(children: [
        PopupMenuButton<MapEntry<String, String>>(
          tooltip: tr('Couleur'),
          itemBuilder: (_) => [
            for (final e in paletteBoucles.entries)
              PopupMenuItem(
                value: e,
                child: Row(children: [CircleAvatar(radius: 10, backgroundColor: couleurHex(e.value)), const SizedBox(width: 10), Text(e.key)]),
              ),
          ],
          onSelected: (e) {
            final ancienNomAuto = paletteBoucles.entries.any((x) => x.key == c.nom);
            c.hex = e.value;
            if (c.nom.trim().isEmpty || ancienNomAuto) c.nom = e.key;
            onChange();
          },
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: CircleAvatar(radius: 16, backgroundColor: Theme.of(context).colorScheme.outline,
                child: CircleAvatar(radius: 14, backgroundColor: couleurHex(c.hex))),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: TextFormField(
            key: ValueKey('nom-${c.hex}'),
            initialValue: c.nom,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Nom'),
            onChanged: (v) {
              c.nom = v;
              onChange();
            },
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: DropdownButtonFormField<String>(
            key: ValueKey('races-${races.length}'),
            initialValue: races.any((r) => r.id == c.raceId) ? c.raceId : null,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Race'),
            items: [for (final r in races) DropdownMenuItem(value: r.id, child: Text(r.nom, overflow: TextOverflow.ellipsis))],
            onChanged: (v) {
              c.raceId = v;
              onChange();
            },
          ),
        ),
        IconButton(tooltip: tr('Retirer'), icon: const Icon(Icons.delete_outline), onPressed: onRetirer),
      ]),
    );
  }
}

class _Recapitulatif extends ConsumerWidget {
  const _Recapitulatif({
    this.logo,
    required this.nom,
    required this.localite,
    required this.batiments,
    required this.couleurs,
    required this.ajoutOrganisation,
  });

  final LogoChoisi? logo;
  final String nom;
  final String localite;
  final List<BatimentDemarrage> batiments;
  final List<CouleurDemarrage> couleurs;
  final bool ajoutOrganisation;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tons;
    final races = {
      for (final r in ref.watch(racesProvider('')).maybeWhen(data: (l) => l, orElse: () => const <RaceVue>[])) r.id: r.nom
    };
    final style = TextStyle(height: 1.5, color: t.texteDoux);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      CarteVerre(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            LogoFerme(nom: nom, octets: logo, taille: 48),
            const SizedBox(width: 12),
            Expanded(
              child: Text(localite.isEmpty ? nom : '$nom · $localite',
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            ),
          ]),
          const SizedBox(height: 8),
          if (batiments.isEmpty) Text('Aucun bâtiment pour l\'instant.', style: style),
          for (final b in batiments)
            Text('• ${b.nom.trim()}${b.type == null ? '' : ' (${libellesTypesBatiment[b.type] ?? b.type})'} — ${_codesCages(b)}',
                style: style),
          if (couleurs.isNotEmpty) const SizedBox(height: 6),
          for (final c in couleurs)
            Row(children: [
              CircleAvatar(radius: 7, backgroundColor: couleurHex(c.hex)),
              const SizedBox(width: 8),
              Expanded(child: Text('${c.nom.trim()} → ${races[c.raceId] ?? '?'}', style: style)),
            ]),
        ]),
      ),
      const SizedBox(height: 12),
      BandeauInfo(
        couleur: ajoutOrganisation ? t.accent : couleurV2(context, TonV2.terre),
        icone: ajoutOrganisation ? Icons.check_circle_outline : Icons.verified_user_outlined,
        texte: ajoutOrganisation
            ? 'La ferme est ajoutée à votre organisation et s\'ouvre tout de suite.'
            : 'Votre ferme sera vérifiée par l\'équipe LEPUS avant d\'être ouverte. '
                'Vous recevrez une notification ; vous pourrez déjà donner le code de la ferme à votre personnel.',
      ),
    ]);
  }
}

/// Code de la ferme en grands caractères, avec copie.
class _CodeFerme extends StatelessWidget {
  const _CodeFerme({required this.code});
  final String code;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        SelectableText('${code.substring(0, 3)} ${code.substring(3)}',
            style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700, letterSpacing: 3, color: context.tons.accent)),
        IconButton(
          tooltip: tr('Copier'),
          icon: const Icon(Icons.copy),
          onPressed: () {
            Clipboard.setData(ClipboardData(text: code));
            afficherMessage(context, 'Code copié.');
          },
        ),
      ]);
}
