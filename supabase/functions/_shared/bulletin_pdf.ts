// LEPUS 2 — Mise en page du bulletin de paie (PDF A4). Fonction pure : données → octets PDF.
import { PDFDocument, PDFFont, PDFPage, rgb, StandardFonts } from "npm:pdf-lib@1.17.1";
import { dateFr, montant, periode, texteSur } from "./format.ts";

export interface LignePaie {
  type: string; // prime, heures_supp, indemnite, retenue, cotisation_salariale, impot, avance_deduite
  libelle: string;
  base: number | null;
  taux: number | null;
  montant: number;
}

export interface PaiementSalaire {
  date_paiement: string;
  montant: number;
  mode: string;
  reference: string | null;
}

export interface DonneesBulletin {
  organisation: string;
  ferme: string;
  localite: string | null;
  code: string;
  periode_debut: string;
  periode_fin: string;
  statut: string;
  valide_le: string | null;
  employe: { nom: string; prenom: string; fonction: string; contrat: string; date_debut: string | null; telephone: string | null };
  salaire_base: number;
  total_gains: number;
  total_retenues: number;
  net_a_payer: number;
  lignes: LignePaie[];
  paiements: PaiementSalaire[];
  genere_le: string; // ISO
}

const VERT = rgb(0.13, 0.42, 0.25);
const GRIS = rgb(0.45, 0.45, 0.45);
const FOND = rgb(0.94, 0.96, 0.94);
const NOIR = rgb(0.1, 0.1, 0.1);

const STATUTS: Record<string, string> = {
  valide: "Validé", paye_partiel: "Payé en partie", paye: "Payé", brouillon: "Brouillon",
};

