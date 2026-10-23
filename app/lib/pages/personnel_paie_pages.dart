// Écrans Personnel (fiches et comptes) et Paie (bulletins, avances).
import 'package:flutter/material.dart' hide Text, InputDecoration;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/session.dart';
import '../app/theme.dart';
import '../data/depots.dart';
import '../data/elevage.dart';
import '../data/finances.dart';
import '../data/modeles.dart';
import '../data/personnel_paie.dart';
import '../data/regroupement.dart';
import '../data/reproduction.dart';
import '../widgets/etats.dart';
import '../widgets/formulaires_personnel_paie.dart';
import '../widgets/liens.dart';
import '../widgets/defilant.dart';
import '../widgets/demandes_adhesion.dart';
import '../widgets/lepus_ui.dart';
import '../i18n/i18n.dart';

List<T> _donnees<T>(AsyncValue<List<T>> v) => v.maybeWhen(data: (l) => l, orElse: () => <T>[]);

Map<String, String> _libelles(WidgetRef ref, String liste) => ref.watch(listesProvider).maybeWhen(
    data: (m) => {for (final v in m[liste] ?? const <ValeurListe>[]) v.code: v.libelle}, orElse: () => const {});

// =====================================================================
// PERSONNEL
// =====================================================================

class PersonnelPage extends ConsumerStatefulWidget {
  const PersonnelPage({super.key});

  @override
  ConsumerState<PersonnelPage> createState() => _PersonnelPageState();
}

class _PersonnelPageState extends ConsumerState<PersonnelPage> {
  String _vue = 'personnel';

