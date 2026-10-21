// LEPUS 2 — Traitement de la file d'envoi des notifications (logique testable sans réseau).
import type { Message, ResultatEnvoi } from "./fcm.ts";

export interface NotificationReservee {
  id: string;
  titre: string;
  corps: string;
  donnees: Record<string, unknown>;
  jetons: string[];
}

export interface Dependances {
  /** srv_reserver_notifications */
  reserver: (limite: number) => Promise<NotificationReservee[]>;
  /** srv_resultat_notification */
  resultat: (id: string, succes: boolean, erreur: string | null, jetonsInvalides: string[]) => Promise<void>;
  /** Envoi à un appareil (FCM, ou simulation) */
  envoyer: (jeton: string, m: Message) => Promise<ResultatEnvoi>;
}

export interface Bilan {
  traitees: number;
  envoyees: number;
  echecs: number;
  jetons_desactives: number;
}

export async function traiterFile(dep: Dependances, limite = 100, toursMax = 5): Promise<Bilan> {
  const bilan: Bilan = { traitees: 0, envoyees: 0, echecs: 0, jetons_desactives: 0 };
  for (let tour = 0; tour < toursMax; tour++) {
    const lot = await dep.reserver(limite);
    if (lot.length === 0) break;
    for (const n of lot) {
      const invalides: string[] = [];
      const erreurs: string[] = [];
      let succes = false;
      for (const jeton of n.jetons ?? []) {
        try {
          const r = await dep.envoyer(jeton, { titre: n.titre, corps: n.corps, donnees: n.donnees });
          if (r.ok) succes = true;
          else {
            if (r.jetonInvalide) invalides.push(jeton);
            if (r.erreur) erreurs.push(r.erreur);
          }
        } catch (e) {
          erreurs.push(e instanceof Error ? e.message : String(e));
        }
      }
      if ((n.jetons ?? []).length === 0) erreurs.push("Aucun appareil actif");
      await dep.resultat(n.id, succes, succes ? null : [...new Set(erreurs)].join(" ; ") || null, invalides);
      bilan.traitees++;
      if (succes) bilan.envoyees++; else bilan.echecs++;
      bilan.jetons_desactives += invalides.length;
    }
    if (lot.length < limite) break;
  }
  return bilan;
}
