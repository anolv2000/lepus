// Propriétaire et administrateur : demandes d'adhésion reçues, et code de la ferme à donner au personnel.
import 'package:flutter/material.dart' hide Text, InputDecoration;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../app/session.dart';
import '../app/theme.dart';
import '../data/comptes.dart';
import '../data/modeles.dart';
import '../data/personnel_paie.dart';
import '../data/regroupement.dart';
import 'etats.dart';
import 'lepus_ui.dart';
import '../i18n/i18n.dart';

DateFormat get _date => formatDate('d MMM à HH:mm', "MMM d 'at' HH:mm");

/// Demandes en attente (rien n'est affiché s'il n'y en a pas).
class DemandesAdhesionCarte extends ConsumerWidget {
  const DemandesAdhesionCarte({super.key, required this.ferme});
  final MaFerme ferme;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!peutGererComptes(ferme.role)) return const SizedBox.shrink();
    final demandes = ref.watch(demandesRecuesProvider(ferme.id));
    return demandes.maybeWhen(
      data: (liste) => liste.isEmpty
          ? const SizedBox.shrink()
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              TitreSection('Demandes à traiter (${liste.length})'),
              GrilleAdaptative(children: [for (final d in liste) _LigneDemandeRecue(ferme: ferme, demande: d)]),
            ]),
      orElse: () => const SizedBox.shrink(),
    );
  }
}

class _LigneDemandeRecue extends ConsumerWidget {
  const _LigneDemandeRecue({required this.ferme, required this.demande});
  final MaFerme ferme;
  final DemandeRecue demande;

  Future<void> _accepter(BuildContext context, WidgetRef ref) async {
    final role = await showDialog<String>(
      context: context,
      builder: (_) => _DialogueRole(demande: demande, roleCourant: ferme.role),
    );
    if (role == null || !context.mounted) return;
    await _traiter(context, ref, true, role: role);
  }

  Future<void> _refuser(BuildContext context, WidgetRef ref) async {
    final controle = TextEditingController();
    final motif = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Refuser la demande de ${demande.nomComplet}'),
        content: TextField(
          controller: controle,
          autofocus: true,
          maxLines: 2,
          decoration: const InputDecoration(labelText: 'Motif (facultatif, envoyé à la personne)'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(context, controle.text.trim()), child: const Text('Refuser')),
        ],
      ),
    );
    if (motif == null || !context.mounted) return;
    await _traiter(context, ref, false, motif: motif.isEmpty ? null : motif);
  }

  Future<void> _traiter(BuildContext context, WidgetRef ref, bool accepter, {String? role, String? motif}) async {
    try {
      await traiterDemande(ref.read(supabaseProvider),
          fermeId: ferme.id, demandeId: demande.id, accepter: accepter, role: role, motif: motif);
      ref.invalidate(demandesRecuesProvider(ferme.id));
      rafraichirPersonnel(ref, ferme.id);
      if (context.mounted) {
        afficherMessage(context,
            accepter ? '${demande.nomComplet} a rejoint la ferme (${libellesRoles[role] ?? role}).' : 'Demande refusée.');
      }
    } catch (e) {
      if (context.mounted) afficherMessage(context, messageLisible(e), erreur: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = demande;
    final t = context.tons;
    return CarteVerre(
      surbrillance: true,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          AvatarInitiales(texte: d.nomComplet),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(d.nomComplet, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              Text('demande : ${libellesRoles[d.role] ?? d.role}', style: TextStyle(color: t.accent, fontWeight: FontWeight.w600)),
            ]),
          ),
        ]),
        const SizedBox(height: 8),
        Text(
          [
            ?d.email,
            ?d.telephone,
            'Envoyée le ${_date.format(d.creeLe)}',
            if (!d.emailConfirme) 'E-mail pas encore confirmé',
          ].join(' · '),
          style: TextStyle(fontSize: 12.5, height: 1.4, color: t.texteDiscret),
        ),
        if (d.message != null) ...[
          const SizedBox(height: 6),
          Text('« ${d.message} »', style: TextStyle(fontStyle: FontStyle.italic, color: t.texteDoux)),
        ],
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.icon(onPressed: () => _accepter(context, ref), icon: const Icon(Icons.check), label: const Text('Accepter')),
          OutlinedButton.icon(onPressed: () => _refuser(context, ref), icon: const Icon(Icons.close), label: const Text('Refuser')),
        ]),
      ]),
    );
  }
}

