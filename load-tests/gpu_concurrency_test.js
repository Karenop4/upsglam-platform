// =============================================================================
// Capa: Testing (plan automatizado de validación, carga, estrés y recuperación)
// Responsabilidad: Plan k6 que usa la misma API que la app móvil (a través del
//   API Gateway, con usuarios autenticados de Supabase) y genera solicitudes
//   reales de procesamiento PyCUDA. Mide el flujo completo: envío de la imagen
//   (POST /processing/jobs, síncrono) + descarga de la imagen final desde
//   Supabase Storage, y verifica en cada iteración la correspondencia
//   solicitud / usuario / resultado contra un resultado validado previamente.
//
//   SCENARIO=funcional    validación funcional (6 filtros, entradas inválidas,
//                         recuperación tras fallo, historial, aislamiento).
//   SCENARIO=plan         calentamiento + 3 niveles de carga + estrés.
//   SCENARIO=recuperacion carga baja tras el estrés (se compara con carga_1).
//   SCENARIO=carga        calentamiento + 3 niveles (repetición del escenario
//                         principal para comprobar consistencia).
//   SCENARIO=rafaga       ráfaga simultánea (demostración de la cola y el 429).
//
// Regla de Dependencia: se ejecuta externamente contra el API Gateway. Guía y
//   condiciones de ejecución en load-tests/README.md; orquestación completa en
//   load-tests/run_plan.sh; análisis en load-tests/analyze_results.py.
// =============================================================================

import http from 'k6/http';
import crypto from 'k6/crypto';
import encoding from 'k6/encoding';
import exec from 'k6/execution';
import { check, fail, group, sleep } from 'k6';
import { Counter, Rate, Trend } from 'k6/metrics';
import { textSummary } from 'https://jslib.k6.io/k6-summary/0.1.0/index.js';

// ---------------------------------------------------------------------------
// Configuración
// ---------------------------------------------------------------------------
const BASE_URL = (__ENV.API_BASE_URL || 'http://localhost:8080/api/v1').replace(/\/$/, '');
const SCENARIO = (__ENV.SCENARIO || 'funcional').toLowerCase();
const SUMMARY_PATH = __ENV.SUMMARY_PATH || 'results/summary.json';
const REQUEST_TIMEOUT = __ENV.REQUEST_TIMEOUT || '90s';

// Escenario representativo (fijo): efecto institucional UPS_IDENTITY con sus
// parámetros por defecto sobre imágenes de 1280x720, la resolución que produce
// la cámara de la app (ResolutionPreset.high). Cada usuario envía una imagen
// distinta para poder verificar el aislamiento de resultados.
const REP_FILTER = __ENV.FILTER || 'UPS_IDENTITY';
const IMAGES = {
  A: { name: 'sample_a_1280x720.jpg', bytes: open('./fixtures/sample_a_1280x720.jpg', 'b') },
  B: { name: 'sample_b_1280x720.jpg', bytes: open('./fixtures/sample_b_1280x720.jpg', 'b') },
};
const INVALID_FILE = open('./fixtures/invalid_not_image.jpg', 'b');
const TOO_WIDE = open('./fixtures/too_wide_4097x8.png', 'b');
const EXPECTED_W = 1280;
const EXPECTED_H = 720;
// Hashes de referencia validados en una ejecución anterior (opcional): si se
// indica, cada ejecución debe reproducir exactamente el mismo resultado.
const REFERENCE = __ENV.REFERENCE_FILE ? JSON.parse(open(__ENV.REFERENCE_FILE)) : null;

const FILTER_CODES = ['MEDIA', 'NITIDEZ', 'LAPLACIANO', 'UPS_IDENTITY', 'EXTRA_1', 'EXTRA_2'];
const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

// Niveles del plan (usuarios simultáneos = VUs en modelo cerrado, sin pausa).
const WARMUP_VUS = 2;
const LOAD_LEVELS = [2, 4, 8];
const LEVEL_DURATION = __ENV.LEVEL_DURATION || '60s';
const PHASE_GAP_S = 10; // pausa entre fases para no mezclar iteraciones en curso
const STRESS_STAGES = [
  { target: 12, duration: '15s' }, { target: 12, duration: '30s' },
  { target: 16, duration: '15s' }, { target: 16, duration: '30s' },
  { target: 24, duration: '15s' }, { target: 24, duration: '30s' },
  { target: 32, duration: '15s' }, { target: 32, duration: '30s' },
];
// Condiciones de finalización del estrés, definidas ANTES de ejecutar:
//   - p95 del procesamiento completo > 30 s, o
//   - más del 5 % de fallos (errores o timeouts; un 429 es rechazo, no fallo), o
//   - más del 50 % de rechazos 429, o
//   - alcanzar 32 usuarios simultáneos (límite fijado por el generador, que
//     corre en el mismo equipo que el servidor, y por la cuota de Supabase).
const STRESS_P95_LIMIT_MS = 30000;
const STRESS_FAIL_LIMIT = 0.05;
const STRESS_REJECT_LIMIT = 0.5;

