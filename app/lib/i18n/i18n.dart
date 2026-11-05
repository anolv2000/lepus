// LEPUS — Langue de l'application (français ou anglais).
//
// L'application est écrite en français. En anglais, les textes sont traduits au moment
// de l'affichage, à partir du dictionnaire anglais.dart :
// - `Text` et `InputDecoration` remplacent ceux de Flutter dans les écrans
//   (import 'package:flutter/material.dart' hide Text, InputDecoration;) ;
// - `tr()` traduit les autres textes (infobulles, messages de validation…).
// Les messages venus du serveur (erreurs, alertes, tâches) passent par le même dictionnaire.
import 'package:flutter/material.dart' as m;
import 'package:intl/intl.dart';

import 'anglais.dart';

enum Langue {
  fr('Français', 'FR', 'fr_FR'),
  en('English', 'EN', 'en_US');

  const Langue(this.libelle, this.court, this.localeDates);

  /// Nom de la langue, dans cette langue (jamais traduit).
  final String libelle;
  final String court;

  /// Locale des dates (intl).
  final String localeDates;

  m.Locale get locale => this == Langue.fr ? const m.Locale('fr', 'FR') : const m.Locale('en', 'US');

  /// Lecture d'une valeur enregistrée (null si inconnue).
  static Langue? depuis(Object? valeur) => Langue.values.where((l) => l.name == valeur).firstOrNull;

  /// Langue du téléphone : français s'il est en français, anglais sinon.
  static Langue depuisAppareil(m.Locale appareil) => appareil.languageCode == 'fr' ? Langue.fr : Langue.en;
}

Langue _active = Langue.fr;

/// Langue en cours d'affichage.
Langue get langueActive => _active;

/// Change la langue d'affichage (appelé par le fournisseur de langue, avant de reconstruire l'écran).
void definirLangue(Langue l) {
  if (l == _active) return;
  _active = l;
  Intl.defaultLocale = l.localeDates;
}

/// Locale des formats de date de la langue en cours.
String get localeDates => _active.localeDates;

/// Format de date selon la langue : motif français, et motif anglais s'il diffère.
DateFormat formatDate(String motifFr, [String? motifEn]) =>
    DateFormat(_active == Langue.en ? (motifEn ?? motifFr) : motifFr, _active.localeDates);

/// Traduit un texte (ou null) dans la langue en cours.
T tr<T extends String?>(T texte) => (texte == null ? null : traduire(texte)) as T;

/// Traduit un texte français dans la langue en cours (inchangé en français ou s'il est inconnu).
String traduire(String texte) {
  if (_active == Langue.fr || texte.isEmpty) return texte;
  if (_cache.length > 5000) _cache.clear(); // textes variables : garder une mémoire bornée
  return _cache[texte] ??= _avecEspaces(texte, 0);
}

final _cache = <String, String>{};

String _avecEspaces(String s, int profondeur) {
  final coeur = s.trim();
  if (coeur.isEmpty) return s;
  final debut = s.substring(0, s.indexOf(coeur));
  final fin = s.substring(debut.length + coeur.length);
  return '$debut${_coeur(coeur, profondeur)}$fin';
}

String _coeur(String s, int profondeur) {
  final exact = _exact(s);
  if (exact != null) return exact;
  if (profondeur > 4) return s;
  // Titre en capitales (« ACTIONS CORRECTIVES (3) ») : traduit en minuscules, puis remis en capitales.
  if (s == s.toUpperCase() && s != s.toLowerCase()) {
    final bas = s.toLowerCase();
    final normal = bas.substring(0, 1).toUpperCase() + bas.substring(1);
    if (normal != s) {
      final t = _coeur(normal, profondeur + 1);
      if (t != normal) return t.toUpperCase();
    }
  }
  final modele = _modele(s, profondeur);
  if (modele != null) return modele;
  for (final separateur in const ['\n', ' · ']) {
    if (s.contains(separateur)) {
      return s.split(separateur).map((p) => _avecEspaces(p, profondeur + 1)).join(separateur);
    }
  }
  return s;
}

