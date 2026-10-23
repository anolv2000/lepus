// « Mes fermes » : fermes ouvertes, fermes en attente de validation, demandes d'adhésion,
// et pour les administrateurs LEPUS, les nouvelles fermes à valider.
import 'package:flutter/material.dart' hide Text, InputDecoration;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../app/session.dart';
import '../app/theme.dart';
import '../data/comptes.dart';
import '../data/modeles.dart';
import '../data/regroupement.dart';
import '../widgets/choix_ferme.dart';
import '../widgets/etats.dart';
import '../widgets/lepus_ui.dart';
import '../widgets/logo_ferme.dart';
import '../i18n/i18n.dart';

DateFormat get _date => formatDate('d MMM yyyy', 'MMM d, yyyy');

class FermesPage extends ConsumerStatefulWidget {
  const FermesPage({super.key});

  @override
  ConsumerState<FermesPage> createState() => _FermesPageState();
}

class _FermesPageState extends ConsumerState<FermesPage> {
  bool _automatique = false; // ouverture directe ou assistant : une seule fois

  void _ouvrir(MaFerme f) {
    ref.read(sessionProvider).choisirFerme(f);
    context.go('/accueil');
  }

  /// Une seule ferme ouverte et rien d'autre à voir : on l'ouvre. Compte « Je crée ma ferme » sans rien : l'assistant.
  void _actionAutomatique(MonCompte c) {
    if (_automatique || ref.read(sessionProvider).ferme != null) return;
    _automatique = true;
    final actives = c.fermes.where((f) => f.active).toList();
    final autres = c.fermes.length > actives.length || c.demandes.any((d) => d.statut == 'en_attente') || c.adminLepus;
    final intention = ref.read(sessionProvider).utilisateur?.userMetadata?['intention'];
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (actives.length == 1 && !autres) {
        _ouvrir(actives.first.ferme);
      } else if (c.fermes.isEmpty && c.demandes.isEmpty && intention == 'creer') {
        context.push('/fermes/nouvelle');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    final compte = ref.watch(monCompteProvider);
    final marge = margeContenu(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Mes fermes'),
        actions: [
          IconButton(tooltip: tr('Actualiser'), icon: const Icon(Icons.refresh), onPressed: () => rafraichirCompte(ref)),
          IconButton(tooltip: tr('Se déconnecter'), icon: const Icon(Icons.logout), onPressed: () => session.deconnecter()),
        ],
      ),
      body: compte.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => EtatErreur(erreur: e, reessayer: () => rafraichirCompte(ref)),
        data: (c) {
          _actionAutomatique(c);
          final actives = c.fermes.where((f) => f.active).toList();
          final enAttente = c.fermes.where((f) => !f.active).toList();
          final rien = c.fermes.isEmpty && c.demandes.isEmpty;
          return RefreshIndicator(
            onRefresh: () async => rafraichirCompte(ref),
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: ListView(
                  padding: EdgeInsets.fromLTRB(marge, 8, marge, 32),
                  children: [
                    if (c.adminLepus) const _FermesAValider(),
                    if (rien)
                      BandeauInfo(
                        couleur: context.tons.accent,
                        icone: Icons.waving_hand_outlined,
                        texte: 'Bienvenue sur LEPUS. Rejoignez la ferme où vous travaillez (le propriétaire vous donne '
                            'son code), ou créez votre propre ferme.',
                      ),
                    if (actives.isNotEmpty) ...[
                      const TitreSection('Mes fermes'),
                      GrilleAdaptative(children: [
                        for (final f in actives)
                          LigneV2(
                          icone: Icons.agriculture,
                          image: imageLogo(ref, f.ferme.logo),
                          titre: f.ferme.nom,
                          sousTitre: [f.ferme.localite, f.ferme.libelleRole].whereType<String>().join(' · '),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => _ouvrir(f.ferme),
                        ),
                      ]),
                    ],
                    if (enAttente.isNotEmpty) ...[
                      const TitreSection('Fermes créées'),
                      GrilleAdaptative(largeurMin: 10000, children: [
                        for (final f in enAttente)
                          LigneV2(
                          icone: f.statut == 'refusee' ? Icons.block : Icons.hourglass_top,
                          image: imageLogo(ref, f.ferme.logo),
                          couleur: couleurV2(context, f.statut == 'refusee' ? TonV2.rouge : TonV2.terre),
                          titre: f.ferme.nom,
                          sousTitre: f.statut == 'refusee'
                              ? 'Refusée par LEPUS${f.motifRefus == null ? '' : ' : ${f.motifRefus}'}'
                              : 'En attente de validation par l\'équipe LEPUS. Vous serez prévenu dès qu\'elle est ouverte.',
                          trailing: PastilleStatut(
                            texte: f.statut == 'refusee' ? 'Refusée' : 'En attente',
                            couleur: couleurV2(context, f.statut == 'refusee' ? TonV2.rouge : TonV2.terre),
                          ),
                        ),
                      ]),
                    ],
                    if (c.demandes.isNotEmpty) ...[
                      const TitreSection('Mes demandes'),
                      GrilleAdaptative(largeurMin: 10000, children: [for (final d in c.demandes) _LigneDemande(demande: d)]),
                    ],
                    const SizedBox(height: 18),
                    ActionsRubrique(children: [
                      FilledButton.icon(
                        icon: const Icon(Icons.group_add_outlined),
                        label: const Text('Rejoindre une ferme'),
                        onPressed: () => _rejoindre(context),
                      ),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.add),
                        label: const Text('Créer une ferme'),
                        onPressed: () => context.push('/fermes/nouvelle'),
                      ),
                    ]),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _rejoindre(BuildContext context) async {
    final envoyee = await showDialog<bool>(context: context, builder: (_) => const _DialogueRejoindre());
    if (envoyee == true && context.mounted) {
      rafraichirCompte(ref);
      afficherMessage(context, 'Demande envoyée : vous serez prévenu dès que le propriétaire l\'aura acceptée.');
    }
  }
}

class _LigneDemande extends ConsumerWidget {
  const _LigneDemande({required this.demande});
  final MaDemande demande;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = demande;
    final refusee = d.statut == 'refusee';
    final couleur = couleurV2(context, refusee ? TonV2.rouge : TonV2.terre);
    return LigneV2(
      icone: refusee ? Icons.cancel_outlined : Icons.schedule_send,
      couleur: couleur,
      titre: d.fermeLocalite == null ? d.fermeNom : '${d.fermeNom} · ${d.fermeLocalite}',
      sousTitre: refusee
          ? 'Demande refusée${d.motifRefus == null ? '' : ' : ${d.motifRefus}'}'
          : '${libellesRoles[d.role] ?? d.role} · envoyée le ${_date.format(d.creeLe)} · en attente du propriétaire',
      trailing: refusee
          ? PastilleStatut(texte: 'Refusée', couleur: couleur)
          : TextButton(
              onPressed: () async {
                try {
                  await annulerDemande(ref.read(supabaseProvider), d.id);
                  rafraichirCompte(ref);
                } catch (e) {
                  if (context.mounted) afficherMessage(context, messageLisible(e), erreur: true);
                }
              },
              child: const Text('Annuler'),
            ),
    );
  }
}

/// « Rejoindre une ferme » depuis un compte existant : ferme, code, rôle, message.
class _DialogueRejoindre extends ConsumerStatefulWidget {
  const _DialogueRejoindre();

  @override
  ConsumerState<_DialogueRejoindre> createState() => _DialogueRejoindreState();
}

class _DialogueRejoindreState extends ConsumerState<_DialogueRejoindre> {
  final _formulaire = GlobalKey<FormState>();
  final _code = TextEditingController();
  final _message = TextEditingController();
  FermeInscription? _ferme;
  String? _role;
  bool _enCours = false;

  @override
  void dispose() {
    _code.dispose();
    _message.dispose();
    super.dispose();
  }

  Future<void> _envoyer() async {
    if (!_formulaire.currentState!.validate()) return;
    setState(() => _enCours = true);
    try {
      await demanderAdhesion(ref.read(supabaseProvider),
          fermeId: _ferme!.id,
          code: _code.text,
          role: _role!,
          message: _message.text.trim().isEmpty ? null : _message.text.trim());
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) afficherMessage(context, messageLisible(e), erreur: true);
    } finally {
      if (mounted) setState(() => _enCours = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Form(
            key: _formulaire,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Rejoindre une ferme', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 6),
              Text('Le propriétaire reçoit votre demande et choisit d\'accepter ou non.',
                  style: TextStyle(color: context.tons.texteDiscret)),
              const SizedBox(height: 18),
              ChoixFermeInscription(ferme: _ferme, onChoix: (f) => setState(() => _ferme = f)),
              const SizedBox(height: 14),
              TextFormField(
                controller: _code,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(labelText: 'Code de la ferme', helperText: '6 caractères, donnés par le propriétaire'),
                validator: (v) =>
                    (v == null || v.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').length != 6) ? tr('Le code compte 6 caractères') : null,
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                initialValue: _role,
                isExpanded: true,
                decoration: InputDecoration(labelText: 'Votre rôle', helperText: _role == null ? null : aidesRoles[_role]),
                items: [for (final r in rolesDemandables) DropdownMenuItem(value: r, child: Text(libellesRoles[r] ?? r))],
                onChanged: (r) => setState(() => _role = r),
                validator: (r) => r == null ? tr('Choisissez votre rôle') : null,
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _message,
                maxLines: 2,
                maxLength: 300,
                decoration: const InputDecoration(labelText: 'Message (facultatif)'),
              ),
              const SizedBox(height: 16),
              Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                TextButton(onPressed: _enCours ? null : () => Navigator.pop(context), child: const Text('Annuler')),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _enCours ? null : _envoyer,
                  child: _enCours
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Text('Envoyer la demande'),
                ),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Administrateurs LEPUS : nouvelles fermes à valider ou refuser.
class _FermesAValider extends ConsumerWidget {
  const _FermesAValider();

  Future<void> _traiter(BuildContext context, WidgetRef ref, FermeAValider f, bool accepter) async {
    String? motif;
    if (!accepter) {
      motif = await demanderTexte(context, titre: 'Refuser « ${f.nom} »', libelle: 'Motif (envoyé au créateur)');
      if (motif == null || motif.trim().isEmpty) return;
    }
    try {
      await validerFerme(ref.read(supabaseProvider), fermeId: f.id, accepter: accepter, motif: motif);
      rafraichirCompte(ref);
      if (context.mounted) afficherMessage(context, accepter ? 'Ferme « ${f.nom} » validée.' : 'Ferme « ${f.nom} » refusée.');
    } catch (e) {
      if (context.mounted) afficherMessage(context, messageLisible(e), erreur: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final liste = ref.watch(fermesAValiderProvider);
    return liste.maybeWhen(
      data: (fermes) => fermes.isEmpty
          ? const SizedBox.shrink()
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              TitreSection('Fermes à valider (${fermes.length})'),
              for (final f in fermes)
                CarteVerre(
                  marge: const EdgeInsets.only(bottom: 10),
                  surbrillance: true,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      LogoFerme(nom: f.nom, chemin: f.logo, taille: 40),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(f.localite == null ? f.nom : '${f.nom} · ${f.localite}',
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                      ),
                    ]),
                    const SizedBox(height: 4),
                    Text(
                      [
                        if (f.organisation != f.nom) 'Organisation : ${f.organisation}',
                        'Créée le ${_date.format(f.creeLe)}${f.createur == null ? '' : ' par ${f.createur}'}',
                        ?f.email,
                        ?f.telephone,
                        '${f.batiments} bâtiment${f.batiments > 1 ? 's' : ''}, ${f.cages} cage${f.cages > 1 ? 's' : ''}',
                      ].join('\n'),
                      style: TextStyle(height: 1.4, color: context.tons.texteDoux),
                    ),
                    const SizedBox(height: 12),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      FilledButton.icon(
                          onPressed: () => _traiter(context, ref, f, true), icon: const Icon(Icons.check), label: const Text('Valider')),
                      OutlinedButton.icon(
                          onPressed: () => _traiter(context, ref, f, false), icon: const Icon(Icons.close), label: const Text('Refuser')),
                    ]),
                  ]),
                ),
            ]),
      orElse: () => const SizedBox.shrink(),
    );
  }
}

/// Petite boîte de saisie d'un texte (motif de refus…). Renvoie null si annulée.
Future<String?> demanderTexte(BuildContext context, {required String titre, required String libelle}) {
  final controle = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(titre),
      content: TextField(controller: controle, autofocus: true, maxLines: 3, decoration: InputDecoration(labelText: libelle)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
        FilledButton(onPressed: () => Navigator.pop(context, controle.text.trim()), child: const Text('Confirmer')),
      ],
    ),
  );
}
