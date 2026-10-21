# Application LEPUS (Flutter)

iOS et Web d'abord ; Android plus tard. Riverpod (état), go_router (navigation),
supabase_flutter (serveur). Le travail hors connexion (Drift) arrive avec les écrans de saisie.

## Première installation

```bash
cd ~/lepus
./app/installer.sh          # fichiers iOS/Web, bibliothèques, analyse, tests
```

## Lancer (Supabase local démarré)

```bash
./app/lancer.sh web         # Chrome, http://localhost:8080
./app/lancer.sh ios         # simulateur d'iPhone
```

Dans le Terminal où tourne l'application : `r` recharge le code modifié, `q` quitte.

## Se connecter à la ferme reprise de Sheets

1. Dans l'application : « Créer un compte » avec votre e-mail.
2. Puis, dans le Terminal :
   ```bash
   psql "postgresql://postgres:postgres@127.0.0.1:54322/postgres" -v email=VOTRE_EMAIL -f supabase/import/lier_compte.sql
   ```
   Votre compte devient propriétaire de la ferme reprise.

## Organisation du code

| Dossier | Contenu |
|---|---|
| `lib/app/` | configuration, thème, session, routeur |
| `lib/data/` | modèles, lectures Supabase, règles d'affichage |
| `lib/pages/` | écrans : connexion, inscription, fermes, accueil |
| `lib/widgets/` | listes et états réutilisables |
| `test/` | tests sans serveur (`flutter test`) |
