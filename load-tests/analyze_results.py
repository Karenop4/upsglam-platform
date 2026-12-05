"""
Capa: Testing (análisis del plan de carga, estrés y recuperación)
Responsabilidad: Leer los resultados de run_plan.sh y generar:
  - jobs_<corrida>.csv: una fila por solicitud, uniendo el registro de k6
    (JOBREC), las etapas de ms-processing, el log de ms-gpu-pycuda y las
    métricas persistidas en Supabase (por job_id = request_id).
  - resumen_fases.csv / .md: mediana y p95 del procesamiento completo,
    procesamientos exitosos por segundo, errores y rechazos por fase.
  - correlacion.md: concordancia de métricas GPU entre API, logs y base.
  - gráficas PNG.
Regla de Dependencia: solo lee archivos del directorio de evidencias; no
  contacta servicios. Uso: python load-tests/analyze_results.py <dir_plan>
  <dir_plan> debe ser una carpeta dentro de docs/evidence/load/.
"""
import csv
import json
import re
import statistics as st
import sys
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402

EVIDENCE_ROOT = Path(__file__).resolve().parent.parent / "docs" / "evidence" / "load"

PHASE_ORDER = ["calentamiento", "carga_1", "carga_2", "carga_3", "estres", "recuperacion"]
MEASURED = [p for p in PHASE_ORDER if p != "calentamiento"]
LABEL = {"calentamiento": "Calentamiento (2 VU)", "carga_1": "Carga 1 (2 VU)", "carga_2": "Carga 2 (4 VU)",
         "carga_3": "Carga 3 (8 VU)", "estres": "Estrés (8→32 VU)", "recuperacion": "Recuperación (2 VU)"}
KV = re.compile(r"([\w+]+)=('[^']*'|\([^)]*\)|\S+)")


def pct(values, q):
    if not values:
        return None
    v = sorted(values)
    k = (len(v) - 1) * q
    f, c = int(k), min(int(k) + 1, len(v) - 1)
    return v[f] + (v[c] - v[f]) * (k - f)


def fmt(x, nd=0):
    return "—" if x is None else f"{x:,.{nd}f}".replace(",", " ")


# ---------------------------------------------------------------- lectura
def read_jobrecs(run_dir):
    recs = []
    for log in sorted(run_dir.glob("k6_console_*.log")):
        for line in log.read_text(encoding="utf-8", errors="ignore").splitlines():
            m = re.search(r'msg="JOBREC (.*)"(?:\s+source=\S+)?\s*$', line)
            if m:
                rec = json.loads(json.loads(f'"{m.group(1)}"'))
                # Versiones anteriores del script registraban una descarga fallida de
                # Storage como invalid_result ("user_ok=true png=false"): se reclasifica.
                err = rec.get("error") or ""
                if rec.get("outcome") == "invalid_result" and "user_ok=true" in err and "png=false" in err:
                    rec["outcome"] = "download_failed"
                    rec["error"] = "descarga de Storage fallida (estado HTTP no registrado en esta versión)"
                recs.append(rec)
    return recs


def read_kv_log(path, event, id_key):
    out = {}
    if not path.exists():
        return out
    for line in path.read_text(encoding="utf-8", errors="ignore").splitlines():
        if event not in line:
            continue
        kv = {k: v.strip("'") for k, v in KV.findall(line)}
        if id_key in kv:
            out[kv[id_key]] = kv
    return out


def read_db(path):
    if not path.exists():
        return {}
    with open(path, encoding="utf-8") as f:
        return {r["id"]: r for r in csv.DictReader(f)}


def fnum(x):
    try:
        return float(x)
    except (TypeError, ValueError):
        return None