// ---------------------------------------------------------------------------
// Métricas propias (todas heredan la etiqueta `phase` de su escenario)
// ---------------------------------------------------------------------------
const fullMs = new Trend('processing_full_ms', true);   // POST + descarga, solo éxitos
const postMs = new Trend('processing_post_ms', true);   // solo POST, solo éxitos
const downloadMs = new Trend('result_download_ms', true);
const kernelMs = new Trend('gpu_kernel_ms', true);
const queueWaitMs = new Trend('gpu_queue_wait_ms', true);
const okCount = new Counter('processing_ok');
const rejectedCount = new Counter('processing_rejected');   // 429 GPU_QUEUE_FULL
const failedCount = new Counter('processing_failed');       // cualquier otro fallo
const failRate = new Rate('processing_fail_rate');
const rejectRate = new Rate('processing_reject_rate');
const resultValid = new Rate('result_valid');               // usuario + PNG + hash correctos

// ---------------------------------------------------------------------------
// Escenarios
// ---------------------------------------------------------------------------
function seconds(d) { return parseInt(d, 10) * (d.endsWith('m') ? 60 : 1); }

function buildPlan(includeStress) {
  const sc = {};
  let t = 0;
  sc.calentamiento = {
    executor: 'constant-vus', exec: 'loadIteration', vus: WARMUP_VUS, duration: '30s',
    startTime: `${t}s`, gracefulStop: '30s', tags: { phase: 'calentamiento' },
  };
  t += 30 + PHASE_GAP_S;
  LOAD_LEVELS.forEach((vus, i) => {
    sc[`carga_${i + 1}`] = {
      executor: 'constant-vus', exec: 'loadIteration', vus, duration: LEVEL_DURATION,
      startTime: `${t}s`, gracefulStop: '30s', tags: { phase: `carga_${i + 1}` },
    };
    t += seconds(LEVEL_DURATION) + PHASE_GAP_S;
  });
  if (includeStress) {
    sc.estres = {
      executor: 'ramping-vus', exec: 'loadIteration', startVUs: LOAD_LEVELS[2],
      stages: STRESS_STAGES, startTime: `${t}s`, gracefulRampDown: '30s', gracefulStop: '30s',
      tags: { phase: 'estres' },
    };
  }
  return sc;
}

const SCENARIOS = {
  funcional: {
    funcional: { executor: 'per-vu-iterations', exec: 'funcional', vus: 1, iterations: 1, maxDuration: '5m', tags: { phase: 'funcional' } },
  },
  plan: buildPlan(true),
  carga: buildPlan(false),
  recuperacion: {
    recuperacion: { executor: 'constant-vus', exec: 'loadIteration', vus: LOAD_LEVELS[0], duration: LEVEL_DURATION, gracefulStop: '30s', tags: { phase: 'recuperacion' } },
  },
  rafaga: {
    rafaga: { executor: 'per-vu-iterations', exec: 'loadIteration', vus: parseInt(__ENV.BURST_VUS || '40', 10), iterations: 1, maxDuration: '3m', tags: { phase: 'rafaga' } },
  },
};
if (!SCENARIOS[SCENARIO]) {
  throw new Error(`SCENARIO inválido: ${SCENARIO}. Use funcional | plan | recuperacion | carga | rafaga`);
}

