#!/usr/bin/env bash
# =============================================================================
# Capa: Testing (orquestación del plan automatizado)
# Responsabilidad: Ejecutar en orden la validación funcional, la corrida 1
#   (calentamiento, 3 niveles de carga, estrés y recuperación) y la corrida 2
#   (repetición del escenario principal), guardando por corrida: resumen k6
#   (JSON), registro por solicitud (JOBREC), logs de ms-processing y
#   ms-gpu-pycuda, métricas persistidas en Supabase (CSV) y nvidia-smi dmon.
#   Al final genera tablas y gráficas con analyze_results.py.
#
# Uso (desde la raíz del repo, con el stack levantado y los usuarios creados):
#   python load-tests/test_users.py create /ruta/fuera/del/repo/k6_users.json
#   bash load-tests/run_plan.sh /ruta/fuera/del/repo/k6_users.json docs/evidence/load/AAAA-MM-DD_plan
# =============================================================================
set -uo pipefail

CREDS=${1:?Uso: run_plan.sh <credenciales.json> <directorio de salida>}
OUT=${2:?Uso: run_plan.sh <credenciales.json> <directorio de salida>}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
K6=${K6:-k6}
command -v "$K6" >/dev/null 2>&1 || K6="/c/Program Files/k6/k6.exe"
mkdir -p "$OUT"
OUT=$(cd "$OUT" && pwd)
cd "$ROOT"

# Credenciales de los usuarios de prueba y claves públicas de Supabase.
eval "$(python -I -c "
import json,sys; u=json.load(open(sys.argv[1]))
print(f\"export TEST_EMAIL='{u[0]['email']}' TEST_PASSWORD='{u[0]['password']}' TEST_EMAIL_B='{u[1]['email']}' TEST_PASSWORD_B='{u[1]['password']}'\")" "$CREDS")"
set -a; . <(grep -E '^(SUPABASE_URL|SUPABASE_ANON_KEY)=' .env); set +a
export NO_COLOR=1

entorno() {
  {
    echo "fecha: $(date -Iseconds)"
    echo "generador de carga: k6 $("$K6" version 2>/dev/null | head -1), en el MISMO equipo que el servidor (localhost:8080)"
    echo "red: generador -> Gateway por localhost; servicios -> Supabase (nube) por Internet"
    nvidia-smi --query-gpu=name,driver_version,memory.total,compute_cap --format=csv,noheader
    powershell.exe -NoProfile -Command "\$c=Get-CimInstance Win32_Processor; \$o=Get-CimInstance Win32_OperatingSystem; 'CPU: '+\$c.Name+' ('+\$c.NumberOfCores+' nucleos / '+\$c.NumberOfLogicalProcessors+' hilos)'; 'RAM: '+[math]::Round(\$o.TotalVisibleMemorySize/1MB,1)+' GB'; 'SO: '+\$o.Caption+' '+\$o.Version" 2>/dev/null | tr -d '\r'
    echo "docker: $(docker version --format '{{.Server.Version}}')"
    docker compose exec -T ms-gpu-pycuda python -c "import urllib.request,json; d=json.loads(urllib.request.urlopen('http://localhost:8000/internal/gpu/health/gpu').read()); print('gpu-service:', d['deviceName'], 'CUDA', d['cudaVersion'], '| concurrencia', d['concurrency']['maxConcurrentTasks'], '+ cola', d['concurrency']['maxQueueSize'])"
  } > "$OUT/entorno.txt" 2>&1
}

run_k6() { # <escenario> <dir> [args...]
  local sc=$1 dir=$2; shift 2
  mkdir -p "$dir"
  echo ">> k6 SCENARIO=$sc -> $dir"
  "$K6" run --no-color -q -e SCENARIO="$sc" -e SUMMARY_PATH="$dir/summary_$sc.json" \
    --console-output "$dir/k6_console_$sc.log" "$@" load-tests/gpu_concurrency_test.js > "$dir/k6_stdout_$sc.txt" 2>&1
  echo "   exit=$? (0 = todos los umbrales OK; 99 = algún umbral no se cumplió o se alcanzó una condición de finalización: ver k6_stdout)"
}

collect() { # <dir> <desde ISO>
  docker compose logs --no-color --since "$2" ms-processing | grep -E "JOB_(SUBMITTED|COMPLETED|FAILED)" | sed 's/^[^|]*| //' > "$1/ms-processing-jobs.log"
  docker compose logs --no-color --since "$2" ms-gpu-pycuda | grep -E "GPU_(COMPLETED|FAILED|REJECTED)|QUEUE" | sed 's/^[^|]*| //' > "$1/ms-gpu-pycuda.log"
  python -I load-tests/test_users.py export "$CREDS" "$1/db_processing_requests.csv"
}

entorno
cp load-tests/fixtures/sample_a_1280x720.jpg load-tests/fixtures/sample_b_1280x720.jpg "$OUT/" 2>/dev/null

# 1. Validación funcional
T0=$(date -u +%Y-%m-%dT%H:%M:%SZ)
run_k6 funcional "$OUT/funcional"
python -I -c "
import json,sys; d=json.load(open(sys.argv[1])); json.dump(d['setup_data']['reference'], open(sys.argv[2],'w'), indent=2)" \
  "$OUT/funcional/summary_funcional.json" "$OUT/referencia.json"
collect "$OUT/funcional" "$T0"
python -I load-tests/test_users.py clean-storage "$CREDS"

# 2. Corrida 1: calentamiento + carga (3 niveles) + estrés, y recuperación
T1=$(date -u +%Y-%m-%dT%H:%M:%SZ)
nvidia-smi dmon -s um -d 1 > "$OUT/run1_nvidia-smi-dmon.txt" 2>&1 &
DMON=$!
run_k6 plan "$OUT/run1" -e REFERENCE_FILE="$OUT/referencia.json"
echo ">> enfriamiento de 15 s antes de la recuperación"; sleep 15
run_k6 recuperacion "$OUT/run1" -e REFERENCE_FILE="$OUT/referencia.json"
kill $DMON 2>/dev/null
collect "$OUT/run1" "$T1"
python -I load-tests/test_users.py clean-storage "$CREDS"

# 3. Corrida 2: repetición del escenario principal (calentamiento + 3 niveles)
T2=$(date -u +%Y-%m-%dT%H:%M:%SZ)
run_k6 carga "$OUT/run2" -e REFERENCE_FILE="$OUT/referencia.json"
collect "$OUT/run2" "$T2"
python -I load-tests/test_users.py clean-storage "$CREDS"

# 4. Análisis: tablas CSV/Markdown y gráficas
python -I load-tests/analyze_results.py "$OUT"
echo ">> listo: $OUT"