def build_jobs(run_dir):
    recs = read_jobrecs(run_dir)
    proc = read_kv_log(run_dir / "ms-processing-jobs.log", "JOB_COMPLETED", "job_id")
    gpu = read_kv_log(run_dir / "ms-gpu-pycuda.log", "GPU_COMPLETED", "request_id")
    db = read_db(run_dir / "db_processing_requests.csv")
    t0 = min((r["t"] for r in recs), default=0)
    rows = []
    for r in recs:
        j = r.get("job")
        p, g, d = proc.get(j, {}), gpu.get(j, {}), db.get(j, {})
        rows.append({
            "fase": r["phase"], "t_rel_s": round((r["t"] - t0) / 1000, 2), "vu": r["vu"], "vus_activos": r.get("vus"),
            "usuario": r["user"], "job_id": j, "http": r["http"], "resultado": r["outcome"], "error": r.get("error"),
            "completo_ms": r.get("full_ms"), "post_ms": r.get("post_ms"), "descarga_ms": r.get("download_ms"),
            "kernel_ms_api": r.get("kernel_ms"), "cola_ms_api": r.get("queue_ms"), "transfer_ms_api": r.get("transfer_ms"),
            "proc_total_ms": fnum(p.get("total_ms")), "proc_insert_ms": fnum(p.get("insert_ms")),
            "proc_upload_gpu_ms": fnum(p.get("upload+gpu_ms")), "proc_result_ms": fnum(p.get("result_ms")),
            "proc_persist_ms": fnum(p.get("persist_ms")),
            "kernel_ms_log_gpu": fnum(g.get("kernel_ms")), "kernel_ms_db": fnum(d.get("db_kernel_time_ms")),
            "hilos_db": fnum(d.get("db_total_threads")), "grid_db": d.get("db_grid_dim"), "bloque_db": d.get("db_block_dim"),
            "estado_db": d.get("status"), "en_log_processing": j in proc, "en_log_gpu": j in gpu, "en_db": j in db,
        })
    return rows


# ---------------------------------------------------------------- resumen
def phase_stats(rows, phase):
    rs = [r for r in rows if r["fase"] == phase]
    if not rs:
        return None
    ok = [r for r in rs if r["resultado"] == "ok"]
    full = [r["completo_ms"] for r in ok]
    start = min(r["t_rel_s"] for r in rs)
    end = max(r["t_rel_s"] + (r["completo_ms"] or r["post_ms"] or 0) / 1000 for r in rs)
    window = max(end - start, 1e-9)
    stages = {k: st.median([r[k] for r in ok if r[k] is not None]) if any(r[k] is not None for r in ok) else None
              for k in ["proc_insert_ms", "proc_upload_gpu_ms", "proc_result_ms", "proc_persist_ms", "descarga_ms"]}
    return {
        "fase": phase, "solicitudes": len(rs), "exitosas": len(ok),
        "rechazos_429": sum(r["resultado"] == "rejected" for r in rs),
        "fallos": sum(r["resultado"] not in ("ok", "rejected") for r in rs),
        "pct_error": 100 * sum(r["resultado"] != "ok" for r in rs) / len(rs),
        "ventana_s": window, "exitosas_por_s": len(ok) / window,
        "mediana_ms": pct(full, 0.5), "p95_ms": pct(full, 0.95),
        "mediana_post_ms": pct([r["post_ms"] for r in ok], 0.5), "p95_post_ms": pct([r["post_ms"] for r in ok], 0.95),
        "mediana_kernel_ms": pct([r["kernel_ms_api"] for r in ok if r["kernel_ms_api"] is not None], 0.5),
        "p95_cola_ms": pct([r["cola_ms_api"] for r in ok if r["cola_ms_api"] is not None], 0.95),
        **{f"mediana_{k}": v for k, v in stages.items()},
    }


