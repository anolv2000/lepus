// « Rapports et exports » : tableau de bord d'une période et exports Excel (CSV).
import 'package:flutter/material.dart' hide Text, InputDecoration;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/session.dart';
import '../app/theme.dart';
import '../data/finances.dart';
import '../data/rapports.dart';
import '../data/regroupement.dart';
import '../data/reproduction.dart';
import '../data/sante_stock.dart';
import '../widgets/etats.dart';
import '../widgets/liens.dart';
import '../widgets/lepus_ui.dart';
import '../i18n/i18n.dart';

class RapportsPage extends ConsumerStatefulWidget {
  const RapportsPage({super.key});

  @override
  ConsumerState<RapportsPage> createState() => _RapportsPageState();
}

class _RapportsPageState extends ConsumerState<RapportsPage> {
  Periode _periode = Periode.mois;
  String? _exportEnCours;

  Future<void> _exporter(String fermeId, JeuExport jeu) async {
    setState(() => _exportEnCours = jeu.code);
    try {
      final url = await exporterCsv(ref.read(supabaseProvider), fermeId: fermeId, jeu: jeu.code);
      if (mounted) await ouvrirLien(context, url, titre: 'Export « ${jeu.libelle} »');
    } catch (e) {
      if (mounted) afficherMessage(context, 'Export impossible : ${messageLisible(e)}', erreur: true);
    } finally {
      if (mounted) setState(() => _exportEnCours = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ferme = ref.watch(sessionProvider).ferme;
    if (ferme == null) return const SizedBox.shrink();
    final (debut, fin) = bornes(_periode, DateTime.now());
    final cle = (ferme: ferme.id, debut: debut, fin: fin);
    final tableau = ref.watch(tableauDeBordProvider(cle));
    final jeux = [for (final j in jeuxExport) if (!j.finances || litFinances(ferme.role)) j];

    return RefreshIndicator(
      onRefresh: () async => ref.invalidate(tableauDeBordProvider(cle)),
      child: ListView(
        padding: EdgeInsets.fromLTRB(margeContenu(context), 4, margeContenu(context), 28),
        children: [
          ActionsRubrique(children: [
            PopupMenuButton<JeuExport>(
              tooltip: tr('Exporter en Excel'),
              enabled: _exportEnCours == null,
              onSelected: (j) => _exporter(ferme.id, j),
              itemBuilder: (_) => [
                for (final j in jeux) PopupMenuItem(value: j, child: Text(j.libelle)),
              ],
              child: IgnorePointer(
                child: FilledButton.icon(
                  onPressed: _exportEnCours == null ? () {} : null,
                  icon: _exportEnCours != null
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.table_view, size: 18),
                  label: const Text('Exporter en Excel'),
                ),
              ),
            ),
          ]),
          if (tableau case AsyncData(:final value)) _Bandeau(t: value, periode: _periode, debut: debut, fin: fin),
          LayoutBuilder(builder: (context, c) {
            final onglets = OngletsV2<Periode>(
              valeurs: [for (final p in Periode.values) (p, libellesPeriodes[p]!)],
              choisi: _periode,
              onChoix: (p) => setState(() => _periode = p),
            );
            final dates = Text('Du ${dateFr(debut)} au ${dateFr(fin)}', style: TextStyle(color: context.tons.texteDiscret));
            if (c.maxWidth >= 760) {
              return Row(children: [
                Flexible(child: Align(alignment: Alignment.centerLeft, child: onglets)),
                const SizedBox(width: 16),
                dates,
              ]);
            }
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              onglets,
              Padding(padding: const EdgeInsets.fromLTRB(2, 8, 2, 0), child: dates),
            ]);
          }),
          ...switch (tableau) {
            AsyncData(:final value) => _sections(context, value),
            AsyncError(:final error) => [EtatErreur(erreur: error, reessayer: () => ref.invalidate(tableauDeBordProvider(cle)))],
            _ => [const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))],
          },
          const _Titre('Exports Excel (CSV)'),
          Padding(
            padding: EdgeInsets.zero,
            child: Wrap(spacing: 8, runSpacing: 8, children: [
              for (final j in jeux)
                OutlinedButton.icon(
                  onPressed: _exportEnCours == null ? () => _exporter(ferme.id, j) : null,
                  icon: _exportEnCours == j.code
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.download),
                  label: Text(j.libelle),
                ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 10, 2, 0),
            child: Text('Tout l\'historique de la ferme, séparateur « ; », lisible par Excel. Le lien reste valable 1 heure.',
                style: TextStyle(color: Theme.of(context).colorScheme.outline)),
          ),
        ],
      ),
    );
  }

  List<Widget> _sections(BuildContext context, TableauDeBord t) {
    final f = t.finances;
    final effectifs = _Section('Effectifs aujourd\'hui', [
      _Grille([
        _Chiffre('${t.effectif('effectif_total')}', 'lapins au total'),
        _Chiffre('${t.effectif('femelles_reproductrices')} / ${t.effectif('males_reproducteurs')}', 'femelles / mâles'),
        _Chiffre('${t.effectif('femelles_gestantes')}', 'femelles gestantes'),
        _Chiffre('${t.effectif('femelles_allaitantes')}', 'femelles allaitantes'),
        _Chiffre('${t.effectif('lapereaux_sous_mere')}', 'lapereaux sous la mère'),
        _Chiffre('${t.effectif('lapins_engraissement')}', 'en engraissement'),
      ]),
    ]);
    final reproduction = _Section('Reproduction', [
      _Grille([
        _Chiffre('${t.repro('saillies')}', 'saillies'),
        _Chiffre(pourcentTexte(t.tauxPalpationPositive), 'palpations positives (${t.repro('palpations')})'),
        _Chiffre('${t.repro('mises_bas')}', 'mises bas'),
        _Chiffre(t.nesVivantsParPortee == null ? '—' : nombreTexte(t.nesVivantsParPortee!), 'nés vivants / portée'),
        _Chiffre(pourcentTexte(t.tauxMortinatalite), 'morts-nés (${t.repro('nes_morts')})',
            couleur: (t.tauxMortinatalite ?? 0) > 0.2 ? couleurV2(context, TonV2.rouge) : null),
        _Chiffre('${t.repro('sevres')}', 'lapereaux sevrés'),
      ]),
    ]);
    final mortalite = _Section('Mortalité', [
      _Grille([
        _Chiffre('${t.morts('total')}', 'morts sur la période', couleur: t.morts('total') > 0 ? couleurV2(context, TonV2.terre) : null),
        _Chiffre('${t.morts('sous_la_mere')}', 'sous la mère'),
        _Chiffre('${t.morts('engraissement')}', 'en engraissement'),
        _Chiffre('${t.morts('reproducteurs')}', 'reproducteurs'),
      ]),
      _Barres(t.mortsParCause, format: (v) => '${v.toInt()}'),
    ]);
    final aliments = _Section('Aliments servis et soins', [
      _Barres(t.alimentation, format: (v) => nombreTexte(v), vide: 'Aucun aliment servi enregistré.', avecUnite: true),
      const SizedBox(height: 10),
      _Grille([
        if (f != null) _Chiffre(montantTexte(t.valeurAlimentation), 'aliments servis'),
        _Chiffre('${(t.sante['soins'] as num?)?.toInt() ?? 0}', 'soins (${(t.sante['sujets'] as num?)?.toInt() ?? 0} lapins)'),
        if (f != null) _Chiffre(montantTexte((t.sante['cout'] as num?) ?? 0), 'coût des soins'),
      ]),
    ]);
    return [
      _Paire(effectifs, reproduction),
      _Paire(mortalite, aliments),
      if (f != null)
        _Section('Finances', [
          _Grille([
            _Chiffre(montantTexte(t.finance('ventes')), 'ventes (${t.finance('lapins_vendus').toInt()} lapins)'),
            _Chiffre(montantTexte(t.finance('charges')), 'charges'),
            _Chiffre(montantTexte(t.finance('resultat')), 'résultat (ventes − charges)',
                couleur: couleurV2(context, t.finance('resultat') < 0 ? TonV2.rouge : TonV2.vert)),
            _Chiffre(montantTexte(t.finance('investissements')), 'investissements'),
            _Chiffre(montantTexte(t.finance('encaisse')), 'encaissé'),
            _Chiffre(montantTexte(t.finance('reste_a_encaisser')), 'reste à encaisser'),
            _Chiffre(montantTexte(t.finance('reste_a_payer')), 'dépenses à payer'),
          ]),
          if (t.parMois.length > 1) ...[const SizedBox(height: 10), _ParMois(t.parMois)],
          const SizedBox(height: 10),
          _Barres(t.depensesParCategorie, format: (v) => montantTexte(v), vide: 'Aucune dépense sur la période.', titre: 'Dépenses par catégorie'),
        ]),
    ];
  }
}

