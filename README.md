# LEPUS — Rabbit Farm Management System

**A production management app for commercial rabbit farms, built end to end by Cyran Aizan: database design, security, backend logic, mobile/web app and deployment.**

LEPUS runs the daily operations of a rabbit farm in Bénin (West Africa): breeding, litters, fattening batches, health, feed stock, slaughter, sales, expenses, payroll and reporting. It replaced a spreadsheet + AppSheet setup and has been **in production since October 2026**.


<!-- Screenshots: add 3–4 images in /screenshots and uncomment
![Home dashboard](screenshots/accueil.png)
![Fattening batches](screenshots/lots.png)
![New sale](screenshots/vente.png)
![Charts](screenshots/graphiques.png)
-->

---

## The problem

A rabbit farm generates a lot of small, time-sensitive events: a doe is mated, palpated 10–14 days later, gives birth around day 31, the litter is weighed weekly, weaned at 4 weeks into fattening batches, treated, fed, slaughtered, sold. On spreadsheets, these events were entered inconsistently, deadlines were missed (late palpations, unweaned litters), and stock, costs and margins were impossible to follow reliably.

## What LEPUS does

| Area | Features |
|---|---|
| **Reproduction** | Mating, palpation, kindling with suggested dates and alerts; gestation window rules; doe status (available, pregnant, nursing, resting) |
| **Litters & batches** | Weekly weighing with growth curves, weaning into fattening batches, transfers, mortality with causes, batch readiness for slaughter by average weight |
| **Health** | Treatments and vaccinations, withdrawal periods that **block sale or slaughter** unless a manager overrides with a recorded reason, mortality investigations and corrective actions |
| **Stock** | Feed and medicine stock (kg/bags, batches, expiry dates), daily rations, days of stock remaining |
| **Slaughter & sales** | Slaughter by number of animals, sales by number or by weight, customers, partial payments and receivables |
| **Finance & HR** | Expenses by category, staff records, advances, payroll with PDF payslips |
| **Management** | Daily task list and alerts, dashboard, charts (headcount, mortality, production, sales), CSV exports |
| **Multi-farm SaaS** | Farm sign-up with approval, staff join requests with a farm code, 7 roles, per-farm settings (ear-tag colours, breeds, thresholds) |

The interface is in **French and English**, amounts in XOF (FCFA), designed for phone, tablet and desktop.

---

## Architecture

```
Flutter app (Web, iOS)  ──►  Supabase
  Riverpod · go_router          ├─ PostgreSQL: 50 tables, 28 views, 70 RPC functions
  fl_chart · intl               ├─ Row Level Security: 7 roles, data isolated per farm
                                ├─ pg_cron: daily control job (alerts & tasks)
                                ├─ Edge Functions (Deno): PDF payslips, push notifications
                                └─ Storage: farm logos, CSV exports (signed links)
Hosting: Netlify (web) · Supabase Cloud (EU)
```

### Key design decisions

- **Business rules live in the database.** Every write goes through a `SECURITY DEFINER` PL/pgSQL function (`rpc_*`) that checks the caller's role, validates the rule and writes all related records in one transaction. The app cannot bypass a rule, and any future client (Android, API) gets the same guarantees.
- **Ledger instead of counters.** Headcounts are never stored as a number that gets updated: they are computed from an append-only `mouvements_effectif` ledger (birth, weaning, transfer, mortality, sale, slaughter…). Totals are always explainable and auditable.
- **Idempotent operations.** Each form submission carries an operation UUID; replaying it (poor network in rural Bénin) returns the first result instead of creating a duplicate.
- **Soft cancellation with reasons.** Records are cancelled, not deleted (`annule_le`, `annule_par`, `motif_annulation`), and cancelling a sale or a slaughter reverses its effects (animals return to the batch, expense cancelled).
- **Configurable, not custom.** Anything specific to one farm (breeds, ear-tag colours, thresholds, payroll rates, lists) is configuration; a shared standard catalogue serves every farm.

---

## Quality