def http_stats(rows, phase, label=None):
    """Métricas por petición HTTP de una fase, separadas del procesamiento completo.

    Cada tarea hace 2 peticiones: POST /processing/jobs y, si el POST devolvió la
    URL, GET de la imagen final en Supabase Storage. Aquí cuentan todas las
    peticiones (también las de tareas fallidas o rechazadas); el procesamiento
    completo, en cambio, solo cuenta tareas exitosas y verificadas.
    """
    rs = [r for r in rows if r["fase"] == phase]
    if not rs:
        return None
    ok = [r for r in rs if r["resultado"] == "ok"]
    posts = [r["post_ms"] for r in rs if r["post_ms"] is not None]
    downs = [r for r in rs if r["descarga_ms"] is not None]
    post_err = sum(str(r["http"]) != "200" for r in rs)
    down_err = sum(r["resultado"] == "download_failed" for r in rs)
    n_http = len(rs) + len(downs)
    return {
        "fase": label or phase, "tareas": len(rs), "peticiones_http": n_http,
        "post_n": len(rs), "post_no_200": post_err,
        "post_mediana_ms": pct(posts, 0.5), "post_p95_ms": pct(posts, 0.95),
        "descarga_n": len(downs), "descarga_fallida": down_err,
        "descarga_mediana_ms": pct([r["descarga_ms"] for r in downs], 0.5),
        "descarga_p95_ms": pct([r["descarga_ms"] for r in downs], 0.95),
        "pct_http_fallidas": 100 * (post_err + down_err) / n_http,
        "procesamientos_exitosos": len(ok),
        "completo_mediana_ms": pct([r["completo_ms"] for r in ok], 0.5),
        "completo_p95_ms": pct([r["completo_ms"] for r in ok], 0.95),
    }


def md_http_table(stats):
    head = ("| Fase | Tareas | Peticiones HTTP | POST: mediana / p95 (ms) | POST ≠ 200 | Descargas | "
            "Descarga: mediana / p95 (ms) | Descargas fallidas | % peticiones fallidas | "
            "Procesamientos exitosos | Completo: mediana / p95 (ms) |\n|---|---|---|---|---|---|---|---|---|---|---|\n")
    return head + "".join(
        f"| {LABEL.get(s['fase'], s['fase'])} | {s['tareas']} | {s['peticiones_http']} | "
        f"{fmt(s['post_mediana_ms'])} / {fmt(s['post_p95_ms'])} | {s['post_no_200']} | {s['descarga_n']} | "
        f"{fmt(s['descarga_mediana_ms'])} / {fmt(s['descarga_p95_ms'])} | {s['descarga_fallida']} | "
        f"{fmt(s['pct_http_fallidas'], 1)} | {s['procesamientos_exitosos']} | "
        f"{fmt(s['completo_mediana_ms'])} / {fmt(s['completo_p95_ms'])} |\n" for s in stats)


def k6_http_totals(run_dir):
    """Totales HTTP que reporta k6 en cada summary_*.json (toda la ejecución)."""
    out = []
    for f in sorted(run_dir.glob("summary_*.json")):
        m = json.loads(f.read_text(encoding="utf-8"))["metrics"]
        dur = m.get("http_req_duration", {}).get("values", {})
        failed = m.get("http_req_failed", {}).get("values", {})
        out.append({
            "archivo": f.name, "peticiones_http": m.get("http_reqs", {}).get("values", {}).get("count"),
            "http_por_s": m.get("http_reqs", {}).get("values", {}).get("rate"),
            "http_mediana_ms": dur.get("med"), "http_p95_ms": dur.get("p(95)"),
            "http_fallidas": failed.get("passes"), "pct_http_fallidas": 100 * failed["rate"] if "rate" in failed else None,
            "iteraciones": m.get("iterations", {}).get("values", {}).get("count"),
            "procesamientos_ok": m.get("processing_ok", {}).get("values", {}).get("count"),
        })
    return out


# Mesetas del estrés según el plan (gpu_concurrency_test.js): rampa de 15 s y
# meseta de 30 s por nivel. Se miden solo las mesetas, por solicitudes iniciadas
# dentro de cada una; la ventana es exactamente la duración de la meseta.
STRESS_PLATEAUS = [(12, 15, 45), (16, 60, 90), (24, 105, 135), (32, 150, 180)]