  /// Supprimer une fiche : motif obligatoire ; si la personne a un compte, son accès peut être retiré.
  /// Une fiche avec un historique ne se supprime pas : on propose d'enregistrer son départ.
  Future<void> _supprimer(BuildContext context, String fermeId, FichePersonnel f) async {
    final motif = TextEditingController();
    var retirerAcces = f.compteRelie;
    final confirme = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, majDialogue) => AlertDialog(
          title: Text('Supprimer la fiche de ${f.nomComplet} ?'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('À utiliser pour une fiche saisie par erreur. Si la personne a quitté la ferme, '
                'enregistrez plutôt son départ (Modifier › date de fin) : son historique reste juste.'),
            const SizedBox(height: 14),
            TextField(
              controller: motif,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Motif', hintText: 'ex. Saisie en double'),
            ),
            if (f.compteRelie)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: retirerAcces,
                onChanged: (v) => majDialogue(() => retirerAcces = v ?? false),
                title: const Text('Retirer aussi son accès à l\'application'),
              ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annuler')),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: couleurV2(context, TonV2.rouge)),
              onPressed: () {
                if (motif.text.trim().isEmpty) return;
                Navigator.pop(context, true);
              },
              child: const Text('Supprimer'),
            ),
          ],
        ),
      ),
    );
    if (confirme != true || !context.mounted) return;
    try {
      await supprimerPersonnel(ref.read(supabaseProvider),
          operationId: nouvelleOperation(),
          fermeId: fermeId,
          personnelId: f.id,
          motif: motif.text.trim(),
          retirerAcces: retirerAcces);
      rafraichirPersonnel(ref, fermeId);
      if (context.mounted) afficherMessage(context, 'Fiche de ${f.nomComplet} supprimée.');
    } catch (e) {
      if (!context.mounted) return;
      final texte = messageLisible(e);
      if (texte.contains('historique')) {
        // Fiche utilisée : on propose directement d'enregistrer le départ
        final depart = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Suppression impossible'),
            content: Text(texte),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Fermer')),
              FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Enregistrer son départ')),
            ],
          ),
        );
        if (depart == true && context.mounted) await ouvrirFichePersonnel(context, fiche: f);
      } else {
        afficherMessage(context, texte, erreur: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ferme = ref.watch(sessionProvider).ferme;
    if (ferme == null) return const SizedBox.shrink();
    final personnel = ref.watch(personnelProvider(ferme.id));
    final membres = _donnees(ref.watch(membresProvider(ferme.id)));
    final fonctions = _libelles(ref, 'fonction_personnel');
    final contrats = _libelles(ref, 'type_contrat');
    final role = ferme.role;
    final modifiable = peutGererPersonnel(role) || peutGererPaie(role);

    return personnel.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => EtatErreur(erreur: e, reessayer: () => ref.invalidate(personnelProvider(ferme.id))),
      data: (fiches) {
        final actifs = fiches.where((f) => f.actif).length;
        return RefreshIndicator(
          onRefresh: () async => rafraichirPersonnel(ref, ferme.id),
          child: ListView(
            padding: EdgeInsets.fromLTRB(margeContenu(context), 0, margeContenu(context), 28),
            children: [
              BandeauRubrique(
                image: 'assets/images/tablette.jpg',
                surtitre: 'Équipe de la ferme',
                titre: '$actifs personne${actifs > 1 ? 's' : ''}',
                ligne: '${membres.where((m) => m.actif).length} compte${membres.where((m) => m.actif).length > 1 ? 's' : ''} de l\'application',
                chiffres: [
                  ('$actifs', 'personnes actives'),
                  ('${fiches.length - actifs}', 'parties'),
                  ('${membres.where((m) => m.actif).length}', 'comptes actifs'),
                ],
              ),
              DemandesAdhesionCarte(ferme: ferme),
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Wrap(spacing: 8, runSpacing: 8, children: [
                  if (peutGererPersonnel(role))
                    FilledButton.icon(
                        onPressed: () => ouvrirFichePersonnel(context), icon: const Icon(Icons.person_add), label: const Text('Nouvelle fiche')),
                  if (peutGererComptes(role))
                    OutlinedButton.icon(
                        onPressed: () => ouvrirAjoutMembre(context), icon: const Icon(Icons.key), label: const Text('Ajouter un compte')),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(0, 14, 0, 10),
                child: Defilant(child: SegmentedButton<String>(
                  segments: [
                    ButtonSegment(value: 'personnel', label: Text('Personnel ($actifs)')),
                    ButtonSegment(value: 'comptes', label: Text('Comptes de l\'application (${membres.where((m) => m.actif).length})')),
                  ],
                  selected: {_vue},
                  onSelectionChanged: (s) => setState(() => _vue = s.first),
                )),
              ),
              if (_vue == 'personnel') ...[
                if (fiches.isEmpty) const EtatVide(icone: Icons.badge, message: 'Aucune fiche du personnel.'),
                for (final f in fiches)
                  Card(
                    margin: const EdgeInsets.symmetric(vertical: 4),
                    child: ListTile(
                      enabled: f.actif || modifiable,
                      leading: CircleAvatar(child: Text(f.prenom.isEmpty ? '?' : f.prenom[0].toUpperCase())),
                      title: Text(f.nomComplet, style: f.actif ? null : TextStyle(color: Theme.of(context).colorScheme.outline)),
                      subtitle: Text([
                        fonctions[f.fonction] ?? f.fonction,
                        contrats[f.contrat] ?? f.contrat,
                        ?f.telephone,
                        if (f.salaire != null) montantTexte(f.salaire!),
                        if (!f.actif) 'parti(e) le ${dateFr(f.dateFin)}',
                      ].join(' · ')),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        if (f.compteRelie) Tooltip(message: tr('Relié à un compte de l\'application'), child: const Icon(Icons.link)),
                        if (modifiable)
                          PopupMenuButton<String>(
                            tooltip: tr('Actions'),
                            onSelected: (choix) => switch (choix) {
                              'modifier' => ouvrirFichePersonnel(context, fiche: f),
                              _ => _supprimer(context, ferme.id, f),
                            },
                            itemBuilder: (_) => [
                              const PopupMenuItem(value: 'modifier', child: ListTile(leading: Icon(Icons.edit_outlined), title: Text('Modifier'))),
                              if (peutGererPersonnel(role))
                                PopupMenuItem(
                                  value: 'supprimer',
                                  child: ListTile(
                                    leading: Icon(Icons.delete_outline, color: couleurV2(context, TonV2.rouge)),
                                    title: Text('Supprimer', style: TextStyle(color: couleurV2(context, TonV2.rouge))),
                                  ),
                                ),
                            ],
                          ),
                      ]),
                      onTap: modifiable ? () => ouvrirFichePersonnel(context, fiche: f) : null,
                    ),
                  ),
              ] else ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Text('Les comptes servent à se connecter. Chaque compte a un rôle qui décide de ce qu\'il voit et peut saisir.',
                      style: TextStyle(color: Theme.of(context).colorScheme.outline)),
                ),
                for (final m in membres)
                  Card(
                    margin: const EdgeInsets.symmetric(vertical: 4),
                    child: ListTile(
                      leading: Icon(m.actif ? Icons.account_circle : Icons.no_accounts,
                          color: m.actif ? Theme.of(context).colorScheme.primary : Theme.of(context).colorScheme.outline),
                      title: Text(m.nomComplet),
                      subtitle: Text([
                        libellesRoles[m.role] ?? m.role,
                        ?m.email,
                        if (!m.actif) 'accès retiré',
                      ].join(' · ')),
                      trailing: peutGererComptes(role) ? const Icon(Icons.edit_outlined) : null,
                      onTap: peutGererComptes(role) ? () => ouvrirRoleMembre(context, m) : null,
                    ),
                  ),
              ],
            ],
          ),
        );
      },
    );
  }
}

