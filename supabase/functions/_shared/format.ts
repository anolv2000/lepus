// LEPUS 2 — Mise en forme française (montants XOF, dates) partagée par les fonctions serveur.

/** 85000 → « 85 000 FCFA » (espace simple : compatible avec les polices PDF standard). */
export function montant(valeur: number | string | null | undefined, avecDevise = true): string {
  const n = Math.round(Number(valeur ?? 0));
  const signe = n < 0 ? "-" : "";
  const chiffres = Math.abs(n).toString().replace(/\B(?=(\d{3})+(?!\d))/g, " ");
  return signe + chiffres + (avecDevise ? " FCFA" : "");
}

/** « 2026-06-30 » → « 30/06/2026 ». */
export function dateFr(iso: string | null | undefined): string {
  if (!iso) return "";
  const [a, m, j] = iso.slice(0, 10).split("-");
  return `${j}/${m}/${a}`;
}

const MOIS = ["janvier", "février", "mars", "avril", "mai", "juin", "juillet", "août", "septembre",
  "octobre", "novembre", "décembre"];

/** Période d'un bulletin : « juin 2026 » si mois entier, sinon « du 01/06/2026 au 15/06/2026 ». */
export function periode(debut: string, fin: string): string {
  const d = new Date(debut + "T00:00:00Z");
  const f = new Date(fin + "T00:00:00Z");
  const lendemain = new Date(f.getTime() + 86400000);
  if (d.getUTCDate() === 1 && lendemain.getUTCDate() === 1 && d.getUTCMonth() === f.getUTCMonth()) {
    return `${MOIS[d.getUTCMonth()]} ${d.getUTCFullYear()}`;
  }
  return `du ${dateFr(debut)} au ${dateFr(fin)}`;
}

/**
 * Les polices PDF standard (WinAnsi) ne connaissent pas certains caractères :
 * on les remplace par un équivalent sûr plutôt que de faire échouer le document.
 */
export function texteSur(texte: string | null | undefined): string {
  return (texte ?? "")
    .replace(/[‘’ʼ]/g, "'")
    .replace(/«[\s  ]*/g, '"').replace(/[\s  ]*»/g, '"')
    .replace(/[“”]/g, '"')
    .replace(/[–—−]/g, "-")
    .replace(/[   ]/g, " ")
    .replace(/…/g, "...")
    .replace(/œ/g, "oe").replace(/Œ/g, "OE")
    .replace(/[^\x09\x0A\x0D\x20-\x7E -ÿ]/g, "?");
}