/// Bandeau bureau : période, effectif, saillies et chiffres clés (maquette « Rapports »).
class _Bandeau extends StatelessWidget {
  const _Bandeau({required this.t, required this.periode, required this.debut, required this.fin});
  final TableauDeBord t;
  final Periode periode;
  final DateTime debut;
  final DateTime fin;

  @override
  Widget build(BuildContext context) {
    final titre = switch (periode) {
      Periode.mois || Periode.moisPrecedent => () {
          final m = formatDate('MMMM').format(debut);
          return 'Rapport ${RegExp('^[aeiouéèh]').hasMatch(m) ? "d'" : 'de '}$m';
        }(),
      Periode.trimestre => 'Rapport du trimestre',
      Periode.annee => 'Rapport de ${debut.year}',
    };
    final f = t.finances;
    final resultat = f == null ? null : t.finance('resultat');
    return BandeauDesktop(
      image: 'assets/images/aujourdhui.jpg',
      surtitre: titre,
      titre: '${t.effectif('effectif_total')} lapins · ${t.repro('saillies')} saillies',
      ligne: 'Du ${dateFr(debut)} au ${dateFr(fin)}',
      chiffres: [
        ChiffreCle('${t.effectif('effectif_total')}', 'lapins au total'),
        ChiffreCle('${t.repro('mises_bas')}', 'mises bas'),
        ChiffreCle('${t.morts('total')}', 'morts', couleur: t.morts('total') > 0 ? couleurV2(context, TonV2.terre) : null),
        if (resultat != null)
          ChiffreCle(montantTexte(resultat), 'résultat', couleur: couleurV2(context, resultat < 0 ? TonV2.rouge : TonV2.vert))
        else
          ChiffreCle('${t.repro('sevres')}', 'sevrés'),
      ],
    );
  }
}

