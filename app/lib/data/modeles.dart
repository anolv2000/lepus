// Modèles lus depuis Supabase (noms de colonnes de la base, en français).

/// Une ferme dont l'utilisateur est membre, avec son rôle.
class MaFerme {
  const MaFerme({required this.id, required this.nom, this.localite, required this.role, this.logo});

  final String id;
  final String nom;
  final String? localite;
  final String role;

  /// Chemin du logo dans le stockage « logos » (null : pas de logo).
  final String? logo;

  /// Ligne de « membres_ferme » avec la ferme jointe : {role, fermes: {id, nom, localite}}.
  factory MaFerme.depuisMembre(Map<String, dynamic> m) {
    final f = m['fermes'] as Map<String, dynamic>;
    return MaFerme(
      id: f['id'] as String,
      nom: f['nom'] as String,
      localite: f['localite'] as String?,
      role: m['role'] as String,
    );
  }

  String get libelleRole => libellesRoles[role] ?? role;
}

const libellesRoles = {
  'proprietaire': 'Propriétaire',
  'administrateur': 'Administrateur',
  'responsable_elevage': 'Responsable d\'élevage',
  'animalier': 'Animalier',
  'agent_sante': 'Agent de santé',
  'comptable': 'Comptable',
  'consultation': 'Consultation',
};

/// Tâche de la vue « v_taches_a_faire ».
class Tache {
  const Tache({
    required this.id,
    required this.titre,
    required this.type,
    required this.echeance,
    this.objetType,
    this.objetId,
    this.assigneNom,
  });

  final String id;
  final String titre;
  final String type; // palpation, mise_bas, controle_portee, pesee, sevrage, soin, stock, autre
  final DateTime echeance;
  final String? objetType;
  final String? objetId;
  final String? assigneNom;

  factory Tache.depuisJson(Map<String, dynamic> j) => Tache(
        id: j['tache_id'] as String,
        titre: j['titre'] as String,
        type: j['type'] as String,
        echeance: DateTime.parse(j['echeance'] as String),
        objetType: j['objet_type'] as String?,
        objetId: j['objet_id'] as String?,
        assigneNom: j['assigne_nom'] as String?,
      );
}

enum Gravite { critique, attention, info }

/// Alerte non résolue (table « alertes »).
class Alerte {
  const Alerte({
    required this.id,
    required this.type,
    required this.gravite,
    required this.message,
    required this.statut,
    required this.creeLe,
    this.objetType,
    this.objetId,
  });

  final String id;
  final String type;
  final Gravite gravite;
  final String message;
  final String statut; // active, vue
  final DateTime creeLe;
  final String? objetType; // lot, portee, animal, produit, intervention…
  final String? objetId;

  factory Alerte.depuisJson(Map<String, dynamic> j) => Alerte(
        id: j['id'] as String,
        type: j['type'] as String,
        gravite: switch (j['gravite']) {
          'critique' => Gravite.critique,
          'attention' => Gravite.attention,
          _ => Gravite.info,
        },
        message: j['message'] as String,
        statut: j['statut'] as String,
        creeLe: DateTime.parse(j['cree_le'] as String).toLocal(),
        objetType: j['objet_type'] as String?,
        objetId: j['objet_id'] as String?,
      );

  String get libelleType => libellesAlertes[type] ?? type;
}

const libellesAlertes = {
  'mortalite_anormale': 'Mortalité anormale',
  'mortalite_naissance': 'Morts-nés',
  'ecart_comptage': 'Écart de comptage',
  'stock_bas': 'Stock bas',
  'peremption': 'Péremption',
  'delai_attente': 'Délai d\'attente',
  'rappel_soin': 'Rappel de soin',
  'retard_palpation': 'Palpation en retard',
  'retard_mise_bas': 'Mise bas non saisie',
  'pesee_manquee': 'Pesée manquée',
  'croissance_faible': 'Croissance faible',
  'gestation_hors_fenetre': 'Gestation hors fenêtre',
  'action_corrective_retard': 'Action corrective en retard',
  'sevrage_retard': 'Sevrage en retard',
  'pret_abattage': 'Prêt pour l\'abattage',
  'peremption_carcasses': 'Carcasses à vendre',
};