// =====================================================================
// PAIE
// =====================================================================

class PaiePage extends ConsumerStatefulWidget {
  const PaiePage({super.key});

  @override
  ConsumerState<PaiePage> createState() => _PaiePageState();
}

class _PaiePageState extends ConsumerState<PaiePage> {
  DateTime _mois = moisDe(DateTime.now());

  @override
  Widget build(BuildContext context) {
    final ferme = ref.watch(sessionProvider).ferme;
    if (ferme == null) return const SizedBox.shrink();
    final bulletins = ref.watch(bulletinsProvider(ferme.id));
    final personnel = _donnees(ref.watch(personnelProvider(ferme.id)));
    final avances = _donnees(ref.watch(avancesProvider(ferme.id))).where((a) => a.reste > 0).toList();
    final courant = moisDe(DateTime.now());

    return bulletins.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => EtatErreur(erreur: e, reessayer: () => ref.invalidate(bulletinsProvider(ferme.id))),
      data: (tous) {
        final duMois = tous.where((b) => memeMois(b.debut, _mois)).toList();
        // Personnes à payer ce mois : actives avec un salaire, ou ayant déjà un bulletin du mois
        final personnes = personnel
            .where((p) => (p.actif && p.salaire != null && !p.dateDebut.isAfter(DateTime(_mois.year, _mois.month + 1, 0))) ||
                duMois.any((b) => b.personnelId == p.id))
            .toList();
        final sansSalaire = personnel.where((p) => p.actif && p.salaire == null).toList();
        final masse = duMois.fold<double>(0, (s, b) => s + b.net);
        final paye = duMois.fold<double>(0, (s, b) => s + b.paye);
        final aPayerAncien = tous.where((b) => b.aPayer && !memeMois(b.debut, _mois)).toList();
        return RefreshIndicator(
          onRefresh: () async => rafraichirPersonnel(ref, ferme.id),
          child: ListView(
            padding: EdgeInsets.fromLTRB(margeContenu(context), 0, margeContenu(context), 28),
            children: [
              BandeauRubrique(
                image: 'assets/images/bureau.jpg',
                alignementPhoto: const Alignment(-0.2, 0),
                surtitre: 'Paie · ${moisTexte(_mois).toLowerCase()}',
                titre: montantTexte(masse),
                ligne: 'Payé ${montantTexte(paye)} · reste ${montantTexte(masse - paye)}',
                chiffres: [
                  ('${duMois.length}/${personnes.length}', 'bulletins du mois'),
                  (montantTexte(masse - paye), 'reste à payer'),
                  ('${avances.length}', 'avances à déduire'),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Wrap(children: [
                  OutlinedButton.icon(onPressed: () => ouvrirAvance(context), icon: const Icon(Icons.request_quote_outlined), label: const Text('Avance sur salaire')),
                ]),
              ),
              const SizedBox(height: 8),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                IconButton(
                    tooltip: tr('Mois précédent'),
                    onPressed: () => setState(() => _mois = DateTime(_mois.year, _mois.month - 1)),
                    icon: const Icon(Icons.chevron_left)),
                SizedBox(width: 170, child: Text(moisTexte(_mois), textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium)),
                IconButton(
                    tooltip: tr('Mois suivant'),
                    onPressed: _mois.isBefore(courant) ? () => setState(() => _mois = DateTime(_mois.year, _mois.month + 1)) : null,
                    icon: const Icon(Icons.chevron_right)),
              ]),
              Card(
                margin: EdgeInsets.zero,
                child: ListTile(
                  title: Text('Net à payer du mois : ${montantTexte(masse)}'),
                  subtitle: Text('Payé ${montantTexte(paye)} · reste ${montantTexte(masse - paye)} · '
                      '${duMois.length} bulletin${duMois.length > 1 ? 's' : ''} sur ${personnes.length} personne${personnes.length > 1 ? 's' : ''}'),
                ),
              ),
              const SizedBox(height: 8),
              if (personnes.isEmpty)
                const EtatVide(icone: Icons.payments, message: 'Aucune personne avec un salaire. Fixez les salaires dans Personnel.'),
              for (final p in personnes) _LignePaie(personne: p, mois: _mois, bulletin: bulletinDuMois(tous, p.id, _mois)),
              if (sansSalaire.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                  child: Text('Sans salaire enregistré : ${sansSalaire.map((p) => p.nomComplet).join(', ')}.',
                      style: TextStyle(color: Theme.of(context).colorScheme.outline)),
                ),
              if (aPayerAncien.isNotEmpty) ...[
                _Titre('Bulletins des mois précédents à payer', couleur: couleurV2(context, TonV2.terre)),
                for (final b in aPayerAncien)
                  Card(
                    margin: const EdgeInsets.symmetric(vertical: 4),
                    child: ListTile(
                      title: Text('${b.personnelNom} · ${moisTexte(b.debut)}'),
                      subtitle: Text('${b.code} · reste ${montantTexte(b.reste)}'),
                      trailing: FilledButton.tonal(onPressed: () => ouvrirPaiementSalaire(context, b), child: const Text('Payer')),
                      onTap: () => _detailBulletin(context, b),
                    ),
                  ),
              ],
              if (avances.isNotEmpty) ...[
                const _Titre('Avances à déduire'),
                for (final a in avances)
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.request_quote_outlined),
                    title: Text('${a.personnelNom} · ${montantTexte(a.reste)} restent à déduire'),
                    subtitle: Text('Avance de ${montantTexte(a.montant)} le ${dateFr(a.date)}'),
                  ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _Titre extends StatelessWidget {
  const _Titre(this.texte, {this.couleur});
  final String texte;
  final Color? couleur;

  @override
  Widget build(BuildContext context) {
    // Titre v2 en deux tons : premier mot, puis la suite en vert (ou dans la couleur donnée)
    final texte = traduire(this.texte); // traduit avant d'être coupé en deux tons
    final i = texte.indexOf(' ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 20, 2, 10),
      child: Text.rich(
        TextSpan(children: [
          TextSpan(text: i < 0 ? texte : '${texte.substring(0, i)} '),
          if (i >= 0) TextSpan(text: texte.substring(i + 1), style: TextStyle(color: couleur ?? context.tons.accent)),
        ]),
        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600, letterSpacing: -0.3),
      ),
    );
  }
}

/// Une personne et son bulletin du mois, avec l'action suivante.
class _LignePaie extends ConsumerWidget {
  const _LignePaie({required this.personne, required this.mois, this.bulletin});
  final FichePersonnel personne;
  final DateTime mois;
  final BulletinVue? bulletin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final b = bulletin;
    final p = personne;
    final (icone, couleur) = switch (b?.statut) {
      null => (Icons.radio_button_unchecked, Theme.of(context).colorScheme.outline),
      'brouillon' => (Icons.edit_note, couleurAttention),
      'paye' => (Icons.check_circle, couleurSucces),
      _ => (Icons.payments_outlined, couleurAttention),
    };
    final Widget? action = switch (b?.statut) {
      null => FilledButton.tonal(onPressed: () => ouvrirBulletin(context, personne: p, mois: mois), child: const Text('Préparer')),
      'brouillon' => FilledButton(onPressed: () => _valider(context, ref, b!), child: const Text('Valider')),
      'paye' => null,
      _ => FilledButton.tonal(onPressed: () => ouvrirPaiementSalaire(context, b!), child: const Text('Payer')),
    };
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: ListTile(
        leading: Icon(icone, color: couleur),
        title: Text(p.nomComplet),
        subtitle: Text(b == null
            ? 'Pas encore de bulletin · salaire ${p.salaire == null ? '?' : montantTexte(p.salaire!)}'
            : '${b.code} · ${libellesStatutsBulletin[b.statut]} · net ${montantTexte(b.net)}'
                '${b.paye > 0 && b.reste > 0 ? ' · reste ${montantTexte(b.reste)}' : ''}'),
        trailing: action,
        onTap: b == null ? null : () => _detailBulletin(context, b),
      ),
    );
  }
}

Future<void> _valider(BuildContext context, WidgetRef ref, BulletinVue b) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('Valider ${b.code} ?'),
      content: Text('${b.personnelNom} · net à payer ${montantTexte(b.net)}.\n\n'
          'Une fois validé, le bulletin ne peut plus être modifié. Il pourra être payé et imprimé.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annuler')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Valider')),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  try {
    final ferme = ref.read(sessionProvider).ferme!;
    await validerBulletin(ref.read(supabaseProvider), operationId: nouvelleOperation(), bulletinId: b.id);
    rafraichirPersonnel(ref, ferme.id);
    if (context.mounted) afficherMessage(context, 'Bulletin ${b.code} validé : il peut être payé.');
  } catch (e) {
    if (context.mounted) afficherMessage(context, messageLisible(e), erreur: true);
  }
}

