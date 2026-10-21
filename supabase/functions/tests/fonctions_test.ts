// LEPUS 2 — Tests des fonctions serveur (sans réseau ni base).
// Lancer : deno test --allow-read --allow-write=/tmp supabase/functions/tests/
import { deepStrictEqual, match, ok, rejects } from "node:assert/strict";

const assert = (v: unknown) => ok(v);
const assertEquals = (a: unknown, b: unknown) => deepStrictEqual(a, b);
const assertMatch = (s: string, r: RegExp) => match(s, r);
const assertRejects = (f: () => Promise<unknown>, _t: unknown, msg: string) => rejects(f, (e: Error) => e.message.includes(msg));
import { PDFDocument } from "npm:pdf-lib@1.17.1";
import { dateFr, montant, periode, texteSur } from "../_shared/format.ts";
import { type DonneesBulletin, genererBulletinPdf } from "../_shared/bulletin_pdf.ts";
import { type CompteService, envoyerFcm, jetonAcces, messageFcm } from "../_shared/fcm.ts";
import { type NotificationReservee, traiterFile } from "../_shared/file_envoi.ts";

// ---------------------------------------------------------------------
// Mise en forme
// ---------------------------------------------------------------------
Deno.test("montants en francs CFA, séparateur de milliers", () => {
  assertEquals(montant(105000), "105 000 FCFA");
  assertEquals(montant(3718500, false), "3 718 500");
  assertEquals(montant(-2500), "-2 500 FCFA");
  assertEquals(montant(null), "0 FCFA");
});

Deno.test("dates et périodes en français", () => {
  assertEquals(dateFr("2026-07-05"), "05/07/2026");
  assertEquals(periode("2026-06-01", "2026-06-30"), "juin 2026");
  assertEquals(periode("2026-02-01", "2026-02-28"), "février 2026");
  assertEquals(periode("2026-06-01", "2026-06-15"), "du 01/06/2026 au 15/06/2026");
});

Deno.test("texte compatible avec les polices PDF standard", () => {
  assertEquals(texteSur("L’œuf « frais » − 2…"), "L'oeuf \"frais\" - 2...");
  assertEquals(texteSur("Élevage à Tori-Bossito"), "Élevage à Tori-Bossito");
});

// ---------------------------------------------------------------------
// Bulletin PDF (données du bulletin PAIE-002 repris de Sheets)
// ---------------------------------------------------------------------
export const BULLETIN_EXEMPLE: DonneesBulletin = {
  organisation: "Bénin Lapin",
  ferme: "Ferme Bénin Lapin de Tori-Bossito",
  localite: "Tori-Bossito",
  code: "PAIE-002",
  periode_debut: "2026-06-01",
  periode_fin: "2026-06-30",
  statut: "paye",
  valide_le: "2026-07-05T00:00:00Z",
  employe: { nom: "Aizan", prenom: "Anolv", fonction: "Animalier", contrat: "Salarié", date_debut: "2026-03-03", telephone: "5022777433" },
  salaire_base: 75000,
  total_gains: 30000,
  total_retenues: 0,
  net_a_payer: 105000,
  lignes: [
    { type: "prime", libelle: "Primes", base: null, taux: null, montant: 10000 },
    { type: "heures_supp", libelle: "Heures supplémentaires", base: 4, taux: 5000, montant: 20000 },
  ],
  paiements: [{ date_paiement: "2026-07-05", montant: 105000, mode: "Espèces (cash)", reference: "REF-PAY-002" }],
  genere_le: "2026-10-20T20:00:00Z",
};

Deno.test("bulletin de paie : PDF A4 d'une page, métadonnées", async () => {
  const octets = await genererBulletinPdf(BULLETIN_EXEMPLE);
  assertEquals(new TextDecoder().decode(octets.slice(0, 5)), "%PDF-");
  const doc = await PDFDocument.load(octets);
  assertEquals(doc.getPageCount(), 1);
  assertEquals(doc.getTitle(), "Bulletin de paie PAIE-002");
  const { width, height } = doc.getPage(0).getSize();
  assertEquals([Math.round(width), Math.round(height)], [595, 842]);
  await Deno.writeFile("/tmp/bulletin_PAIE-002_exemple.pdf", octets);
});

Deno.test("bulletin : retenues, avance et paiement partiel acceptés", async () => {
  const octets = await genererBulletinPdf({
    ...BULLETIN_EXEMPLE, statut: "paye_partiel", total_retenues: 15500, net_a_payer: 89500,
    lignes: [...BULLETIN_EXEMPLE.lignes,
      { type: "cotisation_salariale", libelle: "Cotisation sociale salariale", base: 105000, taux: 0.036, montant: -3780 },
      { type: "avance_deduite", libelle: "Remboursement d'avance", base: null, taux: null, montant: -11720 }],
    paiements: [{ date_paiement: "2026-07-05", montant: 50000, mode: "Mobile Money", reference: null }],
  });
  assert(octets.length > 1000);
});

// ---------------------------------------------------------------------
// Firebase Cloud Messaging (réseau simulé)
// ---------------------------------------------------------------------
async function compteDeTest(): Promise<CompteService> {
  const paire = await crypto.subtle.generateKey(
    { name: "RSASSA-PKCS1-v1_5", modulusLength: 2048, publicExponent: new Uint8Array([1, 0, 1]), hash: "SHA-256" },
    true, ["sign", "verify"]);
  const pkcs8 = new Uint8Array(await crypto.subtle.exportKey("pkcs8", paire.privateKey));
  const b64 = btoa(String.fromCharCode(...pkcs8)).match(/.{1,64}/g)!.join("\n");
  return {
    project_id: "lepus-test", client_email: "envoi@lepus-test.iam.gserviceaccount.com",
    private_key: `-----BEGIN PRIVATE KEY-----\n${b64}\n-----END PRIVATE KEY-----\n`,
  };
}

