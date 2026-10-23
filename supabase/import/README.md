# Reprise de l'historique Google Sheets

Phase 2, étape 4. Ces scripts copient l'historique de l'ancien classeur
(Google Sheets / AppSheet) dans la base LEPUS 2.

## Fichiers

| Fichier | Rôle | Dans Git |
|---|---|---|
| `extraire_sheets.py` | Convertit l'export `.xlsx` en SQL, sans rien interpréter | oui |
| `donnees/10_donnees_sheets.sql` | Données brutes (schéma `import`), produites par le script ci-dessus | **non** |
| `20_decisions.sql` | **Les choix de reprise** (les 10 questions, les catégories de dépenses…) : le seul fichier à modifier | oui |
| `30_reprise.sql` | Transformation vers les tables de l'application, en une seule transaction | oui |
| `40_controle_reprise.sql` | Rapprochement avec Sheets (bloquant) et points à vérifier (informatif) | oui |
| `importer.sh` | Enchaîne 10 → 20 → 30 → 40 sur la base **locale** uniquement | oui |

Le dossier `donnees/` contient des informations personnelles (téléphones,
salaires) : il est exclu de Git.

## Lancer la reprise (base locale)

```bash
cd ~/lepus
supabase start                      # Docker ouvert
supabase db reset                   # base vide + migrations
./supabase/import/importer.sh       # reprise + rapport
```

Le rapport s'affiche et est enregistré dans `supabase/import/donnees/rapport_reprise.txt`.
Partie A : chaque ligne doit être « OK » (sinon le script s'arrête).
Partie B : les points à vérifier, à relire.

## Changer un choix

1. Modifier `20_decisions.sql` (par exemple `q10_paie_creer_depenses` à `oui`,
   ou `confirme = true` pour un parent).
2. Relancer `supabase db reset` puis `./supabase/import/importer.sh`.

La reprise refuse de tourner deux fois sur la même ferme (`REPRISE_DEJA_FAITE`) :
rien n'est jamais supprimé ni écrasé.

## Nouvel export Sheets

```bash
pip3 install openpyxl
python3 supabase/import/extraire_sheets.py ~/Downloads/Elevage_Lapins_Gestion_V1_4.xlsx \
        supabase/import/donnees/10_donnees_sheets.sql
```

Puis relancer la reprise comme ci-dessus. Les nouvelles lignes de dépenses
devront recevoir une catégorie dans `20_decisions.sql` (le script le signale).

## Choix confirmés par le propriétaire (23/10/2026)

| Question | Décision |
|---|---|
| 1. MORT-001 (lot « 004 » inexistant) | Ignorée (`q1_mortalites_ignorees`) |
| 3. Portées sans sevrage saisi | Sevrées à 28 jours, vers des lots créés à la reprise (un par vague de sevrage) ; effectifs à confirmer au comptage |
| 4. Femelles achetées | Âge estimé à 4 mois à l'achat |
| 5. Parents écrits à la main | A037, A082, 021, A013 reliés ; les ambigus restent non reliés |
| 6. SAI-5ed6f7bc (gestation de 19 jours) | Supprimée, avec sa portée (table `saillies_exclues`) |
| 7. DEP-104 | 26 000 FCFA |
| 9. DEP-038 | Achat d'animaux |
| 8 et 13. Stock | Aucun mouvement repris : la ferme repart des entrées (stock de départ à zéro) |
| 10. Paie | Aucun bulletin ni paiement repris |
| 11. Saillie en double | Supprimée (non reprise) |
| DEP-019 / 040 / 041 | Santé / Matériel / Entretien |
| J-A082 (13/08) et A058 (29/08) | Mises bas réelles non saisies : à saisir dans l'application après la bascule |

## Règles appliquées

- Chaque donnée reprise garde son identifiant Sheets dans `ancien_id` et la
  mention « Reprise Sheets » dans ses observations.
- La reprise passe par les contraintes et déclencheurs de l'application, mais
  ne crée ni tâches ni alertes pour le passé.
- Rien n'est supprimé dans la base : les lignes de Sheets écartées par décision (doublon, SAI-5ed6f7bc, MORT-001) ne sont simplement pas reprises.
- La base en ligne `lepus-dev` n'est jamais touchée par ces scripts.