/// Une section : titre en deux tons puis son contenu.
class _Section extends StatelessWidget {
  const _Section(this.titre, this.enfants);
  final String titre;
  final List<Widget> enfants;

  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [_Titre(titre), ...enfants]);
}

/// Deux sections côte à côte sur grand écran, l'une sous l'autre sinon.
class _Paire extends StatelessWidget {
  const _Paire(this.a, this.b);
  final Widget a;
  final Widget b;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, c) => c.maxWidth >= 900
            ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: a), const SizedBox(width: 18), Expanded(child: b)])
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [a, b]),
      );
}

class _Titre extends StatelessWidget {
  const _Titre(this.texte);
  final String texte;

  @override
  Widget build(BuildContext context) {
    // Titre v2 en deux tons : premier mot, puis la suite en vert (or en sombre)
    final texte = traduire(this.texte); // traduit avant d'être coupé en deux tons
    final i = texte.indexOf(' ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 22, 2, 10),
      child: Text.rich(
        TextSpan(children: [
          TextSpan(text: i < 0 ? texte : '${texte.substring(0, i)} '),
          if (i >= 0) TextSpan(text: texte.substring(i + 1), style: TextStyle(color: context.tons.accent)),
        ]),
        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600, letterSpacing: -0.3),
      ),
    );
  }
}

