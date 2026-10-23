// Règles d'affichage pures (testées sans serveur).
import 'modeles.dart';

enum Urgence { enRetard, aujourdhui, aVenir }

DateTime _jour(DateTime d) => DateTime(d.year, d.month, d.day);

/// Range les tâches : en retard (la plus ancienne d'abord), aujourd'hui, à venir (7 jours).
Map<Urgence, List<Tache>> grouperTaches(List<Tache> taches, DateTime maintenant, {int joursAVenir = 7}) {
  final aujourdhui = _jour(maintenant);
  final limite = aujourdhui.add(Duration(days: joursAVenir));
  final groupes = {for (final u in Urgence.values) u: <Tache>[]};
  for (final t in taches) {
    final e = _jour(t.echeance);
    if (e.isBefore(aujourdhui)) {
      groupes[Urgence.enRetard]!.add(t);
    } else if (e == aujourdhui) {
      groupes[Urgence.aujourdhui]!.add(t);
    } else if (!e.isAfter(limite)) {
      groupes[Urgence.aVenir]!.add(t);
    }
  }
  for (final l in groupes.values) {
    l.sort((a, b) {
      final c = a.echeance.compareTo(b.echeance);
      return c != 0 ? c : a.titre.compareTo(b.titre);
    });
  }
  return groupes;
}

int joursDeRetard(Tache t, DateTime maintenant) => _jour(maintenant).difference(_jour(t.echeance)).inDays;

/// Critiques d'abord, puis les plus récentes.
List<Alerte> trierAlertes(List<Alerte> alertes) {
  final l = [...alertes];
  l.sort((a, b) {
    final g = a.gravite.index.compareTo(b.gravite.index);
    return g != 0 ? g : b.creeLe.compareTo(a.creeLe);
  });
  return l;
}

/// Les fonctions de la base renvoient « CODE: message en français » :
/// on montre le message à l'utilisateur, sans le code technique.
String messageLisible(Object erreur) {
  String brut;
  try {
    // AuthException, PostgrestException, FunctionException… portent un « message »
    brut = ((erreur as dynamic).message as Object?)?.toString() ?? erreur.toString();
  } catch (_) {
    brut = erreur.toString();
  }
  final m = RegExp(r'^[A-Z][A-Z0-9_]+:\s*(.+)$', dotAll: true).firstMatch(brut.trim());
  final texte = (m != null ? m.group(1)! : brut).trim();
  return texte.isEmpty ? 'Erreur inconnue' : '${texte[0].toUpperCase()}${texte.substring(1)}';
}

/// Messages de Supabase Auth (en anglais) traduits pour l'écran de connexion.
String messageConnexion(String? code, String message) {
  final m = message.toLowerCase();
  if (code == 'invalid_credentials' || m.contains('invalid login')) return 'E-mail ou mot de passe incorrect.';
  if (code == 'email_not_confirmed' || m.contains('not confirmed')) {
    return 'Adresse e-mail non confirmée : ouvrez le lien reçu par e-mail.';
  }
  if (code == 'user_already_exists' || m.contains('already registered')) return 'Un compte existe déjà avec cet e-mail.';
  if (code == 'weak_password' || m.contains('password should')) return 'Mot de passe trop court (6 caractères minimum).';
  if (code == 'same_password' || m.contains('different from the old')) return 'Choisissez un mot de passe différent de l\'ancien.';
  if (code == 'over_email_send_rate_limit' || m.contains('rate limit') || m.contains('security purposes')) {
    return 'Trop de demandes : réessayez dans quelques minutes.';
  }
  if (m.contains('failed host lookup') || m.contains('socketexception') || m.contains('clientexception')) {
    return 'Serveur injoignable : vérifiez la connexion.';
  }
  return message;
}
