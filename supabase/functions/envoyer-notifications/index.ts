// =====================================================================
// LEPUS 2 — Fonction serveur « envoyer-notifications »
// Vide la file public.notifications et envoie chaque message par Firebase
// Cloud Messaging. Appelée toutes les 5 minutes par pg_cron (lepus.declencher_envoi)
// et juste après la préparation des résumés du matin.
//
// Secrets :
//   LEPUS_CLE_ENVOI          clé partagée avec le coffre de la base (obligatoire)
//   FCM_SERVICE_ACCOUNT      JSON du compte de service Firebase
//   LEPUS_NOTIFICATIONS_SIMULATION=1   développement : rien n'est envoyé, tout est noté « envoyé »
// =====================================================================
import { createClient } from "npm:@supabase/supabase-js@2";
import { type CompteService, envoyerFcm, jetonAcces } from "../_shared/fcm.ts";
import { type NotificationReservee, traiterFile } from "../_shared/file_envoi.ts";
import { env, erreur, json } from "../_shared/http.ts";

Deno.serve(async (req) => {
  if (req.method !== "POST") return erreur("METHODE_INVALIDE", "utilisez POST", 405);

  // Seuls la base (pg_cron) et l'administrateur peuvent déclencher l'envoi
  const jeton = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
  const autorises = [Deno.env.get("LEPUS_CLE_ENVOI"), Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")].filter(Boolean);
  if (!jeton || !autorises.includes(jeton)) return erreur("NON_AUTORISE", "clé d'envoi invalide", 401);

  const simulation = Deno.env.get("LEPUS_NOTIFICATIONS_SIMULATION") === "1";
  const brut = Deno.env.get("FCM_SERVICE_ACCOUNT");
  if (!simulation && !brut) {
    return erreur("FCM_NON_CONFIGURE", "secret FCM_SERVICE_ACCOUNT absent : les messages restent en file", 503);
  }

  const admin = createClient(env("SUPABASE_URL"), env("SUPABASE_SERVICE_ROLE_KEY"), {
    auth: { persistSession: false },
  });

  let compte: CompteService | null = null;
  let acces: string | null = null;
  if (!simulation) {
    try {
      compte = JSON.parse(brut!) as CompteService;
      acces = await jetonAcces(compte);
    } catch (e) {
      return erreur("FCM_AUTHENTIFICATION", e instanceof Error ? e.message : String(e), 502);
    }
  }

  try {
    const bilan = await traiterFile({
      reserver: async (limite) => {
        const { data, error } = await admin.rpc("srv_reserver_notifications", { p_limite: limite });
        if (error) throw new Error(error.message);
        return (data ?? []) as NotificationReservee[];
      },
      resultat: async (id, succes, err, invalides) => {
        const { error } = await admin.rpc("srv_resultat_notification", {
          p_id: id, p_succes: succes, p_erreur: simulation && succes ? "Simulation : aucun envoi réel" : err,
          p_jetons_invalides: invalides,
        });
        if (error) throw new Error(error.message);
      },
      envoyer: async (jetonAppareil, m) => {
        if (simulation) {
          console.log(`[simulation] ${jetonAppareil.slice(0, 12)}… « ${m.titre} » ${m.corps.replaceAll("\n", " / ")}`);
          return { ok: true, jetonInvalide: false };
        }
        return await envoyerFcm(compte!, acces!, jetonAppareil, m);
      },
    });
    return json({ simulation, ...bilan });
  } catch (e) {
    console.error(e);
    return erreur("ENVOI_ERREUR", e instanceof Error ? e.message : String(e), 500);
  }
});
