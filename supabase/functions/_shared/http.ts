// LEPUS 2 — Réponses HTTP communes (JSON, CORS pour l'application web).
export const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

export function json(corps: unknown, statut = 200): Response {
  return new Response(JSON.stringify(corps), {
    status: statut,
    headers: { ...CORS, "Content-Type": "application/json; charset=utf-8" },
  });
}

/** Erreur au format des fonctions RPC : { code, message } en français. */
export function erreur(code: string, message: string, statut = 400): Response {
  return json({ code, message }, statut);
}

export function env(nom: string): string {
  const v = Deno.env.get(nom);
  if (!v) throw new Error(`Variable d'environnement manquante : ${nom}`);
  return v;
}