/// Rôle attribué à l'acceptation (celui demandé par défaut).
class _DialogueRole extends StatefulWidget {
  const _DialogueRole({required this.demande, required this.roleCourant});
  final DemandeRecue demande;
  final String roleCourant;

  @override
  State<_DialogueRole> createState() => _DialogueRoleState();
}

class _DialogueRoleState extends State<_DialogueRole> {
  late String _role = widget.demande.role;

  @override
  Widget build(BuildContext context) {
    // Seul un propriétaire peut nommer un autre propriétaire
    final roles = [
      for (final r in libellesRoles.keys)
        if (r != 'proprietaire' || widget.roleCourant == 'proprietaire') r,
    ];
    return AlertDialog(
      title: Text('Accepter ${widget.demande.nomComplet}'),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        DropdownButtonFormField<String>(
          initialValue: _role,
          isExpanded: true,
          decoration: InputDecoration(labelText: 'Rôle dans la ferme', helperText: aidesRoles[_role], helperMaxLines: 2),
          items: [for (final r in roles) DropdownMenuItem(value: r, child: Text(libellesRoles[r] ?? r))],
          onChanged: (r) => setState(() => _role = r ?? _role),
        ),
        if (_role != widget.demande.role)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text('Rôle demandé : ${libellesRoles[widget.demande.role]}',
                style: TextStyle(fontSize: 12, color: context.tons.texteDiscret)),
          ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
        FilledButton(onPressed: () => Navigator.pop(context, _role), child: const Text('Accepter')),
      ],
    );
  }
}

/// Code de la ferme (propriétaire et administrateur) : copie, nouveau code.
class CodeFermeCarte extends ConsumerWidget {
  const CodeFermeCarte({super.key, required this.ferme});
  final MaFerme ferme;

  Future<void> _nouveau(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Nouveau code ?'),
        content: const Text('L\'ancien code ne fonctionnera plus. Les demandes déjà envoyées restent valables.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Changer le code')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await nouveauCodeFerme(ref.read(supabaseProvider), ferme.id);
      ref.invalidate(codeFermeProvider(ferme.id));
    } catch (e) {
      if (context.mounted) afficherMessage(context, messageLisible(e), erreur: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!peutGererComptes(ferme.role)) return const SizedBox.shrink();
    final t = context.tons;
    final code = ref.watch(codeFermeProvider(ferme.id));
    return CarteVerre(
      child: Row(children: [
        BulleIcone(icone: Icons.key),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Code de la ferme', style: TextStyle(fontSize: 12.5, color: t.texteDiscret)),
            const SizedBox(height: 2),
            switch (code) {
              AsyncData(:final value) => SelectableText('${value.substring(0, 3)} ${value.substring(3)}',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: 2.5, color: t.accent)),
              AsyncError() => Text('Indisponible', style: TextStyle(color: t.texteDiscret)),
              _ => const SizedBox(height: 26, width: 26, child: CircularProgressIndicator(strokeWidth: 2)),
            },
            const SizedBox(height: 2),
            Text('À donner à votre personnel pour « Créer un compte › Je rejoins une ferme ».',
                style: TextStyle(fontSize: 12, color: t.texteDiscret)),
          ]),
        ),
        if (code case AsyncData(:final value))
          IconButton(
            tooltip: tr('Copier'),
            icon: const Icon(Icons.copy),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: value));
              afficherMessage(context, 'Code copié.');
            },
          ),
        IconButton(tooltip: tr('Nouveau code'), icon: const Icon(Icons.autorenew), onPressed: () => _nouveau(context, ref)),
      ]),
    );
  }
}
