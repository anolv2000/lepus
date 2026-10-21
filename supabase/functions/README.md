# Fonctions serveur LEPUS

| Fonction | Rôle | Appelée par |
|---|---|---|
| `envoyer-notifications` | Vide la file `public.notifications` et envoie par Firebase Cloud Messaging | pg_cron toutes les 5 min (`lepus.declencher_envoi`) |
| `bulletin-pdf` | Génère le PDF d'un bulletin validé, le range dans le stockage privé `bulletins`, renvoie un lien d'1 h | l'application (propriétaire, comptable) |

L'export CSV n'est pas une fonction serveur : c'est la fonction SQL `rpc_export_csv(ferme, jeu)`
(`reproducteurs`, `portees`, `lots`, `depenses`, `stock`), qui applique les droits de l'utilisateur.

## Qui reçoit quoi (modifiable par chaque utilisateur)

| Catégorie | Par défaut | Moment |
|---|---|---|
| `taches_du_jour` | animalier | chaque matin, 06:15 au Bénin |
| `alertes_critiques` | propriétaire, responsable d'élevage | immédiatement |
| `sante` | agent de santé (rappels de soin, péremptions) | immédiatement |

## Secrets

| Secret | Où | Contenu |
|---|---|---|
| `LEPUS_CLE_ENVOI` | secrets des fonctions **et** coffre de la base (`lepus_cle_envoi`) | clé aléatoire partagée |
| `lepus_url_projet` | coffre de la base | adresse du projet (local : `http://host.docker.internal:54321`) |
| `FCM_SERVICE_ACCOUNT` | secrets des fonctions | JSON du compte de service Firebase |
| `LEPUS_NOTIFICATIONS_SIMULATION` | secrets des fonctions (local) | `1` = rien n'est envoyé, tout est noté « envoyé » |

En local, ces secrets sont dans `supabase/functions/.env` (exclu de Git), créé par `essai_local.sh`.

## Essai local

```bash
supabase db reset && ./supabase/import/importer.sh
./supabase/functions/essai_local.sh            # 1re fois : crée .env puis s'arrête
# autre fenêtre du Terminal, laisser tourner :
supabase functions serve --env-file supabase/functions/.env
./supabase/functions/essai_local.sh            # alerte d'essai + bulletin PAIE-002 en PDF
```

## Tests unitaires (sans réseau)

```bash
deno test --allow-read --allow-write=/tmp supabase/functions/tests/
```

## Mise en ligne (plus tard, sur décision)

Projet Firebase gratuit → compte de service → `supabase secrets set FCM_SERVICE_ACCOUNT="$(cat compte.json)" LEPUS_CLE_ENVOI=…`,
`supabase functions deploy`, puis les deux secrets du coffre avec l'adresse du projet en ligne.
