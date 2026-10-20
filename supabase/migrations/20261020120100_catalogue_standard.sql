-- =====================================================================
-- LEPUS 2 — Migration 2 : catalogue standard
-- Données communes à toutes les fermes (organisation_id / ferme_id null).
-- Chaque organisation peut ajouter ses propres valeurs ; elles ne modifient
-- jamais le catalogue standard.
-- =====================================================================

-- ---------------------------------------------------------------------
-- Races standard
-- ---------------------------------------------------------------------
insert into public.races (organisation_id, code, nom, type) values
  (null, 'NZW',     'Néo-Zélandais',                       'pure'),
  (null, 'CAL',     'Californien',                         'pure'),
  (null, 'PAP',     'Papillon français',                   'pure'),
  (null, 'GPAP',    'Grand Papillon',                      'pure'),
  (null, 'HYB',     'Hybride',                             'croisement'),
  (null, 'NZWxCAL', 'Croisé Néo-Zélandais × Californien',  'croisement'),
  (null, 'LOC',     'Locale',                              'locale');

-- ---------------------------------------------------------------------
-- Courbes de croissance standard (60 points repris de 01b_Courbe_Croissance)
-- Pas de point avant 28 jours : à compléter pour les pesées avant sevrage.
-- ---------------------------------------------------------------------
insert into public.courbes_croissance (organisation_id, race_id, age_jours, poids_attendu_kg)
select null, r.id, c.age, c.poids
from (values
  ('NZW',28,0.60),('NZW',35,0.85),('NZW',42,1.15),('NZW',49,1.40),('NZW',56,1.70),
  ('NZW',63,1.90),('NZW',70,2.10),('NZW',77,2.30),('NZW',84,2.50),('NZW',90,2.60),
  ('CAL',28,0.55),('CAL',35,0.80),('CAL',42,1.10),('CAL',49,1.35),('CAL',56,1.60),
  ('CAL',63,1.85),('CAL',70,2.05),('CAL',77,2.25),('CAL',84,2.40),('CAL',90,2.50),
  ('NZWxCAL',28,0.60),('NZWxCAL',35,0.90),('NZWxCAL',42,1.20),('NZWxCAL',49,1.50),('NZWxCAL',56,1.80),
  ('NZWxCAL',63,2.05),('NZWxCAL',70,2.25),('NZWxCAL',77,2.45),('NZWxCAL',84,2.60),('NZWxCAL',90,2.70),
  ('PAP',28,0.65),('PAP',35,0.90),('PAP',42,1.20),('PAP',49,1.50),('PAP',56,1.80),
  ('PAP',63,2.05),('PAP',70,2.30),('PAP',77,2.50),('PAP',84,2.70),('PAP',90,2.85),
  ('GPAP',28,0.65),('GPAP',35,0.95),('GPAP',42,1.25),('GPAP',49,1.55),('GPAP',56,1.85),
  ('GPAP',63,2.10),('GPAP',70,2.35),('GPAP',77,2.60),('GPAP',84,2.80),('GPAP',90,3.00),
  ('HYB',28,0.60),('HYB',35,0.85),('HYB',42,1.15),('HYB',49,1.40),('HYB',56,1.70),
  ('HYB',63,1.95),('HYB',70,2.15),('HYB',77,2.35),('HYB',84,2.50),('HYB',90,2.60)
) as c(code, age, poids)
join public.races r on r.code = c.code and r.organisation_id is null;