- **~600 automated database checks** in 23 SQL verification scripts (business rules, permissions per role, edge cases), each running in a rolled-back transaction.
- **107 Flutter unit tests** on business helpers (amounts, weights, validations, growth curves).
- **24 versioned migrations**, applied to a local Docker database first, then promoted to production with the Supabase CLI.
- Two real bugs from the original specification were caught and fixed by these checks before production.

## Data migration

The farm's history (animals, matings, litters, mortality, expenses) was migrated from Google Sheets with SQL import scripts, a list of data-quality questions answered by the owner, and reconciliation checks before the production switch-over on 23 October 2026.

---

## Repository layout

```
supabase/
  migrations/      24 versioned SQL migrations (schema, RLS, business functions, views)
  verifications/   23 SQL verification scripts (~600 automated checks)
  functions/       Edge Functions: PDF payslips, push notifications
  import/          migration scripts from the original Google Sheets (raw data not included)
app/
  lib/             Flutter app: data layer, pages, widgets, French/English texts
  test/            unit tests
```

## Selected excerpts

**Recording a slaughter — role check, withdrawal period, ledger entry, task closing, all in one transaction (simplified):**

```sql
create or replace function public.rpc_enregistrer_abattage(p_operation_id uuid, p_ferme_id uuid, p_abattage jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_res jsonb; v_lot record; v_nombre int := (p_abattage ->> 'nombre')::int; v_fin date;
begin
  v_res := lepus.operation_deja_faite(p_operation_id); if v_res is not null then return v_res; end if;
  perform lepus.exiger_role(p_ferme_id, lepus.roles('elevage_s'));

  select * into v_lot from public.lots where id = (p_abattage ->> 'lot_id')::uuid and ferme_id = p_ferme_id;
  if v_nombre is null or v_nombre < 1 then perform lepus.erreur('NOMBRE_INVALIDE', 'enter the number slaughtered'); end if;

  -- A treated batch cannot be slaughtered for consumption before its withdrawal period ends
  select max(fin_delai_attente) into v_fin from public.interventions_sanitaires
  where lot_id = v_lot.id and annule_le is null and fin_delai_attente > current_date;
  if v_fin is not null and p_abattage ->> 'motif_derogation' is null then
    perform lepus.erreur('DELAI_ATTENTE', format('batch %s treated: slaughter blocked until %s', v_lot.code, v_fin));
  end if;

  perform lepus.reserver_effectif('lot', v_lot.id, current_date, v_nombre);   -- enough animals?
  insert into public.mouvements_effectif (ferme_id, date_mouvement, type, quantite, source_lot_id)
  values (p_ferme_id, current_date, 'abattage', v_nombre, v_lot.id);
  perform lepus.cloturer_lot_si_vide(v_lot.id, current_date);
  perform lepus.clore_taches('lot', v_lot.id, array['abattage']);
  -- …
end $$;
```

**Verification script style:**

```sql
select pg_temp.doit_echouer(format($$select public.rpc_enregistrer_abattage(gen_random_uuid(), %L,
  '{"lot_id": "%s", "nombre": 11}')$$, :'ferme', :'L1'),
  'EFFECTIF_INSUFFISANT', 'Cannot slaughter more than the batch holds');
select pg_temp.verifier(lepus.effectif('lot', :'L1', null) = 6, 'Batch headcount: 6');
```

---

## Tech stack

**Database & backend:** PostgreSQL, PL/pgSQL, Row Level Security, Supabase (Auth, Storage, Edge Functions), pg_cron
**App:** Flutter / Dart, Riverpod, go_router, fl_chart, i18n (FR/EN)
**Tooling:** Supabase CLI, Docker, Git/GitHub, psql, Netlify

## About me

**Cyran Aizan** — SQL Server Database Administrator with 10+ years in database administration (SQL Server, Azure SQL, Oracle, MySQL), Power BI and automation. Certified Azure Database Administrator (DP-300) and CompTIA Security+. Bilingual English / French.

[LinkedIn](https://www.linkedin.com/in/cyran-aizan-allagbe/) · [Email](mailto:anolv2000@gmail.com)

## License

Copyright © 2026 Cyran Aizan. All rights reserved. The code is published for viewing only; see [LICENSE](LICENSE).