export async function genererBulletinPdf(d: DonneesBulletin): Promise<Uint8Array> {
  const doc = await PDFDocument.create();
  doc.setTitle(`Bulletin de paie ${d.code}`);
  doc.setAuthor(texteSur(d.organisation));
  doc.setCreator("LEPUS");
  doc.setLanguage("fr-FR");
  const page = doc.addPage([595.28, 841.89]);
  const normal = await doc.embedFont(StandardFonts.Helvetica);
  const gras = await doc.embedFont(StandardFonts.HelveticaBold);
  const g = 50, dr = 545;
  let y = 790;

  const ecrire = (t: string, x: number, yy: number, taille = 10, police: PDFFont = normal, couleur = NOIR) =>
    page.drawText(texteSur(t), { x, y: yy, size: taille, font: police, color: couleur });
  const aDroite = (t: string, xd: number, yy: number, taille = 10, police: PDFFont = normal, couleur = NOIR) =>
    ecrire(t, xd - police.widthOfTextAtSize(texteSur(t), taille), yy, taille, police, couleur);

  // En-tête
  ecrire(d.organisation, g, y, 15, gras, VERT);
  aDroite("BULLETIN DE PAIE", dr, y, 15, gras);
  y -= 17;
  ecrire(d.ferme + (d.localite ? ` — ${d.localite}` : ""), g, y, 10, normal, GRIS);
  aDroite(`N° ${d.code}`, dr, y, 10, normal, GRIS);
  y -= 14;
  aDroite(`Période : ${periode(d.periode_debut, d.periode_fin)}`, dr, y, 10, gras);
  y -= 12;
  page.drawLine({ start: { x: g, y }, end: { x: dr, y }, thickness: 1.2, color: VERT });

  // Salarié
  y -= 26;
  cadre(page, g, y - 50, dr - g, 62);
  ecrire("SALARIÉ", g + 10, y, 8, gras, GRIS);
  ecrire("EMPLOI", 320, y, 8, gras, GRIS);
  y -= 16;
  ecrire(`${d.employe.prenom} ${d.employe.nom}`, g + 10, y, 12, gras);
  ecrire(d.employe.fonction, 320, y, 11);
  y -= 15;
  if (d.employe.telephone) ecrire(`Tél. ${d.employe.telephone}`, g + 10, y, 9, normal, GRIS);
  ecrire(`${d.employe.contrat}${d.employe.date_debut ? ` depuis le ${dateFr(d.employe.date_debut)}` : ""}`, 320, y, 9, normal, GRIS);

  // Tableau des éléments de paie
  y -= 45;
  const cols = { libelle: g + 8, base: 330, taux: 400, gain: 470, retenue: dr - 8 };
  page.drawRectangle({ x: g, y: y - 6, width: dr - g, height: 20, color: VERT });
  const blanc = rgb(1, 1, 1);
  ecrire("Élément", cols.libelle, y, 9, gras, blanc);
  aDroite("Base", cols.base, y, 9, gras, blanc);
  aDroite("Taux", cols.taux, y, 9, gras, blanc);
  aDroite("Gains", cols.gain, y, 9, gras, blanc);
  aDroite("Retenues", cols.retenue, y, 9, gras, blanc);
  y -= 22;

  const ligne = (libelle: string, base: string, taux: string, gain: string, retenue: string, fond: boolean) => {
    if (fond) page.drawRectangle({ x: g, y: y - 5, width: dr - g, height: 17, color: FOND });
    ecrire(libelle, cols.libelle, y, 9.5);
    aDroite(base, cols.base, y, 9.5);
    aDroite(taux, cols.taux, y, 9.5);
    aDroite(gain, cols.gain, y, 9.5);
    aDroite(retenue, cols.retenue, y, 9.5);
    y -= 17;
  };

  let pair = false;
  ligne("Salaire de base", "", "", montant(d.salaire_base, false), "", pair);
  const ordre = ["heures_supp", "prime", "indemnite", "cotisation_salariale", "impot", "retenue", "avance_deduite"];
  const lignes = [...d.lignes].sort((a, b) => ordre.indexOf(a.type) - ordre.indexOf(b.type));
  for (const l of lignes) {
    pair = !pair;
    const estGain = l.montant > 0;
    const taux = l.taux == null ? "" : l.type === "heures_supp" ? montant(l.taux, false) : `${(l.taux * 100).toLocaleString("fr-FR")} %`;
    const base = l.base == null ? "" : l.type === "heures_supp" ? `${l.base} h` : montant(l.base, false);
    ligne(l.libelle, base, taux, estGain ? montant(l.montant, false) : "", estGain ? "" : montant(-l.montant, false), pair);
  }

  // Totaux
  y -= 4;
  page.drawLine({ start: { x: g, y: y + 10 }, end: { x: dr, y: y + 10 }, thickness: 0.6, color: GRIS });
  ecrire("Totaux", cols.libelle, y, 10, gras);
  aDroite(montant(d.salaire_base + d.total_gains, false), cols.gain, y, 10, gras);
  aDroite(montant(d.total_retenues, false), cols.retenue, y, 10, gras);

  y -= 40;
  page.drawRectangle({ x: 300, y: y - 12, width: dr - 300, height: 34, color: VERT });
  ecrire("NET À PAYER", 312, y, 11, gras, blanc);
  aDroite(montant(d.net_a_payer), dr - 12, y - 1, 14, gras, blanc);

  // Paiements
  y -= 50;
  ecrire("PAIEMENTS", g, y, 8, gras, GRIS);
  y -= 15;
  if (d.paiements.length === 0) {
    ecrire("Aucun paiement enregistré.", g, y, 9.5, normal, GRIS);
    y -= 14;
  }
  for (const p of d.paiements) {
    ecrire(`${dateFr(p.date_paiement)} — ${p.mode}${p.reference ? ` (réf. ${p.reference})` : ""}`, g, y, 9.5);
    aDroite(montant(p.montant), dr, y, 9.5);
    y -= 14;
  }
  const paye = d.paiements.reduce((s, p) => s + Number(p.montant), 0);
  if (paye > 0 && paye < d.net_a_payer) {
    aDroite(`Reste à payer : ${montant(d.net_a_payer - paye)}`, dr, y, 9.5, gras);
    y -= 14;
  }

  // Signatures
  y -= 40;
  ecrire("L'employeur", g, y, 9, gras, GRIS);
  ecrire("Le salarié", 360, y, 9, gras, GRIS);
  page.drawLine({ start: { x: g, y: y - 40 }, end: { x: g + 170, y: y - 40 }, thickness: 0.5, color: GRIS });
  page.drawLine({ start: { x: 360, y: y - 40 }, end: { x: dr, y: y - 40 }, thickness: 0.5, color: GRIS });

  // Pied de page
  const statut = STATUTS[d.statut] ?? d.statut;
  ecrire(`Bulletin ${statut.toLowerCase()}${d.valide_le ? ` le ${dateFr(d.valide_le)}` : ""}. ` +
    `Document généré par LEPUS le ${dateFr(d.genere_le)}. Montants en francs CFA (XOF).`, g, 40, 8, normal, GRIS);

  return await doc.save();
}

function cadre(page: PDFPage, x: number, y: number, l: number, h: number) {
  page.drawRectangle({ x, y, width: l, height: h, borderColor: rgb(0.8, 0.85, 0.8), borderWidth: 0.8, color: rgb(0.99, 1, 0.99) });
}
