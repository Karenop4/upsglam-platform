"""
Capa: Testing (datos de prueba del plan de carga)
Responsabilidad: Crear, exportar y eliminar los 2 usuarios de prueba del plan
  k6 en Supabase (Auth + perfil, historial, métricas GPU y archivos de Storage).
Regla de Dependencia: Usa la Admin API de Supabase con SUPABASE_SERVICE_ROLE_KEY
  leída de .env. Las contraseñas se generan al azar y se guardan solo en el
  archivo de credenciales indicado (fuera del repositorio). No imprime secretos.

Uso (desde la raíz del repo):
  python load-tests/test_users.py create        <credenciales.json>
  python load-tests/test_users.py export        <credenciales.json> <salida.csv>
  python load-tests/test_users.py clean-storage <credenciales.json>
  python load-tests/test_users.py delete        <credenciales.json>
"""
import csv
import json
import secrets
import sys
import urllib.error
import urllib.request

USERS = [("k6-tester-a@upsglam.test", "k6_tester_a"), ("k6-tester-b@upsglam.test", "k6_tester_b")]


def load_env(path=".env"):
    env = {}
    for line in open(path, encoding="utf-8"):
        line = line.strip()
        if line and not line.startswith("#") and "=" in line:
            k, v = line.split("=", 1)
            env[k.strip()] = v.strip().strip('"').strip("'")
    return env


ENV = load_env()
BASE = ENV["SUPABASE_URL"].rstrip("/")
KEY = ENV["SUPABASE_SERVICE_ROLE_KEY"]
H = {"apikey": KEY, "Authorization": f"Bearer {KEY}", "Content-Type": "application/json"}
BUCKETS = [ENV.get("SUPABASE_STORAGE_BUCKET") or "upsglam-images", ENV.get("SUPABASE_PRIVATE_BUCKET") or "upsglam-originals"]


def call(method, url, body=None, headers=None):
    req = urllib.request.Request(url, method=method, headers={**H, **(headers or {})},
                                 data=json.dumps(body).encode() if body is not None else None)
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            raw = r.read()
            return r.status, (json.loads(raw) if raw else None), r.headers
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode()[:300], e.headers


def list_files(bucket, prefix):
    out, offset = [], 0
    while True:
        st, items, _ = call("POST", f"{BASE}/storage/v1/object/list/{bucket}", {"prefix": prefix, "limit": 1000, "offset": offset})
        if st != 200:
            raise SystemExit(f"list {bucket}/{prefix}: HTTP {st} {items}")
        for it in items:
            path = f"{prefix}/{it['name']}"
            out += list_files(bucket, path) if it.get("id") is None else [path]
        if len(items) < 1000:
            return out
        offset += 1000


def checked_users(creds_path):
    users = json.load(open(creds_path, encoding="utf-8"))
    expected = {e for e, _ in USERS}
    for u in users:
        st, au, _ = call("GET", f"{BASE}/auth/v1/admin/users/{u['id']}")
        if st == 200 and (au.get("email") != u["email"] or u["email"] not in expected):
            raise SystemExit(f"ABORTADO: {u['id']} no es un usuario de prueba")
        u["exists"] = st == 200
    return users


def create(creds_path):
    out = []
    for email, username in USERS:
        password = "K6!" + secrets.token_urlsafe(18)
        st, body, _ = call("POST", f"{BASE}/auth/v1/admin/users",
                           {"email": email, "password": password, "email_confirm": True, "user_metadata": {"username": username}})
        if st in (200, 201):
            uid = body["id"]
        else:
            st2, users, _ = call("GET", f"{BASE}/auth/v1/admin/users?per_page=1000")
            match = [u for u in (users or {}).get("users", []) if u.get("email") == email]
            if not match:
                raise SystemExit(f"No se pudo crear {email}: HTTP {st} {body}")
            uid = match[0]["id"]
            call("PUT", f"{BASE}/auth/v1/admin/users/{uid}", {"password": password, "email_confirm": True})
        st, prof, _ = call("GET", f"{BASE}/rest/v1/profiles?id=eq.{uid}&select=id")
        if st == 200 and not prof:
            call("POST", f"{BASE}/rest/v1/profiles", {"id": uid, "username": username})
        print(f"{email}: id={uid}")
        out.append({"email": email, "password": password, "id": uid})
    json.dump(out, open(creds_path, "w", encoding="utf-8"))


def export(creds_path, out_csv):
    """Exporta processing_requests + gpu_metrics de los usuarios de prueba (lo que persistió el backend)."""
    rows = []
    for u in checked_users(creds_path):
        offset = 0
        while True:
            st, page, _ = call("GET", f"{BASE}/rest/v1/processing_requests?user_id=eq.{u['id']}"
                                      f"&select=id,user_id,filter_code,status,error_code,created_at,completed_at,parameters,"
                                      f"gpu_metrics(image_width,image_height,block_dim,grid_dim,total_threads,kernel_time_ms,transfer_time_ms,queue_wait_ms,device_name)"
                                      f"&order=created_at&limit=1000&offset={offset}")
            if st != 200:
                raise SystemExit(f"export: HTTP {st} {page}")
            for r in page:
                m = r.pop("gpu_metrics") or {}
                if isinstance(m, list):
                    m = m[0] if m else {}
                rows.append({**r, "parameters": json.dumps(r["parameters"]), **{f"db_{k}": (json.dumps(v) if isinstance(v, dict) else v) for k, v in m.items()}})
            if len(page) < 1000:
                break
            offset += 1000
    fields = sorted({k for r in rows for k in r})
    with open(out_csv, "w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=fields)
        w.writeheader()
        w.writerows(rows)
    print(f"{len(rows)} solicitudes exportadas a {out_csv}")


def clean_storage(creds_path):
    for u in checked_users(creds_path):
        total = 0
        for b in BUCKETS:
            files = list_files(b, u["id"])
            for i in range(0, len(files), 500):
                st, res, _ = call("DELETE", f"{BASE}/storage/v1/object/{b}", {"prefixes": files[i:i + 500]})
                if st != 200:
                    raise SystemExit(f"delete {b}: HTTP {st} {res}")
            total += len(files)
        print(f"{u['email']}: {total} archivos eliminados de Storage")


def delete(creds_path):
    clean_storage(creds_path)
    for u in checked_users(creds_path):
        if u["exists"]:
            st, res, _ = call("DELETE", f"{BASE}/auth/v1/admin/users/{u['id']}")
            print(f"{u['email']}: eliminado (HTTP {st}); perfil, historial y métricas se borran en cascada")


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else ""
    if cmd == "create":
        create(sys.argv[2])
    elif cmd == "export":
        export(sys.argv[2], sys.argv[3])
    elif cmd == "clean-storage":
        clean_storage(sys.argv[2])
    elif cmd == "delete":
        delete(sys.argv[2])
    else:
        raise SystemExit(__doc__)
