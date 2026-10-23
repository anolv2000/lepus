# LEPUS 2 — Bascule en production (23/10/2026)

La ferme passe de Google Sheets à LEPUS. On garde les derniers chiffres du
classeur (pas de comptage physique) ; le stock repart de zéro et la ferme
saisit ses entrées dans LEPUS.

Aucune de ces étapes ne demande de donner un mot de passe ou une clé secrète
à Claude.

## 1. Export final de Google Sheets

1. Prévenir la ferme : **plus aucune saisie dans Sheets** après l'export.
2. Google Sheets › Fichier › Télécharger › Microsoft Excel (.xlsx).
   Enregistrer sous `~/lepus/supabase/import/donnees/Elevage_Lapins_Gestion_V1_4.xlsx`.
3. Convertir :
   ```bash
   cd ~/lepus
   python3 supabase/import/extraire_sheets.py supabase/import/donnees/Elevage_Lapins_Gestion_V1_4.xlsx \
           supabase/import/donnees/10_donnees_sheets.sql
   ```

## 2. Essai sur la base locale

```bash
cd ~/lepus
supabase db reset                 # efface les essais locaux
./supabase/import/importer.sh
```

- Partie A du rapport : toutes les lignes « OK ».
- Si le script s'arrête sur une **nouvelle dépense sans catégorie** (lignes
  ajoutées depuis le 20/10), envoyer le message à Claude, qui complète
  `20_decisions.sql`.
- Envoyer `supabase/import/donnees/rapport_reprise.txt` à Claude pour relecture.

## 3. Projet Supabase de production

1. supabase.com › **New project** : nom `lepus-prod`, région **West EU (Paris)**,
   mot de passe de la base gardé dans votre gestionnaire de mots de passe.
2. Authentication › Sign In / Providers › Email : **décocher « Confirm email »**.
   (Le service d'e-mail fourni par Supabase n'envoie qu'aux membres de
   l'équipe Supabase et très peu par heure. On le réactivera avec un service
   d'e-mail à nous. L'accès reste protégé : chaque demande d'adhésion est
   acceptée par le propriétaire.)
3. Envoyer le schéma :
   ```bash
   cd ~/lepus
   supabase link --project-ref <ref de lepus-prod>   # demande le mot de passe de la base
   supabase db push
   ```
   Pour revenir ensuite au projet d'essai : `supabase link --project-ref fgqgqkjhsthwkvbsumor`.

## 4. Compte du propriétaire

Supabase (lepus-prod) › Authentication › Users › **Add user › Create new user** :
`anolv2000@gmail.com`, un mot de passe, **Auto Confirm User** coché.

## 5. Reprise en production (une seule fois)

1. Supabase › **Connect** › Direct › **Session pooler** : copier la chaîne et
   **retirer le mot de passe** : `postgresql://postgres.<ref>@aws-…pooler.supabase.com:5432/postgres`
   (le script le demande sans l'afficher ; il ne reste ni dans la commande ni dans l'historique).
2. ```bash
   cd ~/lepus
   ./supabase/import/importer.sh --production "postgresql://postgres.<ref>@aws-…pooler.supabase.com:5432/postgres"
   ```
   Saisir le mot de passe, puis taper `BASCULE`. Partie A du rapport : tout « OK ».
3. Supabase › SQL Editor : coller `supabase/snippets/administrateur_lepus.sql`,
   remplacer l'adresse par `anolv2000@gmail.com`, lancer. Puis :
   ```sql
   update public.profils set prenom = 'Cyran', nom = 'Aizan'
   where lower(email) = 'anolv2000@gmail.com';
   ```

## 6. Version web (Netlify)

1. `./app/publier_web.sh` : la 1re fois, donner l'adresse de lepus-prod et sa
   **clé publique** (Project Settings › API Keys › Publishable key — jamais la clé secrète).
2. Glisser le dossier `app/build/web` sur https://app.netlify.com/drop
   (créer le compte Netlify). Site configuration › Change site name : `lepus-benin`.
3. Supabase › Authentication › URL Configuration :
   Site URL = `https://lepus-benin.netlify.app` (ajouter aussi cette adresse aux Redirect URLs).
4. Mises à jour suivantes : relancer `./app/publier_web.sh`, puis glisser
   `app/build/web` sur la page **Deploys** du site.

## 7. À la ferme, dès l'ouverture

- Paramètres › Ferme : le **code de la ferme** à donner à l'équipe.
- Chacun : « Créer un compte » › **Je rejoins une ferme** › ferme, code, rôle.
  Le propriétaire accepte chaque demande dans **Personnel**.
- **Stock** : saisir les entrées (sacs de granulés, vaccins, vitamines) ; le stock part de zéro.
- **Reproduction** : saisir les mises bas de **J-A082** (saillie du 13/08) et **A058** (29/08).
- Lots **005** et **006** : créés pour les sevrages non saisis ; corriger les effectifs si besoin.

## Plus tard

Notifications sur téléphone (projet Firebase), fonctions bulletin-pdf et
envoi des notifications (`supabase functions deploy`), service d'e-mail
pour la confirmation des comptes, application Android et iPhone.
