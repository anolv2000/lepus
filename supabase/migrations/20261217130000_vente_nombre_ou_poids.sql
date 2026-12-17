-- LEPUS — Vente : au nombre de sujets ou au poids (17/12/2026)
--   * Nouveau produit « lapin_abattu » (Lapins abattus) : viande des lapins abattus d'un lot,
--     sans passage au congélateur. Les lapins ont déjà quitté le lot à l'abattage : la vente
--     ne touche ni l'effectif ni le congélateur.
--     On saisit SOIT le nombre de lapins (prix par lapin), SOIT le poids vendu (prix du kg).
--   * Lapins vivants / reproducteurs : vente au nombre (prix par tête) ou au poids (prix du kg) ;
--     le nombre reste obligatoire, il fait sortir les lapins du lot.
--   * « Viande (congélateur) » reste possible pour le stock existant.

alter table public.vente_lignes drop constraint vente_lignes_type_produit_check;
alter table public.vente_lignes add constraint vente_lignes_type_produit_check check (type_produit in (
  'lapin_vif','reproducteur','carcasse','viande','lapin_abattu','fumier','peau','autre'));

-- La quantité peut manquer pour des lapins abattus vendus au poids
alter table public.vente_lignes alter column quantite drop not null;
alter table public.vente_lignes add constraint vente_lignes_quantite_ou_poids_ck
  check (quantite is not null or (type_produit = 'lapin_abattu' and poids_total_kg is not null));
alter table public.vente_lignes add constraint vente_lignes_lapin_abattu_ck
  check (type_produit <> 'lapin_abattu' or quantite is null or quantite = trunc(quantite));

create or replace view public.v_export_ventes with (security_invoker = true) as
select v.ferme_id, v.code as "Vente", to_char(v.date_vente, 'DD/MM/YYYY') as "Date", t.nom as "Client",
       case vl.type_produit when 'lapin_vif' then 'Lapins vivants' when 'reproducteur' then 'Reproducteur'
            when 'carcasse' then 'Carcasses' when 'viande' then 'Viande (congélateur)' when 'lapin_abattu' then 'Lapins abattus'
            when 'fumier' then 'Fumier' when 'peau' then 'Peaux' else 'Autre' end as "Produit",
       coalesce('Lot ' || lo.code, po.code, an.code) as "Origine", vl.quantite as "Quantité",
       vl.poids_total_kg as "Poids (kg)", vl.prix_unitaire as "Prix unitaire", vl.montant as "Montant (FCFA)",
       case v.statut when 'validee' then 'Validée' when 'annulee' then 'Annulée' else 'Brouillon' end as "Statut"
from public.ventes v
join public.vente_lignes vl on vl.vente_id = v.id and vl.annule_le is null
left join public.tiers t on t.id = v.client_id
left join public.lots lo on lo.id = vl.lot_id
left join public.portees po on po.id = vl.portee_id
left join public.animaux an on an.id = vl.animal_id;