def stress_levels(rows):
    rs = [r for r in rows if r["fase"] == "estres"]
    if not rs:
        return []
    t0 = min(r["t_rel_s"] for r in rs)
    out = []
    for vus, start, end in STRESS_PLATEAUS:
        label = f"Meseta {vus} VU"
        sub = [dict(r, fase=label) for r in rs if start <= r["t_rel_s"] - t0 < end]
        s = phase_stats(sub, label)
        if s:
            s["ventana_s"] = end - start
            s["exitosas_por_s"] = s["exitosas"] / (end - start)
            out.append(s)
    return out


def write_csv(path, rows):
    if not rows:
        return
    with open(path, "w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0].keys()))
        w.writeheader()
        w.writerows(rows)


def md_table(stats, title_col="Fase", labels=LABEL):
    head = (f"| {title_col} | Solicitudes | Exitosas | 429 | Fallos | % error | Ventana (s) | Exitosas/s | "
            "Mediana completo (ms) | p95 completo (ms) | Mediana POST (ms) | Mediana kernel (ms) | p95 cola GPU (ms) |\n"
            "|---|---|---|---|---|---|---|---|---|---|---|---|---|\n")
    body = "".join(
        f"| {labels.get(s['fase'], s['fase'])} | {s['solicitudes']} | {s['exitosas']} | {s['rechazos_429']} | {s['fallos']} | "
        f"{fmt(s['pct_error'], 1)} | {fmt(s['ventana_s'], 1)} | {fmt(s['exitosas_por_s'], 2)} | {fmt(s['mediana_ms'])} | "
        f"{fmt(s['p95_ms'])} | {fmt(s['mediana_post_ms'])} | {fmt(s['mediana_kernel_ms'], 3)} | {fmt(s['p95_cola_ms'], 1)} |\n"
        for s in stats)
    return head + body


# ---------------------------------------------------------------- correlación
def correlation(rows):
    ok = [r for r in rows if r["resultado"] == "ok"]
    n = len(ok)
    in_proc = sum(r["en_log_processing"] for r in ok)
    in_gpu = sum(r["en_log_gpu"] for r in ok)
    in_db = sum(r["en_db"] for r in ok)
    d_log = [abs(r["kernel_ms_api"] - r["kernel_ms_log_gpu"]) for r in ok if r["kernel_ms_api"] is not None and r["kernel_ms_log_gpu"] is not None]
    d_db = [abs(r["kernel_ms_api"] - r["kernel_ms_db"]) for r in ok if r["kernel_ms_api"] is not None and r["kernel_ms_db"] is not None]
    db_status = sum(r["estado_db"] == "COMPLETED" for r in ok)
    return {"n": n, "in_proc": in_proc, "in_gpu": in_gpu, "in_db": in_db, "db_completed": db_status,
            "max_diff_log": max(d_log) if d_log else None, "max_diff_db": max(d_db) if d_db else None,
            "n_diff_log": len(d_log), "n_diff_db": len(d_db)}


# ---------------------------------------------------------------- gráficas
def charts(out, runs):
    out.mkdir(exist_ok=True)
    colors = {"run1": "#1f5aa6", "run2": "#e0a100"}

    # 1. Mediana y p95 del procesamiento completo por fase
    fig, ax = plt.subplots(figsize=(10, 4.8))
    width = 0.38
    for i, (run, data) in enumerate(runs.items()):
        stats = [s for s in data["stats"] if s["fase"] in MEASURED]
        xs = [MEASURED.index(s["fase"]) + (i - 0.5) * width for s in stats]
        ax.bar(xs, [s["mediana_ms"] / 1000 for s in stats], width, color=colors[run], label=f"{run} mediana")
        ax.scatter(xs, [s["p95_ms"] / 1000 for s in stats], color="black", marker="_", s=400, zorder=3,
                   label=f"{run} p95" if i == 0 else None)
    ax.set_xticks(range(len(MEASURED)), [LABEL[p] for p in MEASURED], rotation=15)
    ax.set_ylabel("Procesamiento completo (s)")
    ax.set_title("Mediana (barra) y p95 (línea) del procesamiento completo por fase")
    ax.legend(fontsize=8)
    ax.grid(axis="y", alpha=0.3)
    fig.tight_layout()
    fig.savefig(out / "latencia_por_fase.png", dpi=130)
    plt.close(fig)

    # 2. Procesamientos exitosos por segundo y % de error
    fig, ax = plt.subplots(figsize=(10, 4.8))
    ax2 = ax.twinx()
    for i, (run, data) in enumerate(runs.items()):
        stats = [s for s in data["stats"] if s["fase"] in MEASURED]
        xs = [MEASURED.index(s["fase"]) + (i - 0.5) * width for s in stats]
        ax.bar(xs, [s["exitosas_por_s"] for s in stats], width, color=colors[run], label=f"{run} exitosas/s")
        ax2.plot(xs, [s["pct_error"] for s in stats], "o--", color="crimson" if i == 0 else "darkred", label=f"{run} % error")
    ax.set_xticks(range(len(MEASURED)), [LABEL[p] for p in MEASURED], rotation=15)
    ax.set_ylabel("Procesamientos exitosos por segundo")
    ax2.set_ylabel("% de errores y rechazos")
    ax2.set_ylim(0, max(5, ax2.get_ylim()[1]))
    ax.set_title("Rendimiento y errores por fase")
    ax.legend(loc="upper left", fontsize=8)
    ax2.legend(loc="upper right", fontsize=8)
    ax.grid(axis="y", alpha=0.3)
    fig.tight_layout()
    fig.savefig(out / "rendimiento_y_errores.png", dpi=130)
    plt.close(fig)

    # 3. Línea de tiempo de la corrida 1
    rows = runs["run1"]["rows"]
    fig, ax = plt.subplots(figsize=(12, 4.8))
    for phase in PHASE_ORDER:
        rs = [r for r in rows if r["fase"] == phase and r["resultado"] == "ok"]
        ax.scatter([r["t_rel_s"] for r in rs], [r["completo_ms"] / 1000 for r in rs], s=8, label=LABEL[phase])
    bad = [r for r in rows if r["resultado"] != "ok"]
    if bad:
        ax.scatter([r["t_rel_s"] for r in bad], [0] * len(bad), marker="x", color="red", label="error / 429")
    ax3 = ax.twinx()
    vrows = sorted((r for r in rows if r["vus_activos"]), key=lambda r: r["t_rel_s"])
    ax3.step([r["t_rel_s"] for r in vrows], [r["vus_activos"] for r in vrows], where="post", color="gray", alpha=0.6)
    ax3.set_ylabel("Usuarios activos (VU)")
    ax.set_xlabel("Tiempo desde el inicio (s)")
    ax.set_ylabel("Procesamiento completo (s)")
    ax.set_title("Corrida 1: tiempo de cada procesamiento y usuarios activos")
    ax.legend(fontsize=7, markerscale=2, loc="upper left")
    ax.grid(alpha=0.3)
    fig.tight_layout()
    fig.savefig(out / "linea_de_tiempo_run1.png", dpi=130)
    plt.close(fig)

    # 4. Desglose de tiempos (medianas) por fase
    parts = [("proc_insert_ms", "Crear registro (PostgREST)"), ("proc_upload_gpu_ms", "Subir original + GPU"),
             ("proc_result_ms", "Resultado → Storage"), ("proc_persist_ms", "Persistir métricas"),
             ("descarga_ms", "Descarga de la imagen final")]
    stats = [s for s in runs["run1"]["stats"] if s["fase"] in MEASURED]
    fig, ax = plt.subplots(figsize=(10, 5.6))
    bottom = [0] * len(stats)
    for key, label in parts:
        vals = [(s[f"mediana_{key}"] or 0) / 1000 for s in stats]
        ax.bar([LABEL[s["fase"]] for s in stats], vals, bottom=bottom, label=label)
        bottom = [b + v for b, v in zip(bottom, vals)]
    for i, s in enumerate(stats):
        ax.annotate(f"kernel {fmt(s['mediana_kernel_ms'], 2)} ms", (i, bottom[i]), ha="center", va="bottom", fontsize=8)
    ax.set_ylabel("Mediana por etapa (s)")
    ax.set_title("Corrida 1: desglose del tiempo de un procesamiento (el kernel GPU es despreciable)")
    ax.legend(fontsize=8, loc="upper center", bbox_to_anchor=(0.5, -0.2), ncol=3)
    plt.xticks(rotation=15)
    fig.tight_layout()
    fig.savefig(out / "desglose_por_etapa.png", dpi=130)
    plt.close(fig)

    # 5. Estrés por nivel de usuarios
    lv = runs["run1"]["stress"]
    if lv:
        fig, ax = plt.subplots(figsize=(8, 4.5))
        ax.plot([s["fase"] for s in lv], [s["mediana_ms"] / 1000 if s["mediana_ms"] else 0 for s in lv], "o-", label="mediana")
        ax.plot([s["fase"] for s in lv], [s["p95_ms"] / 1000 if s["p95_ms"] else 0 for s in lv], "s-", label="p95")
        ax2 = ax.twinx()
        ax2.bar([s["fase"] for s in lv], [s["exitosas_por_s"] for s in lv], alpha=0.25, color="green", label="exitosas/s")
        ax.set_ylabel("Procesamiento completo (s)")
        ax2.set_ylabel("Exitosas por segundo")
        ax.set_title("Estrés: latencia y rendimiento según usuarios activos")
        ax.legend(loc="upper left")
        ax2.legend(loc="lower right")
        ax.grid(alpha=0.3)
        fig.tight_layout()
        fig.savefig(out / "estres_por_nivel.png", dpi=130)
        plt.close(fig)


# ---------------------------------------------------------------- main
def resolve_plan_dir(arg):
    """Devuelve la carpeta de evidencias indicada, solo si es una carpeta
    directa de docs/evidence/load/. La ruta que se usa sale del listado de esa
    carpeta, nunca del argumento, para no leer ni escribir fuera de ella."""
    wanted = Path(arg).resolve()
    for candidate in EVIDENCE_ROOT.iterdir():
        if candidate.is_dir() and candidate.resolve() == wanted:
            return candidate
    sys.exit(f"Directorio no válido: {arg}. Debe ser una carpeta dentro de {EVIDENCE_ROOT}.")


def main(plan_dir):
    plan = resolve_plan_dir(plan_dir)
    out = plan / "analisis"
    out.mkdir(exist_ok=True)
    runs = {}
    for run in ["run1", "run2"]:
        d = plan / run
        if not d.exists():
            continue
        rows = build_jobs(d)
        write_csv(out / f"jobs_{run}.csv", rows)
        stats = [s for s in (phase_stats(rows, p) for p in PHASE_ORDER) if s]
        http = [s for s in (http_stats(rows, p) for p in PHASE_ORDER) if s]
        runs[run] = {"rows": rows, "stats": stats, "stress": stress_levels(rows), "corr": correlation(rows),
                     "http": http, "k6_http": k6_http_totals(d)}
        write_csv(out / f"resumen_fases_{run}.csv", stats)
        write_csv(out / f"http_vs_completo_{run}.csv", http)
        if runs[run]["stress"]:
            write_csv(out / f"estres_por_nivel_{run}.csv", runs[run]["stress"])

    md = ["# Resultados del plan de carga, estrés y recuperación\n",
          "Generado por `load-tests/analyze_results.py`. **Procesamiento completo** = `POST /processing/jobs` "
          "(síncrono: responde cuando la imagen ya está procesada y guardada) + descarga de la imagen final desde Supabase Storage. "
          "Las estadísticas de tiempo son solo de procesamientos **exitosos y verificados** (usuario, PNG 1280×720 y SHA-256 igual a la referencia). "
          "Los rechazos `429` y los fallos se cuentan aparte y nunca como éxitos. Exitosas/s = exitosas ÷ ventana medida de la fase.\n"]
    for run, data in runs.items():
        title = "Corrida 1 (carga + estrés + recuperación)" if run == "run1" else "Corrida 2 (repetición del escenario principal)"
        md.append(f"\n## {title}\n\n" + md_table(data["stats"]))
        if data["stress"]:
            md.append("\n### Estrés por nivel de usuarios activos\n\n" + md_table(data["stress"], "Usuarios activos", {}))
        md.append(f"\n### Métricas HTTP frente al procesamiento completo ({run})\n\n"
                  "Cada tarea usa 2 peticiones HTTP: `POST /processing/jobs` y la descarga de la imagen final "
                  "desde Supabase Storage (solo si el POST devolvió la URL). Las columnas HTTP cuentan **todas** las "
                  "peticiones, también las de tareas fallidas o rechazadas; las de procesamiento completo solo cuentan "
                  "tareas exitosas y verificadas. Una petición HTTP exitosa no equivale a un procesamiento completado.\n\n"
                  + md_http_table(data["http"]))
        if data["k6_http"]:
            md.append("\nTotales HTTP que reporta k6 para toda la ejecución. Incluyen también las peticiones de "
                      "`setup` (inicio de sesión en Supabase Auth, catálogo de filtros y resultado de referencia) "
                      "y del calentamiento, por eso no coinciden con la suma de las fases medidas:\n\n"
                      "| Resumen k6 | Peticiones HTTP | Peticiones/s | Mediana (ms) | p95 (ms) | Fallidas | "
                      "Iteraciones (tareas) | Procesamientos exitosos |\n|---|---|---|---|---|---|---|---|\n"
                      + "".join(f"| `{k['archivo']}` | {k['peticiones_http']} | {fmt(k['http_por_s'], 2)} | "
                                f"{fmt(k['http_mediana_ms'])} | {fmt(k['http_p95_ms'])} | "
                                f"{k['http_fallidas']} ({fmt(k['pct_http_fallidas'], 2)} %) | {k['iteraciones']} | "
                                f"{k['procesamientos_ok'] if k['procesamientos_ok'] is not None else '—'} |\n"
                                for k in data["k6_http"]))
        c = data["corr"]
        md.append(f"\n### Correlación de métricas GPU ({run})\n\n"
                  f"| Comprobación | Resultado |\n|---|---|\n"
                  f"| Procesamientos exitosos verificados | {c['n']} |\n"
                  f"| Encontrados en el log de ms-processing (`JOB_COMPLETED job_id`) | {c['in_proc']} / {c['n']} |\n"
                  f"| Encontrados en el log de ms-gpu-pycuda (`GPU_COMPLETED request_id`) | {c['in_gpu']} / {c['n']} |\n"
                  f"| Persistidos en Supabase (`processing_requests` + `gpu_metrics`) con estado COMPLETED | {c['db_completed']} / {c['n']} |\n"
                  f"| Diferencia máx. de `kernel_ms` API vs log GPU | {fmt(c['max_diff_log'], 4)} ms ({c['n_diff_log']} comparados) |\n"
                  f"| Diferencia máx. de `kernel_ms` API vs base de datos | {fmt(c['max_diff_db'], 4)} ms ({c['n_diff_db']} comparados) |\n")
    if "run1" in runs and "run2" in runs:
        md.append("\n## Consistencia entre corridas (escenario principal)\n\n"
                  "Variación = (run2 − run1) ÷ run1.\n\n"
                  "| Fase | Mediana run1 → run2 (ms) | Variación | p95 run1 → run2 (ms) | Variación | "
                  "Exitosas/s run1 → run2 | Variación |\n|---|---|---|---|---|---|---|\n")
        s1 = {s["fase"]: s for s in runs["run1"]["stats"]}

        def var(a, b):
            return "—" if not a or b is None else f"{100 * (b - a) / a:+.1f} %"

        for s in runs["run2"]["stats"]:
            a = s1.get(s["fase"])
            if a and s["fase"] != "calentamiento":
                md.append(f"| {LABEL[s['fase']]} | {fmt(a['mediana_ms'])} → {fmt(s['mediana_ms'])} | "
                          f"{var(a['mediana_ms'], s['mediana_ms'])} | {fmt(a['p95_ms'])} → {fmt(s['p95_ms'])} | "
                          f"{var(a['p95_ms'], s['p95_ms'])} | {fmt(a['exitosas_por_s'], 2)} → "
                          f"{fmt(s['exitosas_por_s'], 2)} | {var(a['exitosas_por_s'], s['exitosas_por_s'])} |\n")
    if "run1" in runs:
        s1 = {s["fase"]: s for s in runs["run1"]["stats"]}
        if "recuperacion" in s1 and "carga_1" in s1:
            a, b = s1["carga_1"], s1["recuperacion"]
            md.append(f"\n## Recuperación frente al escenario inicial (mismos 2 usuarios)\n\n"
                      f"| Métrica | Carga 1 (antes del estrés) | Recuperación (después) |\n|---|---|---|\n"
                      f"| Mediana completo (ms) | {fmt(a['mediana_ms'])} | {fmt(b['mediana_ms'])} |\n"
                      f"| p95 completo (ms) | {fmt(a['p95_ms'])} | {fmt(b['p95_ms'])} |\n"
                      f"| Exitosas/s | {fmt(a['exitosas_por_s'], 2)} | {fmt(b['exitosas_por_s'], 2)} |\n"
                      f"| % error | {fmt(a['pct_error'], 1)} | {fmt(b['pct_error'], 1)} |\n")
    for run, data in runs.items():
        bad = [r for r in data["rows"] if r["resultado"] != "ok"]
        if bad:
            kinds = {}
            for r in bad:
                k = (r["fase"], r["resultado"], r["error"] or f"HTTP {r['http']}")
                kinds.setdefault(k, []).append(r)
            md.append(f"\n## Detalle de fallos y rechazos ({run})\n\n"
                      "| Fase | Tipo | Detalle | Cantidad | Usuarios activos | Tiempo hasta el fallo (ms) |\n"
                      "|---|---|---|---|---|---|\n")
            names = {"download_failed": "Descarga de la imagen final fallida", "failed": "Error del backend",
                     "rejected": "Rechazo 429", "invalid_result": "Resultado incorrecto (usuario o imagen)"}
            for (phase, kind, err), rs in sorted(kinds.items()):
                vus = sorted({r["vus_activos"] for r in rs if r["vus_activos"]})
                t = [r["completo_ms"] for r in rs if r["completo_ms"]]
                md.append(f"| {LABEL.get(phase, phase)} | {names.get(kind, kind)} | {err} | {len(rs)} | "
                          f"{min(vus) if vus else '—'}–{max(vus) if vus else '—'} | {fmt(min(t)) + '–' + fmt(max(t)) if t else '—'} |\n")
            n_wrong = sum(r["resultado"] == "invalid_result" for r in data["rows"])
            md.append(f"\nResultados entregados a otro usuario o con imagen distinta de la referencia: **{n_wrong}**.\n")
    if runs:
        charts(out, runs)
        md.append("\n## Gráficas\n\n" + "".join(f"![{p.stem}]({p.name})\n\n" for p in sorted(out.glob("*.png"))))
    (out / "resultados.md").write_text("".join(md), encoding="utf-8")
    print(f"Análisis escrito en {out}")


if __name__ == "__main__":
    main(sys.argv[1])
