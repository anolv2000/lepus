import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../app/menu.dart';
import '../app/theme.dart';
import 'lepus_ui.dart';
import '../i18n/i18n.dart';

/// Barre latérale (tablette, maquettes « Tablette ») : logo, puis les rubriques par section.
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
  });

  final List<Rubrique> rubriques;
  final String routeActive;
  final ValueChanged<Rubrique> onChoix;
  final String ferme;
  final String role;
  final int nbAlertes;
  final bool fixe;

  @override
  Widget build(BuildContext context) {
    final t = context.tons;
    final sombre = context.estSombre;
    final enfants = <Widget>[
      Padding(
        padding: EdgeInsets.fromLTRB(12, MediaQuery.paddingOf(context).top + 26, 12, 6),
        child: const Align(alignment: Alignment.centerLeft, child: LogoLepus(taille: 26)),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
        child: Text('$ferme · $role',
            maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: t.texteDiscret)),
      ),
    ];
    String? section;
    for (final r in rubriques) {
      if (r.section != section) {
        section = r.section;
        enfants.add(Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
          child: Text(section.toUpperCase(),
              style: TextStyle(fontSize: 10, letterSpacing: 1.6, fontWeight: FontWeight.w600, color: t.texteDiscret)),
        ));
      }
      enfants.add(_Lien(
        rubrique: r,
        actif: r.route == routeActive,
        badge: r.route == '/alertes' ? nbAlertes : 0,
        onTap: () => onChoix(r),
      ));
    }
    return Container(
      decoration: BoxDecoration(
        color: sombre ? Colors.transparent : const Color(0x9EFFFFFF),
        border: Border(right: BorderSide(color: t.bordure)),
      ),
      child: ListView(padding: const EdgeInsets.fromLTRB(14, 0, 14, 24), children: enfants),
    );
  }
}

class _Lien extends StatelessWidget {
  const _Lien({required this.rubrique, required this.actif, required this.badge, required this.onTap});

  final Rubrique rubrique;
  final bool actif;
  final int badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tons;
    final sombre = context.estSombre;
    final couleur = actif ? t.surAccent : (sombre ? t.texteDoux : const Color(0xFF3E4A44));
    final forme = BorderRadius.circular(12);
    return Padding(
      padding: const EdgeInsets.only(bottom: 1),
      child: Container(
        decoration: BoxDecoration(borderRadius: forme, boxShadow: actif ? halo(context) : null),
        child: Material(
          color: actif ? t.accentFond : Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: forme,
            side: BorderSide(color: actif ? t.accentBordure : Colors.transparent),
          ),
          child: InkWell(
            borderRadius: forme,
            onTap: onTap,
            child: Container(
              constraints: const BoxConstraints(minHeight: 40),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(children: [
                Icon(rubrique.icone, size: 19, color: actif ? t.surAccent : t.accent),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(rubrique.court,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14, color: couleur, fontWeight: actif ? FontWeight.w600 : FontWeight.w400)),
                ),
                if (badge > 0) Badge(label: Text(badge > 99 ? '99+' : '$badge')),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
