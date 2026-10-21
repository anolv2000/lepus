#!/usr/bin/env python3
"""
LEPUS 2 — Phase 2, étape 4 : extraction de l'export Google Sheets (V1) vers SQL.

Lit le classeur .xlsx exporté depuis Google Sheets et écrit un fichier SQL
qui crée le schéma « import » et y copie les onglets de saisie TELS QUELS
(colonnes en texte, numéro de ligne Excel conservé). Aucune donnée n'est
interprétée ici : toutes les règles de reprise sont dans 30_reprise.sql.

Usage :
    pip3 install openpyxl
    python3 extraire_sheets.py donnees/Elevage_Lapins_Gestion_V1_3.xlsx donnees/10_donnees_sheets.sql

Le fichier produit se relance sans risque : il recrée seulement les tables
de staging du schéma « import » (jamais les tables de l'application).
"""
import datetime
import hashlib
import re
import sys
import unicodedata

import openpyxl

# Onglets de saisie repris (les onglets calculés — bilans, tableaux de bord — ne le sont pas).
ONGLETS = [
    "02_Utilisateurs_Roles", "03_Personnel", "04_Reproducteurs", "05_Reproduction",
    "06_Croissance", "06a_Suivi_Portees", "07_Lots_Engraissement", "08_Suivi_Medical",
    "09_Mortalites", "10_Depenses", "11_Recettes", "12_Stocks_Mouvements",
    "13_Stocks_Actuel", "14_Effectifs", "19_Passages_Veterinaire", "20_Paie",
]


def nom_sql(texte):
    """« Date_MiseBas_Reelle » → date_misebas_reelle ; « Sexe (auto) » → sexe_auto."""
    t = unicodedata.normalize("NFKD", str(texte)).encode("ascii", "ignore").decode()
    t = re.sub(r"[^0-9a-zA-Z]+", "_", t).strip("_").lower()
    return t or "colonne"


def nom_table(onglet):
    return "v1_" + nom_sql(onglet)


def valeur(v):
    if v is None:
        return None
    if isinstance(v, datetime.datetime):
        return v.date().isoformat() if v.time() == datetime.time(0) else v.isoformat(sep=" ")
    if isinstance(v, (datetime.date, datetime.time)):
        return v.isoformat()
    if isinstance(v, float):
        return str(int(v)) if v.is_integer() else repr(v)
    s = str(v).strip()
    return s if s != "" else None


def litteral(v):
    return "null" if v is None else "'" + v.replace("'", "''") + "'"


def main(source, cible):
    with open(source, "rb") as f:
        empreinte = hashlib.sha256(f.read()).hexdigest()
    wb = openpyxl.load_workbook(source, data_only=True, read_only=True)
    out = [
        "-- Généré par extraire_sheets.py — ne pas modifier à la main.",
        f"-- Source : {source.split('/')[-1]}  (sha256 {empreinte})",
        "set client_min_messages = warning;",
        "begin;",
        "create schema if not exists import;",
        "revoke all on schema import from public;",
        "do $$ begin",
        "  if exists (select 1 from pg_roles where rolname = 'anon') then",
        "    execute 'revoke all on schema import from anon, authenticated';",
        "  end if;",
        "end $$;",
        "create table if not exists import.sources (",
        "  id bigint generated always as identity primary key,",
        "  fichier text not null, sha256 text not null, extrait_le timestamptz not null default now());",
        f"insert into import.sources (fichier, sha256) values ({litteral(source.split('/')[-1])}, '{empreinte}');",
    ]
    for onglet in ONGLETS:
        if onglet not in wb.sheetnames:
            raise SystemExit(f"Onglet manquant dans l'export : {onglet}")
        lignes = list(wb[onglet].iter_rows(values_only=True))
        entetes = [nom_sql(h) if h is not None else None for h in lignes[0]]
        colonnes = [(i, h) for i, h in enumerate(entetes) if h is not None]
        vus = set()
        for _, h in colonnes:
            if h in vus:
                raise SystemExit(f"Colonne en double dans {onglet} : {h}")
            vus.add(h)
        table = "import." + nom_table(onglet)
        out.append(f"drop table if exists {table};")
        out.append(f"create table {table} (_ligne integer primary key, "
                   + ", ".join(f'"{h}" text' for _, h in colonnes) + ");")
        valeurs = []
        for n, ligne in enumerate(lignes[1:], start=2):
            d = {h: valeur(ligne[i]) if i < len(ligne) else None for i, h in colonnes}
            # Ligne vide (seulement un RecordID ou des formules « (auto) ») : ignorée
            if all(v is None for k, v in d.items() if k != "recordid" and not k.endswith("_auto")):
                continue
            valeurs.append("(" + str(n) + ", " + ", ".join(litteral(d[h]) for _, h in colonnes) + ")")
        if valeurs:
            out.append(f"insert into {table} values\n  " + ",\n  ".join(valeurs) + ";")
        out.append(f"-- {onglet} : {len(valeurs)} ligne(s)")
    out.append("commit;")
    with open(cible, "w", encoding="utf-8") as f:
        f.write("\n".join(out) + "\n")
    print(f"{cible} écrit ({len(ONGLETS)} onglets).")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        raise SystemExit(__doc__)
    main(sys.argv[1], sys.argv[2])
