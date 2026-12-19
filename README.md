# Porce'run

Appli iOS + Android pour programmer et rejoindre des courses de 10 km au village de Porcelette : courses de groupe ou en solo, carte façon Plans, guidage vocal, Fil du village, messages, badges et app Apple Watch.

Flutter + Supabase. Seuls `lib/`, `ios_watch/`, `supabase/`, `tools/` et `pubspec.yaml` sont versionnés : les dossiers `ios/` et `android/` sont générés par les workflows GitHub Actions (`flutter create`).

## Organisation

| Dossier | Contenu |
| --- | --- |
| `lib/` | L'appli Flutter (`main.dart` : accueil, course en direct ; `map.dart` : carte ; `social.dart` : profils et messages ; `village.dart` : Fil et badges ; `watch.dart` : lien avec la montre) |
| `ios_watch/` | App Apple Watch en SwiftUI, ajoutée au projet iOS par `tools/add_watch.rb` |
| `supabase/functions/push/` | Fonction Edge des notifications push |
| `supabase/security.sql` | Règles de sécurité de la base (profil privé, rôle admin, suppression de compte) |
| `.github/workflows/` | Compilation Android et iOS, bons plans |

## Compiler

Tout se compile sur GitHub Actions, rien à installer en local.

- Android : le workflow `Android APK` compile à chaque push sur `main` et sur `dev`. Sur `main`, l'APK part dans la release `android-test` ; avec `[release]` dans le message du commit, il part aussi dans `android-latest` (version publique et suivi des mises à jour).
- iOS : le workflow `ios-testflight.yml` envoie la build sur TestFlight.

En local : `flutter create --platforms android,ios .` puis `flutter run`.

## Base de données (Supabase)

1. Lancer `supabase/security.sql` dans le SQL Editor (relançable sans risque).
2. L'âge et le téléphone sont dans la table `profile_private`, lisible par leur propriétaire seulement ; le reste du profil est public pour les membres connectés.
3. Les secrets (clés de signature Android, Firebase, App Store Connect) sont des secrets GitHub et ne doivent jamais être commités.

## Vie privée

- Le départ et l'arrivée (200 m) des sorties sont masqués aux autres coureurs.
- Chaque membre peut supprimer son compte depuis Profil > Préférences (fonction `delete_my_account`).
