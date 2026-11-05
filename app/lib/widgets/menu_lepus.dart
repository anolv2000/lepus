import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../app/menu.dart';
import '../app/theme.dart';
import 'lepus_ui.dart';
import '../i18n/i18n.dart';

/// Barre latérale sombre (maquettes v2 « Tablette », « Laptop », « Desktop ») : logo,
/// rubriques par section (Terrain, Gestion, Ferme) et, sur grand écran, l'utilisateur en bas.
/// Elle se pose sur le dégradé vert nuit du cadre (voir [fondCadre]).
class MenuLepus extends StatelessWidget {
  const MenuLepus({
    super.key,
    required this.rubriques,
    required this.routeActive,
    required this.onChoix,
    required this.ferme,
    required this.role,
    this.nbAlertes = 0,
    this.fixe = false,
    this.large = false,
    this.nomUtilisateur,
    this.initiales,
    this.compte,
  });

  final List<Rubrique> rubriques;
  final String routeActive;
  final ValueChanged<Rubrique> onChoix;
  final String ferme;
  final String role;
  final int nbAlertes;
  final bool fixe;

  /// Laptop, desktop : liens plus hauts, utilisateur en bas de la barre.
  final bool large;
  final String? nomUtilisateur;
  final String? initiales;

  /// Menu du compte ouvert depuis le bloc utilisateur (apparence, langue, ferme, déconnexion).
  final Widget Function(Widget enfant)? compte;

  @override
  Widget build(BuildContext context) {
    final haut = MediaQuery.paddingOf(context).top;
    final liens = <Widget>[
      Padding(
        padding: EdgeInsets.fromLTRB(12, (large ? 14 : 26) + haut, 12, 14),
        child: Align(alignment: Alignment.centerLeft, child: LogoCadre(taille: large ? 28 : 26)),
      ),
    ];
    String? section;
    for (final r in rubriques) {
      if (r.section != section) {
        section = r.section;
        liens.add(Padding(
          padding: EdgeInsets.fromLTRB(large ? 14 : 12, large ? 14 : 10, 12, large ? 6 : 4),
          // Barre latérale : « Ferme » pour l'administration (maquettes v2)
          child: Text((section == 'Administration' ? 'Ferme' : section).toUpperCase(),
              style: TextStyle(
                fontSize: large ? 11 : 10,
                letterSpacing: large ? 1 : 1.6,
                fontWeight: FontWeight.w600,
                color: const Color(0x73FFFFFF),
              )),
        ));
      }
      liens.add(_Lien(
        rubrique: r,
        actif: r.route == routeActive,
        badge: r.route == '/alertes' ? nbAlertes : 0,
        large: large,
        onTap: () => onChoix(r),
      ));
    }

    final utilisateur = large && nomUtilisateur != null
        ? _BlocUtilisateur(nom: nomUtilisateur!, role: role, initiales: initiales ?? '?', compte: compte)
        : null;

    return Material(
      type: MaterialType.transparency,
      child: Column(children: [
        Expanded(
          child: ListView(
            padding: EdgeInsets.fromLTRB(large ? 6 : 14, 0, large ? 6 : 14, 16),
            children: liens,
          ),
        ),
        ?utilisateur,
      ]),
    );
  }
}

/// Nom affiché d'une rubrique dans la barre latérale (« Cheptel » pour les reproducteurs).
String libelleLateral(Rubrique r) => r.route == '/reproducteurs' ? 'Cheptel' : r.court;

/// Couleur de l'élément actif posé sur le cadre sombre : vert vif (clair), or (sombre).
Color actifCadre(BuildContext context) => context.estSombre ? orLepus : vertVif;

/// Fond du cadre (barre latérale) : dégradé vert nuit en clair, presque noir en sombre.
BoxDecoration fondCadre(BuildContext context) => BoxDecoration(
      gradient: context.estSombre
          ? const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF1C1A16), Color(0xFF0B0A09)])
          : degradeNuit,
    );

/// Logo « LepuS » blanc posé sur le cadre, avec la feuille vert vif.
class LogoCadre extends StatelessWidget {
  const LogoCadre({super.key, this.taille = 28});

  final double taille;

