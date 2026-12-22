# prisme et la domotique sur le même Raspberry Pi 5

Avec un Apple ID gratuit, une appli installée hors App Store s'arrête au bout de 7 jours. Le Raspberry Pi, allumé en permanence,
refait la signature à temps, et installe la nouvelle version de prisme quand on appuie sur **Réglages › Mise à jour de prisme**.
Le même Pi garde la domotique (Home Assistant et l'écran Echo Hub).

> État au 22/12/2026 : essayé avec le vrai logiciel d'installation (sans Apple TV) et avec un faux Pi dans le simulateur Apple TV.
> **Pas encore essayé sur le Pi ni sur l'Apple TV.**

## Qui fait quoi sur le Pi (Home Assistant OS)

| Application Home Assistant | Rôle | Port | Vient de |
|---|---|---|---|
| Echo Hub Profondeur | écran de la maison, photos des pièces | 8099 | dépôt privé `echo-hub-depth` |
| Apple TV App Manager | signe et installe sur l'Apple TV, renouvelle chaque semaine | 18099 et 5533, fermés au Wi-Fi | `MrAlexJRoberts/ha-atvloadly` |
| prisme · mises à jour | reçoit l'ordre du bouton de l'Apple TV | 8127 | ce dépôt, `ha-addon/prisme_maj` |

Chacune tourne dans son propre conteneur : mettre à jour, redémarrer ou arrêter prisme ne touche pas la domotique, et inversement.

## Installation (une seule fois)

Les étapes 2, 3 et 8 sont faites par un script, à lancer dans l'application « Terminal & SSH » de Home Assistant. Il crée le mot de
passe partagé sans l'afficher, garde les réglages existants et ne touche à aucune autre application :

```
curl -fsSL https://raw.githubusercontent.com/goyste0406/prisme-firetv/appletv/ha-addon/installer.sh | bash
```

Restent à la main l'appairage de l'Apple TV, la connexion du compte Apple et la première installation (étapes 1, 4, 5, 6, 7).


1. **Avant tout** : dans prisme, Réglages › Sauvegarde, enregistrer une sauvegarde sur l'iPhone et noter son code.
2. Home Assistant : Paramètres › Applications › boutique › ⋮ › Dépôts, ajouter les deux adresses :
   - `https://github.com/MrAlexJRoberts/ha-atvloadly`
   - `https://github.com/goyste0406/prisme-firetv#appletv`
3. Installer **Apple TV App Manager**. Dans sa configuration : `mcp_enabled` activé et un `mcp_token` d'au moins 24 lettres et chiffres.
   Activer **Watchdog**, démarrer, ouvrir l'interface web.
4. Apple TV : Réglages › Télécommandes et appareils › App et appareils de télécommande, laisser l'écran ouvert. Dans l'interface web,
   « Ajouter un appareil », choisir l'Apple TV, « Démarrer l'appairage », saisir le code affiché.
5. « Comptes » : se connecter avec **le même compte Apple que celui utilisé par Apparition**. L'identifiant signé reste alors
   `com.steven.iptvperso.5Q7T95F5D3` : prisme est mise à jour sur place et garde ses données. Un autre compte installerait
   une deuxième appli, vide.
6. Installer prisme une première fois : onglet **Source** › `goyste0406/prisme-firetv` › cocher **Inclure les pré-versions** ›
   Récupérer › **prisme-AppleTV.ipa** (pas « sans-TopShelf ») › Installer. Ne pas cocher les mises à jour automatiques : le bouton
   de prisme les remplace.
7. « Réglages » › Renouvellement automatique des apps : activé, mode Personnalisé, **3 jours** d'avance, plage horaire
   `0,30 1-3 * * *` (de 1 h à 3 h 30 : terminé avant la sauvegarde de Home Assistant, vers 4 h 45).
8. Installer **prisme · mises à jour** : même `mcp_token`, Watchdog activé, démarrer. `http://homeassistant.local:8127/` doit
   afficher « Prêt ✓ ».
9. Sur l'Apple TV : Réglages › Mise à jour de prisme. Ne plus renouveler prisme avec Apparition.

## Le bouton « Mettre à jour maintenant »

prisme cherche le Pi (`homeassistant.local`, ou l'adresse saisie), affiche la nouvelle version et envoie l'ordre. Le Pi télécharge,
signe et envoie ; l'Apple TV ferme prisme au moment de la remplacer. Il reste à la rouvrir : une appli ne peut pas se rouvrir seule.

- Le Pi reprend le compte et l'Apple TV de l'installation existante ; au moindre doute il s'arrête et l'explique sur la télé.
- Il n'installe que la version publiée dans la release `appletv-latest`, quelle que soit la demande reçue.
- Pour installer aussi la nuit sans rien demander : option `mise_a_jour_la_nuit`.

## Ambiance cinéma

Dans prisme : **Réglages › iPhone et maison › Ambiance cinéma**. prisme prévient le Pi quand un film démarre, se met en pause ou se termine ; l'application « prisme · mises à jour » règle alors les lampes par Home Assistant.

- Seules les lampes que tu as choisies, et **déjà allumées**, sont baissées. À la fin, elles reviennent comme avant.
- Les lampes doivent déjà être connues de Home Assistant.
- Si le Pi est éteint, le film se lance normalement, sans l'ambiance.

## Rangée de prisme en haut de l'écran d'accueil (Top Shelf)

- prisme doit être dans la **première rangée** d'icônes de l'Apple TV, et ouverte au moins une fois.
- À l'installation, garder l'extension : ne pas cocher « Supprimer les extensions » et prendre `prisme-AppleTV.ipa` (pas `sans-TopShelf`).
- État : Réglages › Sauvegarde › « Rangée de l'écran d'accueil ».

## À savoir

- Compte gratuit : 3 applis par appareil, 10 identifiants (prisme en prend 2 : l'appli et le module Top Shelf).
- « Limite de certificats » : l'outil demande lequel révoquer. Les autres applis signées avec ce certificat (iPhone compris)
  s'arrêtent et doivent être réinstallées. Se resservir ensuite d'Apparition ou de Sideloadly avec ce compte peut, à
  l'inverse, arrêter l'installation faite par le Pi.
- L'Apple TV doit être joignable la nuit (en veille, pas débranchée), sur le même réseau que le Pi.
- Une nouvelle version de tvOS peut demander un nouvel appairage, ou attendre une mise à jour de l'outil : couper les mises à
  jour automatiques de tvOS.
- Les sauvegardes de Home Assistant contiennent la session du compte Apple : à garder privées.

## Secours

Si le Pi est en panne : prisme marche encore jusqu'à la fin des 7 jours, puis Apparition la réinstalle comme avant, avec le même
compte. La date limite se lit dans prisme : Réglages › Mise à jour de prisme › Validité de l'installation.