-- ---------------------------------------------------------------------
-- Listes de valeurs standard
-- ---------------------------------------------------------------------
insert into public.listes_valeurs (organisation_id, liste, code, libelle, ordre) values
  -- Causes de mortalité (reprises de 01_Listes_Parametres)
  (null, 'cause_mortalite', 'maladie',          'Maladie', 1),
  (null, 'cause_mortalite', 'accident',         'Accident', 2),
  (null, 'cause_mortalite', 'stress_thermique', 'Stress thermique / coup de chaleur', 3),
  (null, 'cause_mortalite', 'predation',        'Prédation', 4),
  (null, 'cause_mortalite', 'inconnue',         'Cause inconnue', 5),
  (null, 'cause_mortalite', 'autre',            'Autre', 9),
  -- Motifs d'adoption
  (null, 'motif_adoption', 'mere_morte',        'Mère morte', 1),
  (null, 'motif_adoption', 'manque_lait',       'Manque de lait', 2),
  (null, 'motif_adoption', 'portee_nombreuse',  'Portée trop nombreuse', 3),
  (null, 'motif_adoption', 'egalisation',       'Égalisation des portées', 4),
  (null, 'motif_adoption', 'autre',             'Autre', 9),
  -- Modes de paiement
  (null, 'mode_paiement', 'especes',            'Espèces (cash)', 1),
  (null, 'mode_paiement', 'mobile_money',       'Mobile Money', 2),
  (null, 'mode_paiement', 'cheque',             'Chèque bancaire', 3),
  (null, 'mode_paiement', 'virement',           'Virement', 4),
  (null, 'mode_paiement', 'autre',              'Autre', 9),
  -- Catégories de dépense
  (null, 'categorie_depense', 'aliments',       'Aliments', 1),
  (null, 'categorie_depense', 'sante',          'Santé (vaccins, médicaments, vétérinaire)', 2),
  (null, 'categorie_depense', 'personnel',      'Personnel (créée par la paie uniquement)', 3),
  (null, 'categorie_depense', 'transport',      'Transport', 4),
  (null, 'categorie_depense', 'materiel',       'Matériel et équipement', 5),
  (null, 'categorie_depense', 'entretien',      'Entretien et réparations', 6),
  (null, 'categorie_depense', 'construction',   'Construction et aménagement', 7),
  (null, 'categorie_depense', 'achat_animaux',  'Achat d''animaux', 8),
  (null, 'categorie_depense', 'autres',         'Autres', 9),
  -- Catégories de recette (encaissements)
  (null, 'categorie_recette', 'vente',          'Vente', 1),
  (null, 'categorie_recette', 'subvention',     'Subvention', 2),
  (null, 'categorie_recette', 'autre',          'Autre recette', 9),
  -- Types d'intervention sanitaire
  (null, 'type_intervention', 'curatif',        'Traitement curatif', 1),
  (null, 'type_intervention', 'preventif',      'Traitement préventif', 2),
  (null, 'type_intervention', 'vaccin',         'Vaccin', 3),
  (null, 'type_intervention', 'vitamine',       'Vitamine', 4),
  (null, 'type_intervention', 'complement',     'Complément', 5),
  (null, 'type_intervention', 'autre',          'Autre', 9),
  -- Fonctions du personnel
  (null, 'fonction_personnel', 'animalier',     'Animalier', 1),
  (null, 'fonction_personnel', 'agent_sante',   'Agent de santé animale', 2),
  (null, 'fonction_personnel', 'gestionnaire',  'Gestionnaire', 3),
  (null, 'fonction_personnel', 'proprietaire',  'Propriétaire', 4),
  (null, 'fonction_personnel', 'prestataire',   'Prestataire externe', 5),
  (null, 'fonction_personnel', 'autre',         'Autre', 9),
  -- Types de contrat
  (null, 'type_contrat', 'salarie',             'Salarié', 1),
  (null, 'type_contrat', 'occasionnel',         'Prestataire occasionnel', 2),
  (null, 'type_contrat', 'veterinaire_externe', 'Vétérinaire externe', 3),
  (null, 'type_contrat', 'autre',               'Autre', 9);

-- ---------------------------------------------------------------------
-- Paramètres par défaut (une ferme peut les remplacer par sa propre ligne)
-- ---------------------------------------------------------------------
insert into public.parametres (ferme_id, cle, valeur, unite, libelle) values
  (null, 'delai_palpation',               12,   'jours', 'Délai entre saillie et palpation'),
  (null, 'duree_gestation',               31,   'jours', 'Durée de gestation (date de mise bas suggérée)'),
  (null, 'fenetre_mise_bas_min',          28,   'jours', 'Mise bas acceptée au plus tôt après la saillie'),
  (null, 'fenetre_mise_bas_max',          35,   'jours', 'Mise bas acceptée au plus tard après la saillie'),
  (null, 'age_sevrage',                   30,   'jours', 'Âge de sevrage suggéré'),
  (null, 'age_min_saillie_femelle',       150,  'jours', 'Âge minimal d''une femelle pour la saillie (5 mois)'),
  (null, 'age_min_saillie_male',          150,  'jours', 'Âge minimal d''un mâle pour la saillie (5 mois)'),
  (null, 'intervalle_pesee_portee',       7,    'jours', 'Intervalle des pesées de portée jusqu''au sevrage'),
  (null, 'delai_relance_tache',           2,    'jours', 'Alerte si une tâche (palpation, pesée) n''est pas saisie après ce délai'),
  (null, 'seuil_mortalite_naissance',     0.20, 'ratio', 'Alerte si morts-nés / nés totaux dépasse ce seuil'),
  (null, 'seuil_mortalite_lot',           0.15, 'ratio', 'Alerte si le taux de mortalité d''un lot dépasse ce seuil'),
  (null, 'seuil_mortalite_reproducteurs', 0.10, 'ratio', 'Alerte si le taux de mortalité des reproducteurs dépasse ce seuil'),
  (null, 'seuil_deces_jour_groupe',       3,    'lapins', 'Alerte si ce nombre de décès est atteint le même jour dans un groupe'),
  (null, 'tolerance_ecart_poids',         0.10, 'ratio', 'Écart toléré entre poids réel et poids attendu'),
  (null, 'delai_alerte_rappel_soin',      7,    'jours', 'Prévenir avant la date de rappel d''un soin'),
  (null, 'delai_alerte_peremption',       30,   'jours', 'Prévenir avant la péremption d''un produit');