const thresholds = {
  // Ningún resultado puede pertenecer a otro usuario ni diferir de la referencia.
  result_valid: ['rate==1'],
};
if (SCENARIO === 'funcional') {
  thresholds.checks = ['rate==1'];
}
if (SCENARIO === 'plan') {
  // Condiciones de finalización del estrés: k6 aborta al cumplirse (tras 30 s
  // de evaluación) y run_plan.sh continúa con la fase de recuperación.
  thresholds['processing_full_ms{phase:estres}'] = [{ threshold: `p(95)<${STRESS_P95_LIMIT_MS}`, abortOnFail: true, delayAbortEval: '30s' }];
  thresholds['processing_fail_rate{phase:estres}'] = [{ threshold: `rate<${STRESS_FAIL_LIMIT}`, abortOnFail: true, delayAbortEval: '30s' }];
  thresholds['processing_reject_rate{phase:estres}'] = [{ threshold: `rate<${STRESS_REJECT_LIMIT}`, abortOnFail: true, delayAbortEval: '30s' }];
}
for (const phase of Object.keys(SCENARIOS[SCENARIO]).filter((p) => p !== 'funcional')) {
  // Submétricas por fase para que aparezcan en el resumen (sin umbral real).
  thresholds[`processing_full_ms{phase:${phase}}`] = thresholds[`processing_full_ms{phase:${phase}}`] || ['max>=0'];
  thresholds[`processing_ok{phase:${phase}}`] = ['count>=0'];
}

export const options = {
  scenarios: SCENARIOS[SCENARIO],
  thresholds,
  summaryTrendStats: ['avg', 'min', 'med', 'p(90)', 'p(95)', 'max', 'count'],
  setupTimeout: '3m',
};

// 429 es un rechazo controlado esperado y 400/401/404 son respuestas esperadas
// en la validación funcional: ninguno cuenta como fallo HTTP de transporte.
http.setResponseCallback(http.expectedStatuses(200, 400, 401, 404, 429));

// ---------------------------------------------------------------------------
// Autenticación (dos usuarios reales de Supabase Auth)
// ---------------------------------------------------------------------------
function jwtSub(token) {
  return JSON.parse(encoding.b64decode(token.split('.')[1], 'rawurl', 's')).sub;
}

function login(email, password) {
  const res = http.post(`${__ENV.SUPABASE_URL.replace(/\/$/, '')}/auth/v1/token?grant_type=password`,
    JSON.stringify({ email, password }),
    { headers: { 'Content-Type': 'application/json', apikey: __ENV.SUPABASE_ANON_KEY }, tags: { name: 'supabase-login' } });
  if (res.status !== 200) fail(`Login de Supabase falló para ${email} (HTTP ${res.status})`);
  return res.json('access_token');
}

function resolveToken(tokenVar, emailVar, passVar) {
  if (__ENV[tokenVar]) return __ENV[tokenVar];
  if (__ENV[emailVar] && __ENV[passVar]) {
    if (!__ENV.SUPABASE_URL || !__ENV.SUPABASE_ANON_KEY) fail('Se requieren SUPABASE_URL y SUPABASE_ANON_KEY para iniciar sesión.');
    return login(__ENV[emailVar], __ENV[passVar]);
  }
  fail(`Defina ${tokenVar} o ${emailVar}/${passVar} (ver load-tests/README.md).`);
}

// ---------------------------------------------------------------------------
// Llamadas
// ---------------------------------------------------------------------------
function auth(user) { return { Authorization: `Bearer ${user.token}` }; }

function submitRequest(user, filterCode, fileBytes, fileName, contentType, params = {}) {
  const body = { image: http.file(fileBytes, fileName, contentType), filterCode };
  if (params.kernelSize !== undefined) body.kernelSize = String(params.kernelSize);
  if (params.intensity !== undefined) body.intensity = String(params.intensity);
  return ['POST', `${BASE_URL}/processing/jobs`, body,
    { headers: auth(user), timeout: REQUEST_TIMEOUT, tags: { name: 'POST /processing/jobs' } }];
}

function submit(user, filterCode, imageKey, params) {
  const img = IMAGES[imageKey];
  const [, url, body, p] = submitRequest(user, filterCode, img.bytes, img.name, 'image/jpeg', params);
  return http.post(url, body, p);
}

function safeJson(res) {
  try { return res.json(); } catch (e) { return null; }
}

/** Descarga la imagen final y devuelve {ok, hash, w, h, ms}. */
function download(url) {
  const res = http.get(url, { responseType: 'binary', timeout: REQUEST_TIMEOUT, tags: { name: 'GET imagen procesada' } });
  if (res.status !== 200 || !res.body) return { ok: false, status: res.status, ms: res.timings.duration };
  const b = new Uint8Array(res.body);
  const isPng = b.length > 24 && b[0] === 137 && b[1] === 80 && b[2] === 78 && b[3] === 71;
  const be32 = (o) => ((b[o] << 24) >>> 0) + (b[o + 1] << 16) + (b[o + 2] << 8) + b[o + 3];
  return {
    ok: isPng, status: res.status, ms: res.timings.duration, bytes: b.length,
    w: isPng ? be32(16) : 0, h: isPng ? be32(20) : 0,
    hash: crypto.sha256(res.body, 'hex'),
  };
}

