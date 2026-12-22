# prisme · mises à jour

Reçoit l'ordre du bouton **Réglages › Mise à jour de prisme › Mettre à jour maintenant** de l'Apple TV et demande à
**Apple TV App Manager** (sur le même Raspberry Pi) d'installer la dernière version publiée de prisme.

1. Dans **Apple TV App Manager** › Configuration : activer `mcp_enabled` et choisir un `mcp_token` (24 caractères ou plus, sans espace).
2. Ici › Configuration : le même `mcp_token`. Démarrer.
3. Page de contrôle : `http://homeassistant.local:8127/`.

- prisme doit avoir été installée **une première fois** par Apple TV App Manager : le compte Apple et l'Apple TV sont repris de cette
  installation, jamais choisis au hasard (un autre compte installerait une deuxième prisme, vide).
- Seule la version publiée sur GitHub (`appletv-latest`) peut être installée : un appareil du Wi-Fi ne peut rien installer d'autre.
- La signature de 7 jours reste renouvelée par Apple TV App Manager, chaque nuit si besoin.
- `mise_a_jour_la_nuit` : installe aussi les nouvelles versions sans rien demander, entre 3 h 40 et 4 h 20.

## Ambiance cinéma

Dans prisme : **Réglages › iPhone et maison › Ambiance cinéma**. prisme prévient le Pi quand un film démarre, se met en pause ou se termine ; l'application « prisme · mises à jour » règle alors les lampes par Home Assistant.

- Seules les lampes que tu as choisies, et **déjà allumées**, sont baissées. À la fin, elles reviennent comme avant.
- Les lampes doivent déjà être connues de Home Assistant.
- Si le Pi est éteint, le film se lance normalement, sans l'ambiance.
