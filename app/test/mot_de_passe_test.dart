import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:lepus/data/comptes.dart';

void main() {
  test('mot de passe temporaire : 10 caractères faciles à dicter', () {
    final r = Random(7);
    for (var i = 0; i < 200; i++) {
      final m = motDePasseTemporaire(r);
      expect(m.length, 10);
      expect(RegExp(r'^[A-HJ-NP-Za-km-np-z2-9]+$').hasMatch(m), isTrue, reason: m);
    }
    expect(motDePasseTemporaire(), isNot(motDePasseTemporaire()));
  });

  test('lien « mot de passe oublié » : retour sur le site', () {
    expect(adresseRetourMotDePasse(Uri.parse('https://lepus-benin.netlify.app/#/connexion'), web: true),
        'https://lepus-benin.netlify.app/?recuperation=1');
    expect(adresseRetourMotDePasse(Uri.parse('http://localhost:8080/'), web: true), 'http://localhost:8080/?recuperation=1');
    expect(adresseRetourMotDePasse(Uri.parse('file:///app'), web: false), isNull);
  });
}