// ---------------------------------------------------------------------------
// setup: usuarios, catálogo y resultado de referencia validado
// ---------------------------------------------------------------------------
export function setup() {
  const tA = resolveToken('TOKEN', 'TEST_EMAIL', 'TEST_PASSWORD');
  const tB = resolveToken('TOKEN_B', 'TEST_EMAIL_B', 'TEST_PASSWORD_B');
  const users = { A: { token: tA, sub: jwtSub(tA) }, B: { token: tB, sub: jwtSub(tB) } };

  const cat = http.get(`${BASE_URL}/processing/filters`, { headers: auth(users.A) });
  if (cat.status !== 200) fail(`GET /processing/filters respondió ${cat.status}`);
  const codes = cat.json().map((f) => f.code);
  const missing = FILTER_CODES.filter((c) => !codes.includes(c));
  if (missing.length) fail(`Faltan filtros en el catálogo: ${missing.join(', ')}`);

  // Referencia del escenario representativo, sin carga: cada usuario procesa su
  // imagen dos veces; ambas descargas deben ser PNG 1280x720 idénticos
  // (determinismo). Bajo carga, cada resultado se compara con esta referencia.
  const reference = {};
  for (const key of ['A', 'B']) {
    const hashes = [];
    for (let i = 0; i < 2; i++) {
      const res = submit(users[key], REP_FILTER, key);
      const job = safeJson(res);
      if (res.status !== 200 || !job || job.status !== 'COMPLETED') fail(`Referencia ${key}: HTTP ${res.status} ${res.body}`);
      const d = download(job.processedImageUrl);
      if (!d.ok || d.w !== EXPECTED_W || d.h !== EXPECTED_H) fail(`Referencia ${key}: PNG inválido (${d.status}, ${d.w}x${d.h})`);
      hashes.push(d.hash);
    }
    if (hashes[0] !== hashes[1]) fail(`Referencia ${key}: el resultado no es determinista (${hashes[0]} != ${hashes[1]})`);
    reference[key] = { image: IMAGES[key].name, filter: REP_FILTER, sha256: hashes[0], width: EXPECTED_W, height: EXPECTED_H };
    if (REFERENCE && REFERENCE[key] && REFERENCE[key].sha256 !== hashes[0]) {
      fail(`Referencia ${key}: difiere de ${__ENV.REFERENCE_FILE} (${REFERENCE[key].sha256} != ${hashes[0]})`);
    }
  }
  console.log(`SETUP usuarios A=${users.A.sub} B=${users.B.sub} referencia A=${reference.A.sha256.slice(0, 12)} B=${reference.B.sha256.slice(0, 12)}`);
  return { users, reference };
}

// ---------------------------------------------------------------------------
// Iteración del plan de carga: procesamiento completo + verificación
// ---------------------------------------------------------------------------
export function loadIteration(data) {
  const key = __VU % 2 === 1 ? 'A' : 'B';            // VUs impares = usuario A, pares = B
  const user = data.users[key];
  const phase = exec.scenario.name; // = etiqueta `phase` del escenario
  const t0 = Date.now();
  const res = submit(user, REP_FILTER, key);
  const job = safeJson(res);
  const rec = {
    t: t0, phase, vu: __VU, vus: exec.instance.vusActive, user: key, http: res.status, job: job && job.id ? job.id : (job && job.jobId) || null,
    post_ms: Math.round(res.timings.duration), outcome: 'failed', error: null,
  };

  if (res.status === 200 && job && job.status === 'COMPLETED') {
    const d = download(job.processedImageUrl);
    const m = job.gpuMetrics || {};
    const userOk = job.userId === user.sub && job.filterCode === REP_FILTER;
    const valid = userOk && d.ok && d.w === EXPECTED_W && d.h === EXPECTED_H && d.hash === data.reference[key].sha256;
    // result_valid mide corrección (usuario + imagen idéntica a la referencia). Una
    // descarga fallida de Storage no es un resultado incorrecto: se cuenta aparte.
    if (d.ok || !userOk) resultValid.add(valid);
    rec.download_status = d.status;
    rec.download_ms = Math.round(d.ms);
    rec.full_ms = Math.round(res.timings.duration + d.ms);
    rec.server_ms = job.totalTimeMs;
    rec.kernel_ms = m.kernelTimeMs;
    rec.queue_ms = m.queueWaitMs;
    rec.transfer_ms = m.transferTimeMs;
    rec.threads = m.totalThreads;
    rec.valid = valid;
    if (valid) {
      rec.outcome = 'ok';
      okCount.add(1);
      fullMs.add(rec.full_ms);
      postMs.add(res.timings.duration);
      downloadMs.add(d.ms);
      if (m.kernelTimeMs !== undefined) kernelMs.add(m.kernelTimeMs);
      if (m.queueWaitMs !== undefined && m.queueWaitMs !== null) queueWaitMs.add(m.queueWaitMs);
      failRate.add(false);
    } else if (userOk && !d.ok) {
      rec.outcome = 'download_failed';
      rec.error = `descarga de Storage HTTP ${d.status}`;
      failedCount.add(1);
      failRate.add(true);
    } else {
      rec.outcome = 'invalid_result';
      rec.error = `user_ok=${userOk} png=${d.ok} ${d.w}x${d.h} hash_ok=${d.hash === data.reference[key].sha256}`;
      failedCount.add(1);
      failRate.add(true);
    }
    rejectRate.add(false);
  } else if (res.status === 429) {
    rec.outcome = 'rejected';
    rec.error = job && job.errorCode;
    rejectedCount.add(1);
    rejectRate.add(true);
    failRate.add(false);
  } else {
    rec.error = job && job.errorCode ? job.errorCode : `HTTP ${res.status}${res.error ? ' ' + res.error : ''}`;
    failedCount.add(1);
    failRate.add(true);
    rejectRate.add(false);
  }
  console.log(`JOBREC ${JSON.stringify(rec)}`);
  if (rec.outcome === 'rejected') sleep(2); // respeta Retry-After
}


