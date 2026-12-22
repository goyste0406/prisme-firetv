"""python3 ha-addon/tests/test_server.py — faux Apple TV App Manager (réponses en flux SSE, comme le vrai) et faux GitHub."""
import importlib.util, json, os, tempfile, threading, time, unittest, urllib.error, urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

T = tempfile.mkdtemp(); TOKEN = "x" * 24
F = {}
def reset(**k):
    F.clear(); F.update(apps=[dict(id=7, bundle_identifier="com.steven.iptvperso", device="Salon", account="s***@x.fr", signing_mode="apple_id", version="1.8")],
        devices=[dict(id="d1", name="Salon"), dict(id="d2", name="Chambre")], accounts=[dict(account_id="a1", account_email="s***@x.fr"), dict(account_id="a2", account_email="l***@x.fr")],
        busy=0, at="2026-01-01T00:00:00Z", works=True, calls=[], json=False); F.update(k)

HA = {"l": {}, "c": []}
class Fake(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_GET(self):
        if self.path == "/ha/states":
            b = json.dumps([{"entity_id": k, "state": v, "attributes": {"friendly_name": k[6:].title()}} for k, v in HA["l"].items()] + [{"entity_id": "switch.prise", "state": "on"}]).encode()
            self.send_response(200); self.send_header("Content-Length", str(len(b))); self.end_headers(); self.wfile.write(b); return
        b = json.dumps({"body": "Version 1.8 (build 300) du 1", "assets": [{"name": "prisme-AppleTV.ipa", "browser_download_url": "https://github.com/x/prisme-AppleTV.ipa"}]}).encode()
        self.send_response(200); self.send_header("Content-Length", str(len(b))); self.end_headers(); self.wfile.write(b)
    def do_POST(self):
        q = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        if self.path.startswith("/ha/services/"):
            HA["c"].append((self.path[13:], q)); self.send_response(200); self.send_header("Content-Length", "2"); self.end_headers(); self.wfile.write(b"[]"); return
        if self.headers.get("Authorization") != "Bearer " + TOKEN: self.send_response(401); self.send_header("Content-Length", "0"); self.end_headers(); return
        if "id" not in q: self.send_response(202); self.send_header("Content-Length", "0"); self.end_headers(); return
        r = {"protocolVersion": "2025-06-18"} if q["method"] == "initialize" else self.tool(q["params"]["name"], q["params"]["arguments"])
        m = json.dumps({"jsonrpc": "2.0", "id": q["id"], "result": r})
        b = (m if F["json"] else "event: message\ndata: " + m + "\n\n").encode()
        self.send_response(200); self.send_header("Content-Type", "application/json" if F["json"] else "text/event-stream"); self.send_header("Mcp-Session-Id", "s1"); self.send_header("Content-Length", str(len(b))); self.end_headers(); self.wfile.write(b)
    def tool(self, n, a):
        F["calls"].append((n, a))
        if n == "get_app_list": d = {"items": F["apps"]}
        elif n == "get_device_list": d = {"available_devices": F["devices"]}
        elif n == "get_account_list": d = {"available_accounts": F["accounts"]}
        elif n == "get_refresh_status": d = {"items": [{"app_id": x["id"], "last_success": True, "last_refresh_at": F["at"], "last_error_code": 0} for x in F["apps"]]}
        elif n == "get_install_status":
            d = {"install_in_progress": F["busy"] > 0}
            if F["busy"]:
                F["busy"] -= 1
                if not F["busy"] and F["works"]: F["at"] = "2026-02-02T00:00:00Z"
        elif n == "install_app": F["busy"] = 3; d = {"status": "installing"}
        return {"structuredContent": d, "content": [{"type": "text", "text": json.dumps(d)}]}

fake = ThreadingHTTPServer(("127.0.0.1", 0), Fake); threading.Thread(target=fake.serve_forever, daemon=True).start()
B = f"http://127.0.0.1:{fake.server_port}"
def opt(tok=TOKEN): json.dump({"mcp_token": tok}, open(T + "/o.json", "w"))
opt()
os.environ.update(PRISME_RELEASE=B + "/r", PRISME_MCP=B + "/mcp", PRISME_OPTIONS=T + "/o.json", PRISME_ETAT=T + "/e.json", PRISME_POLL="0.02",
    PRISME_HA=B + "/ha", PRISME_AMBIANCE=T + "/amb.json", SUPERVISOR_TOKEN="ha")
sp = importlib.util.spec_from_file_location("srv", os.path.join(os.path.dirname(__file__), "../prisme_maj/server.py")); srv = importlib.util.module_from_spec(sp); sp.loader.exec_module(srv)
web = ThreadingHTTPServer(("127.0.0.1", 0), srv.H); threading.Thread(target=web.serve_forever, daemon=True).start()
W = f"http://127.0.0.1:{web.server_port}"
def get(p): return json.load(urllib.request.urlopen(W + p, timeout=5))
def post(h={"X-Prisme": "1"}, body=b"{}"): return json.load(urllib.request.urlopen(urllib.request.Request(W + "/mettre-a-jour", body, h), timeout=5))
def run(body=b"{}"):
    post(body=body)
    for _ in range(200):
        d = get("/etat")
        if d["etape"] in ("fini", "erreur"): return d
        time.sleep(0.02)
    raise AssertionError("trop long")
def installs(): return [a for n, a in F["calls"] if n == "install_app"]

class Tests(unittest.TestCase):
    def setUp(self): reset(); opt()
    def test_ok(self):
        d = run(); self.assertEqual((d["etape"], d["installee"], d["publiee"]["build"]), ("fini", 300, 300))
        self.assertEqual(installs(), [{"ipa_url": "https://github.com/x/prisme-AppleTV.ipa", "device_id": "d1", "account_id": "a1"}])
    def test_ok_json(self): F["json"] = True; self.assertEqual(run()["etape"], "fini")
    def test_echec(self): F["works"] = False; self.assertEqual(run()["etape"], "erreur")
    def test_jamais_un_autre_compte(self):
        F["accounts"] = F["accounts"][1:]; d = run(); self.assertEqual(d["etape"], "erreur"); self.assertEqual(installs(), [])
    def test_pas_installee(self): F["apps"] = []; self.assertIn("première installation", run()["message"]); self.assertEqual(installs(), [])
    def test_occupe(self): F["busy"] = 500; self.assertIn("en cours", run()["message"]); self.assertEqual(installs(), [])
    def test_mauvais_jeton(self): opt("y" * 24); self.assertIn("refuse", run()["message"]); opt(""); self.assertIn("mcp_token", run()["message"])
    def test_page_web_refusee(self):
        with self.assertRaises(urllib.error.HTTPError) as c: post(h={})
        self.assertEqual(c.exception.code, 403); self.assertEqual(F["calls"], [])
    def test_adresse_imposee(self):
        run(b'{"ipa_url":"https://ailleurs/x.ipa","appareil":"Chambre"}'); self.assertEqual(installs()[0]["ipa_url"], "https://github.com/x/prisme-AppleTV.ipa"); self.assertEqual(installs()[0]["device_id"], "d1")
    def test_double_appui(self):
        F["works"] = True; post(); self.assertFalse(post()["lance"])
        while get("/etat")["etape"] not in ("fini", "erreur"): time.sleep(0.02)
        self.assertEqual(len(installs()), 1)
def amb(d, p="/ambiance", h={"X-Prisme": "1"}): return json.load(urllib.request.urlopen(urllib.request.Request(W + p, json.dumps(d).encode(), h), timeout=5))
class Ambiance(unittest.TestCase):
    def setUp(self):
        HA["l"] = {"light.salon": "on", "light.lampe": "on", "light.cuisine": "off", "light.chambre": "on"}; HA["c"] = []; srv.amb["lampes"] = []
        amb({"choisies": ["light.salon", "light.cuisine", "switch.prise", "light.x;rm"], "film": 5, "pause": 30}, "/ambiance/reglages")
    def test_liste(self):
        d = get("/ambiance"); self.assertEqual([x["id"] for x in d["lampes"]], ["light.chambre", "light.cuisine", "light.lampe", "light.salon"])
        self.assertEqual((d["choisies"], d["film"], d["pause"]), (["light.salon", "light.cuisine"], 5, 30))
    def test_film_pause_fin(self):
        for e in ("film", "pause", "film", "fin"): self.assertEqual(amb({"etat": e})["resultat"], "ok")
        self.assertEqual([c[0] for c in HA["c"]], ["scene/create", "light/turn_on", "light/turn_on", "light/turn_on", "scene/turn_on"])
        self.assertEqual(HA["c"][0][1]["snapshot_entities"], ["light.salon"])       # la cuisine, éteinte, ne s'allume jamais
        self.assertEqual([c[1].get("brightness_pct") for c in HA["c"][1:4]], [5, 30, 5]); self.assertEqual(srv.amb["lampes"], [])
    def test_eteindre(self):
        amb({"choisies": ["light.salon"], "film": 0, "pause": 200}, "/ambiance/reglages"); amb({"etat": "film"}); self.assertEqual(HA["c"][-1][0], "light/turn_off")
        amb({"etat": "pause"}); self.assertEqual(HA["c"][-1][1]["brightness_pct"], 100)
    def test_tout_eteint(self):
        HA["l"]["light.salon"] = "off"
        for e in ("film", "pause", "fin"): amb({"etat": e})
        self.assertEqual(HA["c"], [])
    def test_refus(self):
        for d, h, code in (({"etat": "film"}, {}, 403), ({"etat": "boum"}, {"X-Prisme": "1"}, 400)):
            with self.assertRaises(urllib.error.HTTPError) as c: amb(d, h=h)
            self.assertEqual(c.exception.code, code)
        self.assertEqual(HA["c"], [])
    def test_sans_home_assistant(self):
        t = os.environ.pop("SUPERVISOR_TOKEN")
        try: self.assertIn("Home Assistant", get("/ambiance")["probleme"])
        finally: os.environ["SUPERVISOR_TOKEN"] = t
if __name__ == "__main__": unittest.main()
