"""python3 ha-addon/tests/test_installer.py — installer.sh contre un faux Supervisor (deux passages, domotique déjà en place)."""
import json, os, subprocess, threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
A, M, E = "d37c76ea_atvloadly", "205ec645_prisme_maj", "local_echo_hub"
repos, log = ["core"], []
apps = {A: dict(installed=False, state="stopped", options={"service_port": 5533, "mcp_enabled": False, "mcp_token": "", "avahi_ipv4": True}), M: dict(installed=False, state="stopped", options={"mcp_token": "", "mcp_port": 5533, "mise_a_jour_la_nuit": False}), E: dict(installed=True, state="started", options={"x": 1})}
class S(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def rep(self, d=None, ok=True):
        b = json.dumps({"result": "ok", "data": d if d is not None else {}} if ok else {"result": "error", "message": "inconnu"}).encode()
        self.send_response(200 if ok else 400); self.send_header("Content-Length", str(len(b))); self.end_headers(); self.wfile.write(b)
    def do_GET(self):
        p = self.path.strip("/").split("/")
        if self.path == "/store/repositories": return self.rep([{"source": r} for r in repos])
        if p[:2] == ["store", "addons"]: return self.rep({"installed": apps[p[2]]["installed"]}, len(repos) == 3)
        if p[0] == "addons": return self.rep(apps[p[1]])
        self.rep(ok=False)
    def do_POST(self):
        b = json.loads(self.rfile.read(int(self.headers.get("Content-Length") or 0)) or b"{}"); p = self.path.strip("/").split("/"); log.append(self.path)
        if self.path == "/store/repositories": repos.append(b["repository"])
        elif self.path == "/store/reload": pass
        elif p[-1] == "install": apps[p[2]]["installed"] = True
        elif p[-1] == "options": apps[p[1]].update(b)
        elif p[-1] in ("start", "restart"): apps[p[1]]["state"] = "started"
        else: return self.rep(ok=False)
        self.rep()
s = ThreadingHTTPServer(("127.0.0.1", 0), S); threading.Thread(target=s.serve_forever, daemon=True).start()
def run(): return subprocess.run(["bash", os.path.join(os.path.dirname(os.path.abspath(__file__)), "../installer.sh")], env={**os.environ, "no_proxy": "127.0.0.1", "SUPERVISOR_TOKEN": "t", "PRISME_SUPERVISOR": f"http://127.0.0.1:{s.server_port}"}, capture_output=True, text=True)
r = run(); assert r.returncode == 0, r.stderr
t = apps[A]["options"]["mcp_token"]
assert len(t) == 40 and apps[M]["options"]["mcp_token"] == t and t not in r.stdout + r.stderr
assert apps[A]["options"]["mcp_enabled"] and apps[A]["options"]["avahi_ipv4"] and apps[A]["watchdog"] and apps[A]["state"] == apps[M]["state"] == "started"
apps[M]["options"]["mise_a_jour_la_nuit"] = True; log.clear()
r = run(); assert r.returncode == 0, r.stderr
assert apps[A]["options"]["mcp_token"] == t and apps[M]["options"]["mise_a_jour_la_nuit"] and len(repos) == 3 and not any("install" in x for x in log)
assert not any(E in x for x in log) and apps[E]["options"] == {"x": 1}
print("OK\n" + r.stdout)