Future<void> _detailBulletin(BuildContext context, BulletinVue b) => showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true, // au-dessus de la barre du bas
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        maxChildSize: 0.95,
        builder: (context, defilement) => _DetailBulletin(bulletin: b, defilement: defilement),
      ),
    );

class _DetailBulletin extends ConsumerWidget {
  const _DetailBulletin({required this.bulletin, required this.defilement});
  final BulletinVue bulletin;
  final ScrollController defilement;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ferme = ref.watch(sessionProvider).ferme!;
    final b = _donnees(ref.watch(bulletinsProvider(ferme.id))).where((x) => x.id == bulletin.id).firstOrNull ?? bulletin;
    final lignes = _donnees(ref.watch(lignesPaieProvider(b.id)));
    final paiements = _donnees(ref.watch(paiementsSalaireProvider(b.id)));
    final personne = _donnees(ref.watch(personnelProvider(ferme.id))).where((p) => p.id == b.personnelId).firstOrNull;
    final modes = _libelles(ref, 'mode_paiement');
    return ListView(
      controller: defilement,
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        ListTile(
          title: Text('${b.code} · ${b.personnelNom}', style: Theme.of(context).textTheme.titleLarge),
          subtitle: Text('${dateFr(b.debut)} au ${dateFr(b.fin)} · ${libellesStatutsBulletin[b.statut]}'),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            if (b.brouillon && personne != null) ...[
              OutlinedButton.icon(
                  onPressed: () => ouvrirBulletin(context, personne: personne, mois: b.debut, existant: b),
                  icon: const Icon(Icons.edit),
                  label: const Text('Corriger')),
              FilledButton.icon(onPressed: () => _valider(context, ref, b), icon: const Icon(Icons.verified), label: const Text('Valider')),
            ],
            if (b.aPayer)
              FilledButton.icon(
                  onPressed: () => ouvrirPaiementSalaire(context, b), icon: const Icon(Icons.payments), label: Text('Payer ${montantTexte(b.reste)}')),
            if (!b.brouillon)
              OutlinedButton.icon(onPressed: () => _pdf(context, ref, b), icon: const Icon(Icons.picture_as_pdf), label: const Text('Bulletin PDF')),
          ]),
        ),
        const SizedBox(height: 8),
        ListTile(dense: true, title: const Text('Salaire de base'), trailing: Text(montantTexte(b.salaireBase))),
        for (final l in lignes)
          ListTile(
            dense: true,
            title: Text(l.libelle),
            subtitle: Text(libellesTypesPaie[l.type] ?? l.type),
            trailing: Text(montantTexte(l.montant), style: TextStyle(color: l.montant < 0 ? couleurCritique : null)),
          ),
        ListTile(
          title: const Text('Net à payer'),
          trailing: Text(montantTexte(b.net), style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
        ),
        if (paiements.isNotEmpty) const _Titre('Paiements'),
        for (final p in paiements)
          ListTile(
            dense: true,
            leading: const Icon(Icons.payments_outlined),
            title: Text(montantTexte(p.montant)),
            subtitle: Text([dateFr(p.date), modes[p.mode] ?? p.mode, ?p.reference].join(' · ')),
          ),
      ],
    );
  }
}

/// Bulletin PDF : la fonction serveur renvoie un lien valable 1 heure, ouvert dans le navigateur.
Future<void> _pdf(BuildContext context, WidgetRef ref, BulletinVue b) async {
  afficherMessage(context, 'Préparation du bulletin PDF…');
  try {
    final url = await lienBulletinPdf(ref.read(supabaseProvider), b.id);
    if (context.mounted) await ouvrirLien(context, url, titre: 'Bulletin ${b.code}');
  } catch (e) {
    if (context.mounted) afficherMessage(context, 'PDF impossible : ${messageFonction(e)}', erreur: true);
  }
}
