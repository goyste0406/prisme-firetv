#!/usr/bin/env bash
# Installe et règle sur Home Assistant (Raspberry Pi) les deux applications dont prisme a besoin.
# À lancer dans le terminal de Home Assistant (application « Terminal & SSH »). Peut être relancé sans risque :
# ce qui est déjà en place est gardé, et rien d'autre (domotique, Echo Hub) n'est touché.
# Le mot de passe partagé entre les deux applications est créé ici et n'est jamais affiché.
set -euo pipefail
API="${PRISME_SUPERVISOR:-http://supervisor}"
: "${SUPERVISOR_TOKEN:?À lancer dans le terminal de Home Assistant (application Terminal & SSH)}"
ATV=d37c76ea_atvloadly
MAJ=205ec645_prisme_maj
DEPOTS=("https://github.com/MrAlexJRoberts/ha-atvloadly" "https://github.com/goyste0406/prisme-firetv#appletv")

appel() { # méthode chemin [json]
  local r
  r="$(curl -sS -X "$1" -H "Authorization: Bearer $SUPERVISOR_TOKEN" -H "Content-Type: application/json" ${3:+--data "$3"} "$API$2")" || { echo "✗ Home Assistant ne répond pas ($2)" >&2; return 1; }
  [ "$(jq -r .result <<<"$r")" = ok ] || { echo "✗ $2 : $(jq -r '.message // "erreur"' <<<"$r")" >&2; return 1; }
  jq -c '.data // {}' <<<"$r"
}
installer() { # slug nom
  if [ "$(appel GET "/store/addons/$1" | jq -r .installed)" = true ]; then echo "✓ $2 : déjà installée"
  else echo "… $2 : installation (quelques minutes)"; appel POST "/store/addons/$1/install" >/dev/null; echo "✓ $2 : installée"; fi
}
regler() { # slug json-à-fusionner : les réglages déjà choisis sont gardés
  local o; o="$(appel GET "/addons/$1/info" | jq -c --argjson n "$2" '{options: ((.options // {}) + $n), boot: "auto", watchdog: true}')"
  appel POST "/addons/$1/options" "$o" >/dev/null
}
relancer() { if [ "$(appel GET "/addons/$1/info" | jq -r .state)" = started ]; then appel POST "/addons/$1/restart" >/dev/null; else appel POST "/addons/$1/start" >/dev/null; fi; }

connus="$(appel GET /store/repositories | jq -r '.[].source')"
for d in "${DEPOTS[@]}"; do grep -qixF "$d" <<<"$connus" || appel POST /store/repositories "$(jq -nc --arg r "$d" '{repository:$r}')" >/dev/null; done
appel POST /store/reload >/dev/null
echo "✓ dépôts ajoutés"
installer "$ATV" "Apple TV App Manager"
installer "$MAJ" "prisme · mises à jour"

jeton="$(appel GET "/addons/$ATV/info" | jq -r '.options.mcp_token // ""')"
[ "${#jeton}" -ge 24 ] || jeton="$(head -c 64 /dev/urandom | sha256sum | cut -c1-40)"
port="$(appel GET "/addons/$ATV/info" | jq -r '.options.service_port // 5533')"
regler "$ATV" "$(jq -nc --arg t "$jeton" '{mcp_enabled:true, mcp_token:$t}')"
regler "$MAJ" "$(jq -nc --arg t "$jeton" --argjson p "$port" '{mcp_token:$t, mcp_port:$p}')"
relancer "$ATV"; relancer "$MAJ"
echo "✓ réglées et démarrées"
echo
echo "Il reste ce que toi seul peux faire : relier l'Apple TV et connecter ton compte Apple dans Apple TV App Manager."
echo "Contrôle ensuite : http://homeassistant.local:8127/"
