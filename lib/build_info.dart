/// A fordítás időpontja. A build scriptek adják át: --dart-define=BUILD_TIME=éééé.hh.nn_óó:pp
const String _buildRaw = String.fromEnvironment('BUILD_TIME');

/// A forráskód (ez a csomag) összeállításának időpontja, a csomagoláskor kerül ide.
const String kSourceStamp = '2026.12.27 15:02';

/// Az alkalmazás verziója (a pubspec.yaml version mezőjével egyezik).
const String kAppVersion = '0.7.11';

/// A fordítás dátuma és ideje szövegként.
String get buildTimeText =>
    _buildRaw.isEmpty ? 'ismeretlen (nem a build scripttel készült)' : _buildRaw.replaceAll('_', ' ');

/// A GitHub repo (tulajdonos/nev), a publish.bat tölti ki; a Névjegy frissítés-keresője ezt kínálja fel.
const String kGithubRepo = 'jenkyzulu-wq/oraleolvaso';
