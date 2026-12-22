"""prisme · mises à jour : le bouton « Mettre à jour » de l'Apple TV, exécuté par le Raspberry Pi.

L'Apple TV ne peut pas se réinstaller elle-même une appli. Elle demande donc à ce petit service (même Wi-Fi), qui
transmet l'ordre à Apple TV App Manager (atvloadly) par son accès local MCP. Aucune dépendance : Python seul.

  GET  /etat          version publiée, version installée, étape en cours
  POST /mettre-a-jour en-tête « X-Prisme: 1 » exigé (une page web ouverte par hasard ne peut pas déclencher l'installation)
  GET  /ambiance      lampes de Home Assistant et réglages ; POST {"etat": "film" | "pause" | "fin"} (même en-tête)
"""
import json, os, re, threading, time, urllib.error, urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

REPO = "goyste0406/prisme-firetv"
RELEASE = os.environ.get("PRISME_RELEASE", f"https://api.github.com/repos/{REPO}/releases/tags/appletv-latest")
BUNDLE = "com.steven.iptvperso"
IPA = "prisme-AppleTV.ipa"
PORT = int(os.environ.get("PRISME_PORT", "8127"))


def options():
    try:
        with open(os.environ.get("PRISME_OPTIONS", "/data/options.json")) as f:
            return json.load(f)
    except (OSError, ValueError):
        return {}


class Erreur(Exception):
    """Message lisible, affiché tel quel sur la télé."""


# --- Apple TV App Manager (MCP, HTTP) ---------------------------------------------------------------------------------

class Manager:
    def __init__(self):
        o = options()
        self.token = o.get("mcp_token") or ""
        self.url = os.environ.get("PRISME_MCP") or f"http://127.0.0.1:{o.get('mcp_port') or 5533}/mcp"
        self.session, self.n = None, 0
        if len(self.token) < 16:
            raise Erreur("Le mot de passe mcp_token n'est pas rempli dans la configuration sur le Raspberry Pi.")
        self._rpc("initialize", {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "prisme-maj", "version": "1"}})
        self._rpc("notifications/initialized", None, notify=True)

    def _rpc(self, method, params, notify=False):
        body = {"jsonrpc": "2.0", "method": method}
        if params is not None: body["params"] = params
        if not notify:
            self.n += 1; body["id"] = self.n
        h = {"Content-Type": "application/json", "Accept": "application/json, text/event-stream", "Authorization": "Bearer " + self.token}
        if self.session: h["Mcp-Session-Id"] = self.session
        try:
            with urllib.request.urlopen(urllib.request.Request(self.url, json.dumps(body).encode(), h), timeout=60) as r:
                self.session = r.headers.get("Mcp-Session-Id") or self.session
                if notify: return None
                return self._answer(r)
        except urllib.error.HTTPError as e:
            if e.code in (401, 403): raise Erreur("Apple TV App Manager refuse le mot de passe mcp_token : il doit être le même des deux côtés.")
            raise Erreur(f"Apple TV App Manager répond une erreur ({e.code}).")
        except (OSError, ValueError):
            raise Erreur("Apple TV App Manager ne répond pas : est-il démarré, avec mcp_enabled activé ?")

    def _answer(self, r):
        if "event-stream" in (r.headers.get("Content-Type") or ""):
            data = []
            for raw in r:
                line = raw.decode("utf-8", "replace").rstrip("\r\n")
                if line.startswith("data:"): data.append(line[5:].lstrip())
                elif not line and data:
                    m = json.loads("\n".join(data)); data = []
                    if m.get("id") == self.n: return self._result(m)
            raise ValueError("réponse coupée")
        return self._result(json.loads(r.read()))

    @staticmethod
    def _result(m):
        if m.get("error"): raise Erreur("Apple TV App Manager : " + str(m["error"].get("message"))[:200])
        return m.get("result") or {}

    def tool(self, name, **args):
        r = self._rpc("tools/call", {"name": name, "arguments": args})
        text = " ".join(c.get("text", "") for c in r.get("content") or [])
        if r.get("isError"):
            if "no available devices" in text: raise Erreur("Le Raspberry Pi ne voit pas l'Apple TV. Est-elle allumée et sur le même réseau ?")
            raise Erreur("Apple TV App Manager : " + text[:200])
        if r.get("structuredContent") is not None: return r["structuredContent"]
        return json.loads(text)

    def prisme(self):
        apps = [a for a in self.tool("get_app_list").get("items") or [] if (a.get("bundle_identifier") or "").startswith(BUNDLE)]
        if not apps: raise Erreur("prisme n'a pas encore été installée par le Raspberry Pi : fais la première installation dans Apple TV App Manager.")
        return apps