/// Correspondance exacte ; à défaut, sans tenir compte des majuscules (« ALERTES », « aliments »).
String? _exact(String s) {
  final direct = anglaisExact[s];
  if (direct != null) return direct;
  final sansCasse = _sansCasse[s.toLowerCase()];
  if (sansCasse == null) return null;
  if (s == s.toUpperCase()) return sansCasse.toUpperCase();
  final premiere = s.substring(0, 1);
  if (premiere == premiere.toLowerCase() && premiere != premiere.toUpperCase()) {
    return sansCasse.substring(0, 1).toLowerCase() + sansCasse.substring(1);
  }
  return sansCasse;
}

final Map<String, String> _sansCasse = {
  for (final e in anglaisExact.entries) e.key.toLowerCase(): e.value,
};

class _Modele {
  _Modele(this.francais, this.anglais)
      : expression = RegExp(
            '^${francais.split('{}').map(RegExp.escape).join('(.*?)')}\$',
            dotAll: true,
          ),
        indice = francais.split('{}').reduce((a, b) => a.length >= b.length ? a : b),
        lettres = RegExp(r'[A-Za-zÀ-ÿ]').allMatches(francais).length;

  final String francais;
  final String anglais;
  final RegExp expression;

  /// Plus long morceau fixe : recherche rapide avant l'expression régulière.
  final String indice;

  /// Nombre de lettres fixes : les modèles les plus précis passent en premier.
  final int lettres;
}

final List<_Modele> _modeles = [
  for (final e in anglaisModeles.entries) _Modele(e.key, e.value),
]..sort(_ordre);

/// Les plus précis d'abord (lettres fixes, puis longueur) ; ordre stable d'un lancement à l'autre.
int _ordre(_Modele a, _Modele b) {
  final lettres = b.lettres.compareTo(a.lettres);
  if (lettres != 0) return lettres;
  final longueur = b.francais.length.compareTo(a.francais.length);
  return longueur != 0 ? longueur : a.francais.compareTo(b.francais);
}

String? _modele(String s, int profondeur) {
  for (final mod in _modeles) {
    if (!s.contains(mod.indice)) continue;
    final trouve = mod.expression.firstMatch(s);
    if (trouve == null) continue;
    final parties = [for (var i = 1; i <= trouve.groupCount; i++) trouve.group(i) ?? ''];
    // Modèle très court (« {} le {} ») : seulement pour des valeurs (nombres, dates, codes),
    // pour ne pas abîmer une phrase saisie par l'utilisateur.
    if (mod.lettres < 6 && !parties.every(_estValeur)) continue;
    final traduites = [for (final p in parties) _avecEspaces(p, profondeur + 1)];
    return _accorder(_remplir(mod.anglais, traduites));
  }
  return null;
}

/// Valeur courte : nombre, date, code (pas une phrase qui contiendrait un chiffre).
bool _estValeur(String p) {
  final t = p.trim();
  if (t.length <= 2 || _exact(t) != null) return true;
  return RegExp(r'\d').hasMatch(t) && t.length <= 24 && !t.contains(' · ') && !t.contains('\n');
}

String _remplir(String modele, List<String> valeurs) {
  var suivant = 0;
  return modele.replaceAllMapped(RegExp(r'\{(\d*)\}'), (c) {
    final rang = c.group(1)!.isEmpty ? suivant++ : int.parse(c.group(1)!);
    return rang < valeurs.length ? valeurs[rang] : '';
  });
}

/// Pluriels français recollés à un mot anglais (« kit » + « x »).
String _accorder(String s) => s.replaceAllMapped(RegExp(r'\bkitx\b'), (_) => 'kits');

/// Traduit les morceaux d'un texte enrichi.
m.InlineSpan traduireSpan(m.InlineSpan span) {
  if (_active == Langue.fr || span is! m.TextSpan) return span;
  return m.TextSpan(
    text: span.text == null ? null : traduire(span.text!),
    children: span.children?.map(traduireSpan).toList(),
    style: span.style,
    recognizer: span.recognizer,
    mouseCursor: span.mouseCursor,
    onEnter: span.onEnter,
    onExit: span.onExit,
    semanticsLabel: span.semanticsLabel == null ? null : traduire(span.semanticsLabel!),
    locale: span.locale,
    spellOut: span.spellOut,
  );
}

