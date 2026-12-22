#!/bin/bash
# Visite « envoi » : 2e Apple TV (simulateur) en réception. L'appli est déjà compilée : l'installe, l'ouvre en
# réception (« -prisme.debug.receive 1 »), photographie l'écran jusqu'à la fin de l'envoi (la confirmation est
# acceptée après 25 s), puis relance l'appli pour écrire ses données (donnees-B.txt).
UDID2="$1"; OUT="$2"; ID=com.steven.iptvperso
APP=build-sim/Build/Products/Debug-appletvsimulator/IPTVPerso.app
SRV="-prisme.debug.demoServer http://127.0.0.1:8099 -prisme.debug.tab settings"
xcrun simctl bootstatus "$UDID2" >/dev/null 2>&1
ok=""
for t in $(seq 1 8); do
  xcrun simctl install "$UDID2" "$APP" && xcrun simctl launch "$UDID2" $ID $SRV -prisme.debug.tmdbKey test -prisme.debug.tmdbBase http://127.0.0.1:8099/tmdb/3 -prisme.debug.imgBase http://127.0.0.1:8099/img -prisme.debug.settings data -prisme.debug.receive 1 -prisme.debug.acceptAfter 25 && { ok=1; break; }
  echo "essai $t refusé, nouvel essai dans 20 s"; sleep 20
done
[ -z "$ok" ] && { echo "echec : appli non installée"; echo fini; exit 0; }
# le Mac voit-il l'annonce de la 2e Apple TV ?
sleep 15; dns-sd -B _prisme._tcp local > dnssd.txt 2>&1 & D=$!; sleep 25; kill $D; echo "annonces vues par le Mac :"; cat dnssd.txt
C=$(xcrun simctl get_app_container "$UDID2" $ID data 2>/dev/null); grep -aE "réception|recherche" "$C/Documents/donnees.txt"
echo ouverte
for k in $(seq -w 1 60); do
  sleep 20; xcrun simctl io "$UDID2" screenshot "$OUT/B-$k.png" >/dev/null 2>&1
  grep -q "E5-fin" "$OUT/focus.txt" 2>/dev/null && break
done
sleep 20
xcrun simctl terminate "$UDID2" $ID
xcrun simctl launch "$UDID2" $ID $SRV -prisme.debug.settings prof
sleep 25; xcrun simctl io "$UDID2" screenshot "$OUT/B-99-apres-relance.png" >/dev/null 2>&1
C=$(xcrun simctl get_app_container "$UDID2" $ID data 2>/dev/null)
[ -n "$C" ] && cp "$C/Documents/donnees.txt" "$OUT/donnees-B.txt" 2>/dev/null
echo fini