/// Chiffres clés en grille (3 colonnes, 2 pour 4 chiffres), séparés par de fins traits.
class _Grille extends StatelessWidget {
  const _Grille(this.chiffres);
  final List<_Chiffre> chiffres;

  @override
  Widget build(BuildContext context) {
    final n = chiffres.length;
    final colonnes = n == 4 ? 2 : (n < 3 ? n : 3);
    final bordure = context.tons.bordure;
    return CarteVerre(
      rayon: 18,
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 4),
      child: LayoutBuilder(builder: (context, c) {
        final l = c.maxWidth / colonnes;
        return Wrap(runSpacing: 14, children: [
          for (var i = 0; i < n; i++)
            Container(
              width: l,
              decoration: BoxDecoration(
                border: (i % colonnes) < colonnes - 1 && i < n - 1 ? Border(right: BorderSide(color: bordure)) : null,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: chiffres[i],
            ),
        ]);
      }),
    );
  }
}

class _Chiffre extends StatelessWidget {
  const _Chiffre(this.valeur, this.libelle, {this.couleur});
  final String valeur;
  final String libelle;
  final Color? couleur;

  @override
  Widget build(BuildContext context) => Column(children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(valeur, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: couleur)),
        ),
        const SizedBox(height: 2),
        Text(libelle, textAlign: TextAlign.center, style: TextStyle(fontSize: 11, height: 1.25, color: context.tons.texteDiscret)),
      ]);
}

/// Répartition en barres horizontales (libellé et valeur au-dessus de chaque barre).
class _Barres extends StatelessWidget {
  const _Barres(this.parts, {required this.format, this.vide, this.avecUnite = false, this.titre});
  final List<Part> parts;
  final String Function(double) format;
  final String? vide;
  final bool avecUnite;
  final String? titre;

  @override
  Widget build(BuildContext context) {
    final t = context.tons;
    if (parts.isEmpty) {
      return vide == null
          ? const SizedBox.shrink()
          : Padding(padding: const EdgeInsets.fromLTRB(2, 4, 2, 4), child: Text(vide!, style: TextStyle(color: t.texteDiscret)));
    }
    final maxi = parts.map((p) => p.valeur).reduce((a, b) => a > b ? a : b);
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: CarteVerre(
        rayon: 18,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (titre != null) ...[Text(titre!, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)), const SizedBox(height: 8)],
          for (final p in parts)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Expanded(child: Text(p.libelle, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: t.texteDoux))),
                  const SizedBox(width: 10),
                  Text('${format(p.valeur)}${avecUnite && p.unite != null ? ' ${p.unite}' : ''}',
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                ]),
                const SizedBox(height: 5),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: maxi <= 0 ? 0 : p.valeur / maxi,
                    minHeight: 7,
                    color: t.accent,
                    backgroundColor: t.pale,
                  ),
                ),
              ]),
            ),
        ]),
      ),
    );
  }
}

/// Ventes et charges mois par mois.
class _ParMois extends StatelessWidget {
  const _ParMois(this.mois);
  final List<Mois> mois;

  @override
  Widget build(BuildContext context) {
    final maxi = mois.fold<double>(1, (m, x) => [m, x.ventes, x.depenses].reduce((a, b) => a > b ? a : b));
    return CarteVerre(
      rayon: 18,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Mois par mois (ventes / charges)', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        for (final m in mois)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(children: [
              Expanded(flex: 3, child: Text(moisTexte(m.mois), overflow: TextOverflow.ellipsis)),
              Expanded(
                flex: 4,
                child: Column(children: [
                  LinearProgressIndicator(value: m.ventes / maxi, minHeight: 8, color: couleurSucces),
                  const SizedBox(height: 2),
                  LinearProgressIndicator(value: m.depenses / maxi, minHeight: 8, color: couleurAttention),
                ]),
              ),
              Expanded(
                flex: 3,
                child: Text('${montantTexte(m.ventes)}\n${montantTexte(m.depenses)}', textAlign: TextAlign.right, style: const TextStyle(fontSize: 12)),
              ),
            ]),
          ),
      ]),
    );
  }
}
