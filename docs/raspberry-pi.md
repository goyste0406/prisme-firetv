# prisme renouvelé tout seul par le Raspberry Pi 5

Avec un Apple ID gratuit, une appli installée hors App Store s'arrête au bout de 7 jours. Le Raspberry Pi, allumé en
permanence, refait la signature à temps et installe aussi les nouvelles versions publiées ici. Rien à faire chaque semaine.

Outil : l'application Home Assistant **Apple TV App Manager**
([MrAlexJRoberts/ha-atvloadly](https://github.com/MrAlexJRoberts/ha-atvloadly)), qui embarque
[atvloadly](https://github.com/bitxeno/atvloadly). Outil non officiel. Prérequis : Home Assistant OS installé sur le Pi.

> État au 22/12/2026 : méthode vérifiée dans le code des deux projets (identifiant, choix du fichier, mises à jour),
> **pas encore essayée sur le Pi ni sur l'Apple TV**.

## Installation (une seule fois)

1. **Avant tout** : dans prisme, Réglages › Sauvegarde et mises à jour, enregistrer une sauvegarde sur l'iPhone.
2. Home Assistant : Paramètres › Applications › boutique › ⋮ › Dépôts, ajouter
   `https://github.com/MrAlexJRoberts/ha-atvloadly`, installer **Apple TV App Manager**, activer **Watchdog**, démarrer,
   ouvrir l'interface web.
3. Apple TV : Réglages › Télécommandes et appareils › App et appareils de télécommande, laisser l'écran ouvert. Dans l'interface web,
   « Ajouter un appareil », choisir l'Apple TV, « Démarrer l'appairage », saisir le code affiché.
4. « Comptes » : se connecter avec **le même compte Apple que celui utilisé par Apparition**. L'identifiant signé reste alors
   `com.steven.iptvperso.5Q7T95F5D3` : prisme est mis à jour sur place et garde ses données. Un autre compte installerait
   une deuxième appli, vide.
5. Installer : onglet **Source** › `goyste0406/prisme-firetv` › cocher **Inclure les pré-versions** › Récupérer › choisir
   **prisme-AppleTV.ipa** (pas « sans-TopShelf ») › cocher **Installer les mises à jour automatiquement** › Installer.
6. « Réglages » › Renouvellement automatique des apps : activé, mode Personnalisé, **3 jours** d'avance, plage horaire
   `0,30 1-3 * * *` (de 1 h à 3 h 30 : terminé avant la sauvegarde de Home Assistant, vers 4 h 45).
7. Ne plus renouveler prisme avec Apparition.

## À savoir

- Compte gratuit : 3 applis par appareil, 10 identifiants (prisme en prend 2 : l'appli et le module Top Shelf).
- « Limite de certificats » : l'outil demande lequel révoquer. Les autres applis signées avec ce certificat (iPhone compris)
  s'arrêtent et doivent être réinstallées. Se resservir ensuite d'Apparition ou de Sideloadly avec ce compte peut, à
  l'inverse, arrêter l'installation faite par le Pi.
- L'Apple TV doit être joignable la nuit (en veille, pas débranchée), sur le même réseau que le Pi.
- Une nouvelle version de tvOS peut demander un nouvel appairage, ou attendre une mise à jour de l'outil : couper les mises à
  jour automatiques de tvOS.
- Les sauvegardes de Home Assistant contiennent la session du compte Apple : à garder privées.
- **Tout ce qui est publié dans la release `appletv-latest` est installé la nuit suivante sur l'Apple TV.** Seule la branche
  `appletv` publie ; une compilation d'une autre branche garde son IPA dans l'exécution GitHub (« ipa-essai »).

## Secours

Si le Pi est en panne : prisme marche encore jusqu'à la fin des 7 jours, puis Apparition le réinstalle comme avant, avec le même
compte. La date limite se lit dans prisme : Réglages › Sauvegarde et mises à jour › Validité de l'installation.