// ---------------------------------------------------------------------------
// Validación funcional (SCENARIO=funcional)
// ---------------------------------------------------------------------------
function expectError(res, status, code, label) {
  const body = safeJson(res);
  return check(res, { [label]: (r) => r.status === status && (!code || (body && body.errorCode === code)) });
}

export function funcional(data) {
  const { A, B } = data.users;
  const processed = [];

  group('1. Los 6 filtros (imagen A, parámetros por defecto)', () => {
    for (const code of FILTER_CODES) {
      const res = submit(A, code, 'A');
      const job = safeJson(res);
      const m = job && job.gpuMetrics;
      const d = job && job.processedImageUrl ? download(job.processedImageUrl) : { ok: false };
      check(res, {
        [`${code}: COMPLETED`]: () => res.status === 200 && job.status === 'COMPLETED',
        [`${code}: userId y filterCode correctos`]: () => job.userId === A.sub && job.filterCode === code,
        [`${code}: métricas GPU (bloque, grid, hilos, tiempo)`]: () => m && m.kernelTimeMs > 0
          && m.totalThreads === m.gridDim.x * m.gridDim.y * m.gridDim.z * m.blockDim.x * m.blockDim.y * m.blockDim.z,
        [`${code}: imagen final PNG 1280x720 descargable`]: () => d.ok && d.w === EXPECTED_W && d.h === EXPECTED_H,
      });
      if (job && job.id) processed.push(job.id);
      console.log(`FUNCREC ${JSON.stringify({ filter: code, job: job && job.id, http: res.status, kernel_ms: m && m.kernelTimeMs, block: m && m.blockDim, grid: m && m.gridDim, threads: m && m.totalThreads, png_bytes: d.bytes, sha256: d.hash })}`);
    }
  });

  group('2. Parámetros explícitos', () => {
    const job = safeJson(submit(A, 'MEDIA', 'A', { kernelSize: 9 }));
    check(job, { 'MEDIA kernelSize=9 se aplica': (j) => j && j.status === 'COMPLETED' && j.parameters.kernelSize === 9 });
  });

  group('3. Entradas inválidas (mensaje claro, sin ocupar la GPU)', () => {
    const post = (args) => http.post(args[1], args[2], args[3]);
    expectError(post(submitRequest(A, 'MEDIA', INVALID_FILE, 'foto.jpg', 'image/jpeg')), 400, 'INVALID_IMAGE', 'archivo no válido: 400 INVALID_IMAGE');
    expectError(post(submitRequest(A, 'MEDIA', TOO_WIDE, 'ancha.png', 'image/png')), 400, 'IMAGE_TOO_LARGE_DIMENSIONS', 'imagen 4097x8: 400 IMAGE_TOO_LARGE_DIMENSIONS');
    expectError(submit(A, 'NO_EXISTE', 'A'), 400, 'UNKNOWN_FILTER', 'filtro desconocido: 400 UNKNOWN_FILTER');
    expectError(submit(A, 'MEDIA', 'A', { kernelSize: 4 }), 400, 'INVALID_PARAMETERS', 'kernelSize par: 400 INVALID_PARAMETERS');
    expectError(submit(A, 'NITIDEZ', 'A', { intensity: 99 }), 400, 'INVALID_PARAMETERS', 'intensity fuera de rango: 400 INVALID_PARAMETERS');
    expectError(submit(A, 'EXTRA_2', 'A', { intensity: 1 }), 400, 'INVALID_PARAMETERS', 'parámetro no declarado: 400 INVALID_PARAMETERS');
    check(http.get(`${BASE_URL}/processing/filters`), { 'sin token: 401': (r) => r.status === 401 });
  });

  group('4. Recuperación: tras las solicitudes fallidas se atiende una válida', () => {
    const res = submit(A, REP_FILTER, 'A');
    const job = safeJson(res);
    const d = job && job.processedImageUrl ? download(job.processedImageUrl) : { ok: false };
    check(res, {
      'solicitud válida posterior: COMPLETED': () => res.status === 200 && job.status === 'COMPLETED',
      'resultado idéntico a la referencia': () => d.hash === data.reference.A.sha256,
    });
  });

  group('5. Historial y permisos', () => {
    const hist = http.get(`${BASE_URL}/processing/history?limit=50`, { headers: auth(A) });
    const items = safeJson(hist) || [];
    check(hist, {
      'historial: 200': (r) => r.status === 200,
      'historial: contiene los jobs procesados': () => processed.every((id) => items.some((j) => j.id === id)),
      'historial: solo jobs propios': () => items.length > 0 && items.every((j) => j.userId === A.sub),
      'historial: métricas persistidas (bloque, grid, hilos, tiempo)': () => items.filter((j) => j.status === 'COMPLETED')
        .every((j) => j.gpuMetrics && j.gpuMetrics.blockDim && j.gpuMetrics.gridDim && j.gpuMetrics.totalThreads > 0 && j.gpuMetrics.kernelTimeMs > 0),
      'historial: original con URL firmada': () => items.filter((j) => j.originalImageUrl).every((j) => j.originalImageUrl.includes('token=')),
    });
    const foreign = http.get(`${BASE_URL}/processing/jobs/${processed[0]}`, { headers: auth(B) });
    check(foreign, { 'job ajeno consultado por B: 404': (r) => r.status === 404 });
    const histB = safeJson(http.get(`${BASE_URL}/processing/history?limit=50`, { headers: auth(B) })) || [];
    check(histB, { 'historial de B no contiene jobs de A': (h) => !h.some((j) => processed.includes(j.id)) });
  });

  group('6. Aislamiento: A y B envían imágenes distintas a la vez', () => {
    const reqs = [];
    for (let i = 0; i < 4; i++) {
      for (const key of ['A', 'B']) {
        const img = IMAGES[key];
        reqs.push({ key, req: submitRequest(data.users[key], REP_FILTER, img.bytes, img.name, 'image/jpeg') });
      }
    }
    const responses = http.batch(reqs.map((r) => r.req)); // 8 solicitudes simultáneas
    let allOk = true;
    responses.forEach((res, i) => {
      const { key } = reqs[i];
      const job = safeJson(res);
      const d = job && job.processedImageUrl ? download(job.processedImageUrl) : { ok: false };
      const ok = res.status === 200 && job.userId === data.users[key].sub && d.hash === data.reference[key].sha256;
      resultValid.add(ok);
      allOk = allOk && ok;
    });
    check(null, { '8 solicitudes simultáneas: cada usuario recibe su propio resultado': () => allOk });
  });
}

// ---------------------------------------------------------------------------
// Resumen: consola + JSON (sin tokens)
// ---------------------------------------------------------------------------
export function handleSummary(data) {
  if (data.setup_data) {
    const { users, reference } = data.setup_data;
    data.setup_data = {
      users: users ? { A: users.A.sub, B: users.B.sub } : null,
      reference,
      scenario: SCENARIO,
      representative: { filter: REP_FILTER, images: [IMAGES.A.name, IMAGES.B.name], resolution: `${EXPECTED_W}x${EXPECTED_H}` },
    };
  }
  return {
    stdout: textSummary(data, { indent: ' ', enableColors: !__ENV.NO_COLOR }),
    [SUMMARY_PATH]: JSON.stringify(data, null, 2),
  };
}