/// Texte affiché dans la langue en cours (remplace le Text de Flutter, mêmes paramètres).
class Text extends m.StatelessWidget {
  const Text(
    String this.data, {
    super.key,
    this.style,
    this.strutStyle,
    this.textAlign,
    this.textDirection,
    this.locale,
    this.softWrap,
    this.overflow,
    this.textScaler,
    this.maxLines,
    this.semanticsLabel,
    this.textWidthBasis,
    this.textHeightBehavior,
    this.selectionColor,
  }) : textSpan = null;

  const Text.rich(
    m.InlineSpan this.textSpan, {
    super.key,
    this.style,
    this.strutStyle,
    this.textAlign,
    this.textDirection,
    this.locale,
    this.softWrap,
    this.overflow,
    this.textScaler,
    this.maxLines,
    this.semanticsLabel,
    this.textWidthBasis,
    this.textHeightBehavior,
    this.selectionColor,
  }) : data = null;

  final String? data;
  final m.InlineSpan? textSpan;
  final m.TextStyle? style;
  final m.StrutStyle? strutStyle;
  final m.TextAlign? textAlign;
  final m.TextDirection? textDirection;
  final m.Locale? locale;
  final bool? softWrap;
  final m.TextOverflow? overflow;
  final m.TextScaler? textScaler;
  final int? maxLines;
  final String? semanticsLabel;
  final m.TextWidthBasis? textWidthBasis;
  final m.TextHeightBehavior? textHeightBehavior;
  final m.Color? selectionColor;

  @override
  m.Widget build(m.BuildContext context) {
    // Dépend de la langue de l'application : reconstruit quand elle change.
    m.Localizations.maybeLocaleOf(context);
    final etiquette = semanticsLabel == null ? null : traduire(semanticsLabel!);
    if (data != null) {
      return m.Text(
        traduire(data!),
        style: style,
        strutStyle: strutStyle,
        textAlign: textAlign,
        textDirection: textDirection,
        locale: locale,
        softWrap: softWrap,
        overflow: overflow,
        textScaler: textScaler,
        maxLines: maxLines,
        semanticsLabel: etiquette,
        textWidthBasis: textWidthBasis,
        textHeightBehavior: textHeightBehavior,
        selectionColor: selectionColor,
      );
    }
    return m.Text.rich(
      traduireSpan(textSpan!),
      style: style,
      strutStyle: strutStyle,
      textAlign: textAlign,
      textDirection: textDirection,
      locale: locale,
      softWrap: softWrap,
      overflow: overflow,
      textScaler: textScaler,
      maxLines: maxLines,
      semanticsLabel: etiquette,
      textWidthBasis: textWidthBasis,
      textHeightBehavior: textHeightBehavior,
      selectionColor: selectionColor,
    );
  }
}

/// Décoration de champ dont les textes (libellé, aide, erreur…) suivent la langue en cours.
class InputDecoration extends m.InputDecoration {
  const InputDecoration({
    super.icon,
    super.label,
    super.labelText,
    super.labelStyle,
    super.helperText,
    super.helperStyle,
    super.helperMaxLines,
    super.hintText,
    super.hintStyle,
    super.hintMaxLines,
    super.errorText,
    super.errorStyle,
    super.errorMaxLines,
    super.floatingLabelBehavior,
    super.isDense,
    super.contentPadding,
    super.prefixIcon,
    super.prefixIconConstraints,
    super.prefix,
    super.prefixText,
    super.prefixStyle,
    super.suffixIcon,
    super.suffix,
    super.suffixText,
    super.suffixStyle,
    super.suffixIconConstraints,
    super.counterText,
    super.filled,
    super.fillColor,
    super.border,
    super.enabledBorder,
    super.focusedBorder,
    super.errorBorder,
    super.focusedErrorBorder,
    super.disabledBorder,
    super.enabled,
    super.alignLabelWithHint,
    super.constraints,
  });

  @override
  String? get labelText => tr(super.labelText);
  @override
  String? get helperText => tr(super.helperText);
  @override
  String? get hintText => tr(super.hintText);
  @override
  String? get errorText => tr(super.errorText);
  @override
  String? get prefixText => tr(super.prefixText);
  @override
  String? get suffixText => tr(super.suffixText);
  @override
  String? get counterText => tr(super.counterText);
}