  @override
  Widget build(BuildContext context) => Semantics(
        label: tr('LEPUS'),
        excludeSemantics: true,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.eco_outlined, size: taille * 0.86, color: actifCadre(context)),
          const SizedBox(width: 9),
          Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text('Lepu',
                  style: TextStyle(
                      fontFamily: policeLepus, fontSize: taille, fontWeight: FontWeight.w600, letterSpacing: -taille * 0.02, height: 1, color: Colors.white)),
              Text('S',
                  style: TextStyle(
                      fontFamily: policeLepus,
                      fontSize: taille,
                      fontWeight: FontWeight.w600,
                      height: 1,
                      color: context.estSombre ? orLepus : const Color(0xFFC9A15E))),
            ],
          ),
        ]),
      );
}

class _Lien extends StatelessWidget {
  const _Lien({required this.rubrique, required this.actif, required this.badge, required this.large, required this.onTap});

  final Rubrique rubrique;
  final bool actif;
  final int badge;
  final bool large;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final vif = actifCadre(context);
    final couleur = actif ? Colors.white : const Color(0xBDFFFFFF);
    final forme = BorderRadius.circular(12);
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Semantics(
        button: true,
        selected: actif,
        child: ClipRRect(
          borderRadius: forme,
          child: Material(
            color: actif ? const Color(0x1AFFFFFF) : Colors.transparent,
            child: InkWell(
              hoverColor: const Color(0x0FFFFFFF),
              onTap: onTap,
              child: Stack(children: [
                // Filet vif à gauche de l'élément actif
                if (actif) Positioned(left: 0, top: 0, bottom: 0, child: Container(width: 3, color: vif)),
                Container(
                  constraints: BoxConstraints(minHeight: large ? 40 : 38),
                  padding: EdgeInsets.symmetric(horizontal: large ? 14 : 12),
                  child: Row(children: [
                    Icon(rubrique.icone, size: 19, color: actif ? vif : const Color(0x99FFFFFF)),
                    SizedBox(width: large ? 12 : 10),
                    Flexible(
                      child: Text(libelleLateral(rubrique),
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: large ? 14.5 : 14,
                            color: couleur,
                            fontWeight: actif ? FontWeight.w600 : FontWeight.w400,
                          )),
                    ),
                    if (badge > 0) ...[const SizedBox(width: 8), PastilleNombre(badge)],
                  ]),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Utilisateur en bas de la barre (laptop, desktop) : initiales, nom et rôle ; ouvre le menu du compte.
class _BlocUtilisateur extends StatelessWidget {
  const _BlocUtilisateur({required this.nom, required this.role, required this.initiales, this.compte});

  final String nom;
  final String role;
  final String initiales;
  final Widget Function(Widget enfant)? compte;

  @override
  Widget build(BuildContext context) {
    final vif = actifCadre(context);
    final bloc = Padding(
      padding: const EdgeInsets.fromLTRB(12, 14, 8, 14),
      child: Row(children: [
        Container(
          width: 42,
          height: 42,
          alignment: Alignment.center,
          decoration: BoxDecoration(shape: BoxShape.circle, color: vif),
          child: Text(initiales, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: nuitLepus)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(nom,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Colors.white)),
            Text(role, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: Color(0x99FFFFFF))),
          ]),
        ),
        if (compte != null) const Icon(Icons.unfold_more, size: 18, color: Color(0x99FFFFFF)),
      ]),
    );
    return Container(
      margin: const EdgeInsets.fromLTRB(6, 0, 6, 6),
      decoration: const BoxDecoration(border: Border(top: BorderSide(color: Color(0x1AFFFFFF)))),
      child: compte == null ? bloc : compte!(bloc),
    );
  }
}

/// Pastille orange d'un nombre (alertes non lues).
class PastilleNombre extends StatelessWidget {
  const PastilleNombre(this.nombre, {super.key});

  final int nombre;

  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(minWidth: 20),
        height: 18,
        padding: const EdgeInsets.symmetric(horizontal: 5),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: context.estSombre ? orLepus : orangeLepus,
          borderRadius: BorderRadius.circular(9),
        ),
        child: Text(nombre > 99 ? '99+' : '$nombre',
            style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: context.estSombre ? const Color(0xFF1A1712) : Colors.white)),
      );
}
