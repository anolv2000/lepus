// =====================================================================
// LEPUS 2 — Fonction serveur « bulletin-pdf »
// POST { "bulletin_id": "…" } avec le jeton de l'utilisateur connecté.
// Seuls le propriétaire et le comptable (droits de lecture des bulletins)
// obtiennent le PDF. Le bulletin doit être validé. Le fichier est rangé dans
// le stockage privé « bulletins/<ferme>/<code>.pdf » ; la réponse contient un
// lien de téléchargement valable 1 heure.
// =====================================================================
import { createClient } from "npm:@supabase/supabase-js@2";
import { type DonneesBulletin, genererBulletinPdf } from "../_shared/bulletin_pdf.ts";
import { CORS, env, erreur, json } from "../_shared/http.ts";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return erreur("METHODE_INVALIDE", "utilisez POST", 405);

  const autorisation = req.headers.get("Authorization");
  if (!autorisation) return erreur("NON_CONNECTE", "vous devez être connecté", 401);
  let bulletinId: string | undefined;
  try {
    bulletinId = (await req.json()).bulletin_id;
  } catch { /* corps invalide */ }
  if (!bulletinId) return erreur("BULLETIN_REQUIS", "indiquez bulletin_id");

  const url = env("SUPABASE_URL");
  // Lecture avec les droits de l'utilisateur : la sécurité de la base décide
  const utilisateur = createClient(url, env("SUPABASE_ANON_KEY"), {
    global: { headers: { Authorization: autorisation } },
    auth: { persistSession: false },
  });
  const admin = createClient(url, env("SUPABASE_SERVICE_ROLE_KEY"), { auth: { persistSession: false } });

  const { data: b, error } = await utilisateur.from("bulletins_paie")
    .select("id, ferme_id, code, personnel_id, periode_debut, periode_fin, salaire_base, total_gains, total_retenues, net_a_payer, statut, valide_le")
    .eq("id", bulletinId).is("annule_le", null).maybeSingle();
  if (error) return erreur("LECTURE_IMPOSSIBLE", error.message, 400);
  if (!b) return erreur("BULLETIN_INTROUVABLE", "bulletin introuvable, ou votre rôle ne permet pas de le consulter", 404);
  if (b.statut === "brouillon") return erreur("BULLETIN_NON_VALIDE", "validez le bulletin avant d'éditer le PDF", 409);

  // Autorisé : le reste est lu avec le compte serveur
  const [ferme, personnel, lignes, paiements, listes] = await Promise.all([
    admin.from("fermes").select("nom, localite, organisations(nom)").eq("id", b.ferme_id).single(),
    admin.from("personnel").select("nom, prenom, fonction_code, type_contrat_code, date_debut, telephone").eq("id", b.personnel_id).single(),
    admin.from("lignes_paie").select("type, libelle, base, taux, montant").eq("bulletin_id", b.id).is("annule_le", null),
    admin.from("paiements_salaire").select("date_paiement, montant, mode_paiement_code, reference").eq("bulletin_id", b.id)
      .is("annule_le", null).order("date_paiement"),
    admin.from("listes_valeurs").select("liste, code, libelle").in("liste", ["fonction_personnel", "type_contrat", "mode_paiement"])
      .is("organisation_id", null),
  ]);
  for (const r of [ferme, personnel, lignes, paiements, listes]) {
    if (r.error) return erreur("LECTURE_IMPOSSIBLE", r.error.message, 500);
  }
  const libelle = (liste: string, code: string) =>
    listes.data!.find((l) => l.liste === liste && l.code === code)?.libelle ?? code;
  // deno-lint-ignore no-explicit-any
  const org = (ferme.data as any).organisations;

  const donnees: DonneesBulletin = {
    organisation: (Array.isArray(org) ? org[0]?.nom : org?.nom) ?? ferme.data!.nom,
    ferme: ferme.data!.nom,
    localite: ferme.data!.localite,
    code: b.code,
    periode_debut: b.periode_debut,
    periode_fin: b.periode_fin,
    statut: b.statut,
    valide_le: b.valide_le,
    employe: {
      nom: personnel.data!.nom,
      prenom: personnel.data!.prenom,
      fonction: libelle("fonction_personnel", personnel.data!.fonction_code),
      contrat: libelle("type_contrat", personnel.data!.type_contrat_code),
      date_debut: personnel.data!.date_debut,
      telephone: personnel.data!.telephone,
    },
    salaire_base: Number(b.salaire_base),
    total_gains: Number(b.total_gains),
    total_retenues: Number(b.total_retenues),
    net_a_payer: Number(b.net_a_payer),
    lignes: lignes.data!.map((l) => ({ ...l, base: l.base == null ? null : Number(l.base),
                                       taux: l.taux == null ? null : Number(l.taux), montant: Number(l.montant) })),
    paiements: paiements.data!.map((p) => ({ date_paiement: p.date_paiement, montant: Number(p.montant),
                                             mode: libelle("mode_paiement", p.mode_paiement_code), reference: p.reference })),
    genere_le: new Date().toISOString(),
  };

  const pdf = await genererBulletinPdf(donnees);
  const chemin = `${b.ferme_id}/${b.code}.pdf`;
  const envoi = await admin.storage.from("bulletins").upload(chemin, pdf, { contentType: "application/pdf", upsert: true });
  if (envoi.error) return erreur("STOCKAGE_IMPOSSIBLE", envoi.error.message, 500);
  const maj = await admin.from("bulletins_paie").update({ pdf: chemin }).eq("id", b.id);
  if (maj.error) return erreur("ENREGISTREMENT_IMPOSSIBLE", maj.error.message, 500);
  const lien = await admin.storage.from("bulletins").createSignedUrl(chemin, 3600, { download: `${b.code}.pdf` });
  if (lien.error) return erreur("LIEN_IMPOSSIBLE", lien.error.message, 500);

  return json({ bulletin_id: b.id, chemin, url: lien.data.signedUrl, expire_dans_secondes: 3600 });
});
