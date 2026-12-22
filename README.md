# prisme – Apple TV (tvOS)

Branche séparée de l'appli Fire TV. Chaque push sur `appletv` compile l'appli sur un Mac GitHub
(onglet **Actions**) et publie le fichier **prisme-AppleTV.ipa** dans la release **appletv-latest**.

Pas besoin de Xcode. Avec un Apple ID gratuit, l'installation est valable 7 jours :

- **automatique** : le Raspberry Pi renouvelle la signature et installe les nouvelles versions, voir
  [docs/raspberry-pi.md](docs/raspberry-pi.md) ;
- **à la main** : Apparition, à relancer tous les 7 jours.

Les autres branches se compilent à la demande (Actions › Compiler l'appli Apple TV › Run workflow) sans rien publier.
Tests : `IPTVPersoTests` (unitaires) et `IPTVPersoUITests` (visite dans le simulateur).

Lecteur vidéo : VLC (TVVLCKit, via CocoaPods), qui lit directement les flux `.ts` de l'Xtream.