Deno.test("FCM : jeton d'accès obtenu avec un JWT signé RS256", async () => {
  const compte = await compteDeTest();
  let assertion = "";
  const faux = (async (_url: string, init: RequestInit) => {
    assertion = new URLSearchParams(init.body as URLSearchParams).get("assertion")!;
    return new Response(JSON.stringify({ access_token: "ya29.test" }), { status: 200 });
  }) as typeof fetch;
  assertEquals(await jetonAcces(compte, faux), "ya29.test");
  const [entete, charge, signature] = assertion.split(".");
  assertEquals(JSON.parse(atob(entete)).alg, "RS256");
  const c = JSON.parse(atob(charge.replace(/-/g, "+").replace(/_/g, "/")));
  assertEquals(c.iss, compte.client_email);
  assertEquals(c.scope, "https://www.googleapis.com/auth/firebase.messaging");
  assertEquals(c.exp - c.iat, 3600);
  assert(signature.length > 300);
});

Deno.test("FCM : authentification refusée → erreur claire", async () => {
  const compte = await compteDeTest();
  const faux = (async () => new Response(JSON.stringify({ error: "invalid_grant", error_description: "Invalid JWT" }),
    { status: 400 })) as typeof fetch;
  await assertRejects(() => jetonAcces(compte, faux), Error, "Authentification Firebase refusée : Invalid JWT");
});

Deno.test("FCM : message avec données en texte, priorité haute", () => {
  const m = messageFcm("jeton-1", { titre: "Alerte critique", corps: "4 décès", donnees: { alerte_id: "a1", n: 4, vide: null } });
  assertEquals(m.message.token, "jeton-1");
  assertEquals(m.message.data, { alerte_id: "a1", n: "4" });
  assertEquals(m.message.android.priority, "HIGH");
});

Deno.test("FCM : jeton désinscrit détecté, autre erreur non", async () => {
  const compte = await compteDeTest();
  const reponse = (statut: number, corps: unknown) => (async () => new Response(JSON.stringify(corps), { status: statut })) as typeof fetch;
  const m = { titre: "t", corps: "c", donnees: {} };
  assertEquals(await envoyerFcm(compte, "a", "j", m, reponse(200, { name: "x" })), { ok: true, jetonInvalide: false });
  const r1 = await envoyerFcm(compte, "a", "j", m, reponse(404, { error: { status: "NOT_FOUND", details: [{ errorCode: "UNREGISTERED" }] } }));
  assertEquals([r1.ok, r1.jetonInvalide, r1.erreur], [false, true, "UNREGISTERED"]);
  const r2 = await envoyerFcm(compte, "a", "j", m, reponse(400, { error: { status: "INVALID_ARGUMENT", message: "The registration token is not a valid FCM registration token" } }));
  assert(r2.jetonInvalide);
  const r3 = await envoyerFcm(compte, "a", "j", m, reponse(503, { error: { status: "UNAVAILABLE" } }));
  assertEquals([r3.ok, r3.jetonInvalide, r3.erreur], [false, false, "UNAVAILABLE"]);
});

// ---------------------------------------------------------------------
// File d'envoi
// ---------------------------------------------------------------------
Deno.test("file d'envoi : succès si au moins un appareil reçoit ; jetons invalides remontés", async () => {
  const lots: NotificationReservee[][] = [[
    { id: "n1", titre: "3 tâches aujourd'hui", corps: "• Palpation", donnees: {}, jetons: ["bon", "mort"] },
    { id: "n2", titre: "Alerte", corps: "x", donnees: {}, jetons: ["mort"] },
    { id: "n3", titre: "Alerte", corps: "x", donnees: {}, jetons: ["panne"] },
  ]];
  const resultats: unknown[] = [];
  const bilan = await traiterFile({
    reserver: () => Promise.resolve(lots.shift() ?? []),
    resultat: (id, succes, err, inv) => { resultats.push({ id, succes, err, inv }); return Promise.resolve(); },
    envoyer: (jeton) => {
      if (jeton === "panne") return Promise.reject(new Error("délai dépassé"));
      return Promise.resolve(jeton === "bon" ? { ok: true, jetonInvalide: false }
                                             : { ok: false, jetonInvalide: true, erreur: "UNREGISTERED" });
    },
  });
  assertEquals(bilan, { traitees: 3, envoyees: 1, echecs: 2, jetons_desactives: 2 });
  assertEquals(resultats, [
    { id: "n1", succes: true, err: null, inv: ["mort"] },
    { id: "n2", succes: false, err: "UNREGISTERED", inv: ["mort"] },
    { id: "n3", succes: false, err: "délai dépassé", inv: [] },
  ]);
});

Deno.test("file d'envoi : plusieurs lots, arrêt quand la file est vide", async () => {
  let appels = 0;
  const bilan = await traiterFile({
    reserver: (limite) => {
      appels++;
      const n = appels <= 2 ? limite : 0;
      return Promise.resolve(Array.from({ length: n }, (_, i) => ({ id: `${appels}-${i}`, titre: "t", corps: "c", donnees: {}, jetons: ["j"] })));
    },
    resultat: () => Promise.resolve(),
    envoyer: () => Promise.resolve({ ok: true, jetonInvalide: false }),
  }, 2);
  assertEquals([bilan.traitees, appels], [4, 3]);
});

Deno.test("aucun texte de date mal formé", () => assertMatch(dateFr("2026-10-20T05:15:00Z"), /^20\/10\/2026$/));