# --- version publiée --------------------------------------------------------------------------------------------------

_pub = {"at": 0.0, "v": None}

def published(max_age=120):
    if _pub["v"] and time.time() - _pub["at"] < max_age: return _pub["v"]
    try:
        with urllib.request.urlopen(urllib.request.Request(RELEASE, headers={"User-Agent": "prisme-maj", "Accept": "application/vnd.github+json"}), timeout=20) as r:
            d = json.load(r)
    except (OSError, ValueError):
        if _pub["v"]: return _pub["v"]
        raise Erreur("GitHub ne répond pas : impossible de connaître la dernière version.")
    m = re.search(r"Version (\S+) \(build (\d+)\)", d.get("body") or "")
    a = next((x for x in d.get("assets") or [] if x.get("name") == IPA), None)
    if not m or not a: raise Erreur("La version publiée est incomplète (publication en cours ?). Réessaie dans quelques minutes.")
    _pub.update(at=time.time(), v={"version": m[1], "build": int(m[2]), "url": a["browser_download_url"], "date": a.get("updated_at") or ""})
    return _pub["v"]


# --- installation -----------------------------------------------------------------------------------------------------

lock = threading.Lock()
state = {"etape": "repos", "message": "", "build": 0, "depuis": 0}
SAVE = os.environ.get("PRISME_ETAT", "/data/etat.json")
ERR = {1: "Le compte Apple doit être reconnecté dans Apple TV App Manager.", 2: "Certificat refusé par Apple.", 3: "La signature a échoué.",
       4: "L'Apple TV n'a pas répondu pendant l'installation.", 5: "Limite de certificats du compte Apple atteinte : choisis dans Apple TV App Manager lequel remplacer."}

def installed():
    """dernier build installé par ce service (0 = inconnu)"""
    try:
        with open(SAVE) as f: return int(json.load(f).get("build") or 0)
    except (OSError, ValueError): return 0

def step(etape, message, **k):
    state.update(etape=etape, message=message, depuis=int(time.time()), **k)
    print(time.strftime("%d/%m %H:%M:%S"), etape, "·", message)

def statuses(m, ids):
    return {i["app_id"]: i for i in m.tool("get_refresh_status").get("items") or [] if i.get("app_id") in ids}

def install(device="", poll=float(os.environ.get("PRISME_POLL", "3")), limit=900):
    try:
        v = published(0)
        step("preparation", "Le Raspberry Pi prépare la version " + v["version"] + f" ({v['build']}).", build=v["build"])
        m = Manager()
        apps = m.prisme()
        if device: apps = [a for a in apps if a.get("device") == device] or apps
        apps = [a for a in apps if a.get("device") != "Unpaired"]
        if not apps: raise Erreur("Le Raspberry Pi ne voit pas l'Apple TV. Est-elle allumée et sur le même réseau ?")
        if m.tool("get_install_status").get("install_in_progress"): raise Erreur("Une autre installation est en cours. Réessaie dans quelques minutes.")
        devices = m.tool("get_device_list"); accounts = m.tool("get_account_list")
        devices = devices.get("available_devices") or devices.get("items") or []; accounts = accounts.get("available_accounts") or accounts.get("items") or []
        ids = {a["id"] for a in apps}; before = statuses(m, ids)
        for a in apps:
            if a.get("signing_mode") not in (None, "", "apple_id"): raise Erreur("prisme est signée avec un certificat externe : mets-la à jour dans Apple TV App Manager.")
            d = [x for x in devices if x.get("name") == a.get("device")]; c = [x for x in accounts if x.get("account_email") == a.get("account")]
            # jamais au hasard : un autre compte installerait une deuxième prisme, vide
            if len(d) != 1: raise Erreur(f"Apple TV « {a.get('device')} » introuvable ou en double sur le Raspberry Pi.")
            if len(c) != 1: raise Erreur("Le compte Apple de prisme n'est plus connecté dans Apple TV App Manager.")
            args = {"ipa_url": v["url"], "device_id": d[0]["id"], "account_id": c[0]["account_id"]}
            for k in ("custom_identifier", "custom_icon_path"):
                if a.get(k): args[k] = a[k]
            r = m.tool("install_app", **args)
            if r.get("status") != "installing": raise Erreur("Apple TV App Manager demande un choix : ouvre son interface. " + str(r.get("message") or "")[:120])
        step("installation", "Signature puis envoi à l'Apple TV. prisme se fermera toute seule au moment de l'installation.")
        end = time.time() + limit
        while time.time() < end:
            time.sleep(poll)
            try: busy = m.tool("get_install_status").get("install_in_progress")
            except Erreur: continue
            if not busy: break
        else: raise Erreur("L'installation dure trop longtemps : regarde le journal d'Apple TV App Manager.")
        after = statuses(m, ids)
        for i in ids:
            s = after.get(i) or {}
            if not s.get("last_success") or s.get("last_refresh_at") == (before.get(i) or {}).get("last_refresh_at"):
                raise Erreur(ERR.get(s.get("last_error_code") or 0, "L'installation a échoué : regarde le journal d'Apple TV App Manager."))
        with open(SAVE, "w") as f: json.dump({"build": v["build"], "date": int(time.time())}, f)
        step("fini", f"Version {v['version']} ({v['build']}) installée.")
    except Erreur as e: step("erreur", str(e))
    except Exception as e:  # noqa: BLE001 : le service doit rester debout et le dire
        step("erreur", f"Problème inattendu sur le Raspberry Pi ({type(e).__name__}).")
    finally: lock.release()

