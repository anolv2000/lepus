// LEPUS 2 — Application de gestion d'élevage cunicole (iOS, Web ; Android plus tard).
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' hide Text, InputDecoration;
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app/apparence.dart';
import 'app/config.dart';
import 'app/langue.dart';
import 'app/router.dart';
import 'app/theme.dart';
import 'i18n/i18n.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Licence de la police Outfit (SIL OFL), visible dans « À propos » / licences
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(['Outfit'], await rootBundle.loadString('assets/fonts/OFL.txt'));
  });
  Intl.defaultLocale = 'fr_FR';
  await initializeDateFormatting('fr_FR');
  await initializeDateFormatting('en_US');
  // Langue par défaut : celle du téléphone (le compte peut ensuite en imposer une autre)
  langueDemarrage = Langue.depuisAppareil(WidgetsBinding.instance.platformDispatcher.locale);

  if (!Config.estConfiguree) {
    runApp(const ConfigManquante());
    return;
  }
  await Supabase.initialize(url: Config.supabaseUrl, publishableKey: Config.supabaseCle);
  runApp(const ProviderScope(child: LepusApp()));
}

class LepusApp extends ConsumerWidget {
  const LepusApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final langue = ref.watch(langueProvider);
    definirLangue(langue); // avant la reconstruction des écrans
    return MaterialApp.router(
      title: 'LEPUS',
      debugShowCheckedModeBanner: false,
      theme: themeLepus(sombre: false),
      darkTheme: themeLepus(),
      themeMode: ref.watch(apparenceProvider).mode,
      routerConfig: ref.watch(routeurProvider),
      locale: langue.locale,
      supportedLocales: [for (final l in Langue.values) l.locale],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
    );
  }
}

/// Affiché si l'application est lancée sans l'adresse du serveur (voir lancer.sh).
class ConfigManquante extends StatelessWidget {
  const ConfigManquante({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: themeLepus(sombre: false),
      home: const Scaffold(
        body: Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Configuration manquante : lancez l\'application avec ./lancer.sh '
              '(adresse et clé du serveur Supabase).',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ),
    );
  }
}