def launch(device=""):
    if not lock.acquire(blocking=False): return False
    step("preparation", "Demande reçue par le Raspberry Pi.", build=0)
    threading.Thread(target=install, args=(device,), daemon=True).start()
    return True

def night():
    done = ""
    while True:
        time.sleep(300)
        t = time.localtime(); day = time.strftime("%Y%m%d", t); hm = t.tm_hour * 60 + t.tm_min
        if not options().get("mise_a_jour_la_nuit") or day == done or not 220 <= hm <= 260: continue
        try:
            if published(0)["build"] > installed() and launch(): done = day
        except Erreur as e: print("nuit :", e)


# --- ambiance cinéma (Home Assistant) ---------------------------------------------------------------------------------

HA = os.environ.get("PRISME_HA", "http://supervisor/core/api")
CHOIX = os.environ.get("PRISME_AMBIANCE", "/data/ambiance.json")
amb_lock = threading.Lock()
amb = {"lampes": [], "depuis": 0.0}      # lampes prises en charge pour la lecture en cours (vide : rien en cours)

def ha(path, body=None):
    tok = os.environ.get("SUPERVISOR_TOKEN") or ""
    if not tok: raise Erreur("Home Assistant n'est pas accessible : l'ambiance marche seulement avec l'application installée dans Home Assistant.")
    r = urllib.request.Request(HA + path, None if body is None else json.dumps(body).encode(), {"Authorization": "Bearer " + tok, "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(r, timeout=5) as x: return json.loads(x.read() or b"null")
    except (OSError, ValueError): raise Erreur("Home Assistant ne répond pas.")

def lampes():
    return [e for e in ha("/states") if str(e.get("entity_id", "")).startswith("light.")]

def choix():
    d = {"choisies": [], "film": 0, "pause": 30}
    try:
        with open(CHOIX) as f: d.update(json.load(f))
    except (OSError, ValueError): pass
    return d

def regler(d):
    pct = lambda v, n: max(0, min(100, v)) if isinstance(v, int) else n
    L = d.get("choisies")
    c = {"choisies": [x for x in L if isinstance(x, str) and re.fullmatch(r"light\.[a-z0-9_]{1,120}", x)][:60] if isinstance(L, list) else [],
         "film": pct(d.get("film"), 0), "pause": pct(d.get("pause"), 30)}
    with open(CHOIX, "w") as f: json.dump(c, f)
    return c

def niveau(L, n):
    if n == 0: ha("/services/light/turn_off", {"entity_id": L, "transition": 2})
    else: ha("/services/light/turn_on", {"entity_id": L, "brightness_pct": n, "transition": 2})

def ambiance(etat):
    """« film » baisse seulement les lampes déjà allumées : en plein jour, rien ne s'allume ni ne bouge."""
    with amb_lock:
        c = choix()
        if etat == "film":
            if amb["lampes"] and time.time() - amb["depuis"] > 6 * 3600: amb["lampes"] = []      # fin jamais reçue
            if not amb["lampes"]:
                L = [e["entity_id"] for e in lampes() if e["entity_id"] in c["choisies"] and e.get("state") == "on"]
                if not L: return "rien à baisser"
                ha("/services/scene/create", {"scene_id": "prisme_avant", "snapshot_entities": L})
                amb.update(lampes=L)
            amb["depuis"] = time.time(); niveau(amb["lampes"], c["film"])
        elif not amb["lampes"]: return "rien en cours"
        elif etat == "pause": niveau(amb["lampes"], c["pause"])
        else:
            ha("/services/scene/turn_on", {"entity_id": "scene.prisme_avant", "transition": 2})
            amb["lampes"] = []
        return "ok"


# --- serveur ----------------------------------------------------------------------------------------------------------

class H(BaseHTTPRequestHandler):
    server_version = "prisme"
    def log_message(self, *a): pass
    def out(self, code, d, html=False):
        b = d.encode() if html else json.dumps(d, ensure_ascii=False).encode()
        self.send_response(code); self.send_header("Content-Type", ("text/html" if html else "application/json") + "; charset=utf-8")
        self.send_header("Content-Length", str(len(b))); self.send_header("Cache-Control", "no-store"); self.end_headers(); self.wfile.write(b)

    def do_GET(self):
        p = self.path.split("?")[0]
        if p == "/etat":
            d = {"service": "prisme-maj", **state, "installee": installed(), "publiee": None}
            try: v = published(); d["publiee"] = {k: v[k] for k in ("version", "build", "date")}
            except Erreur as e: d["probleme"] = str(e)
            return self.out(200, d)
        if p == "/controle":
            try:
                a = Manager().prisme()
                return self.out(200, {"ok": True, "applis": [{"appareil": x.get("device"), "version": x.get("version"), "expire": x.get("expiration_date")} for x in a]})
            except Erreur as e: return self.out(200, {"ok": False, "message": str(e)})
        if p == "/ambiance":
            try:
                L = [{"id": e["entity_id"], "nom": (e.get("attributes") or {}).get("friendly_name") or e["entity_id"]} for e in lampes()]
                return self.out(200, {"service": "prisme-maj", **choix(), "lampes": sorted(L, key=lambda x: x["nom"].lower())})
            except Erreur as e: return self.out(200, {"service": "prisme-maj", "probleme": str(e)})
        if p == "/": return self.out(200, PAGE, html=True)
        self.out(404, {"erreur": "inconnu"})

    def do_POST(self):
        if self.path not in ("/mettre-a-jour", "/ambiance", "/ambiance/reglages"): return self.out(404, {"erreur": "inconnu"})
        if self.headers.get("X-Prisme") != "1": return self.out(403, {"erreur": "réservé à prisme"})
        n = min(int(self.headers.get("Content-Length") or 0), 9000)
        try: d = json.loads(self.rfile.read(n) or b"{}")
        except ValueError: d = {}
        if not isinstance(d, dict): d = {}
        if self.path.startswith("/ambiance"):
            try:
                if self.path.endswith("/reglages"): r = regler(d)
                elif d.get("etat") in ("film", "pause", "fin"): r = {"resultat": ambiance(d["etat"])}
                else: return self.out(400, {"erreur": "etat inconnu"})
                return self.out(200, {"service": "prisme-maj", **r})
            except Erreur as e: return self.out(200, {"service": "prisme-maj", "probleme": str(e)})
        new = launch(str(d.get("appareil") or "")[:80])
        self.out(202, {"service": "prisme-maj", "lance": new, **state})

PAGE = """<!doctype html><html lang=fr><meta charset=utf-8><meta name=viewport content="width=device-width"><title>prisme · mises à jour</title>
<style>body{font:17px/1.5 system-ui;max-width:34rem;margin:3rem auto;padding:0 1rem;background:#0e0f14;color:#eee}b{color:#fff}</style>
<h1>prisme · mises à jour</h1><p id=v>…</p><p id=c>…</p><p id=e></p><script>
const t=(i,x)=>document.getElementById(i).textContent=x;
fetch('controle').then(r=>r.json()).then(d=>t('c',d.ok?'Prêt ✓ '+d.applis.map(a=>'prisme '+a.version+' sur '+a.appareil).join(', '):'À régler : '+d.message));
const f=()=>fetch('etat').then(r=>r.json()).then(d=>{t('v',d.publiee?'Version publiée : '+d.publiee.version+' ('+d.publiee.build+')':(d.probleme||''));t('e',d.etape=='repos'?'':d.message)});f();setInterval(f,4000)</script></html>"""

if __name__ == "__main__":
    threading.Thread(target=night, daemon=True).start()
    print(f"prisme · mises à jour : écoute sur le port {PORT}")
    ThreadingHTTPServer(("0.0.0.0", PORT), H).serve_forever()
