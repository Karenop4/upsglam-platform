// =============================================================================
// Capa: Testing (Concurrency & Load Testing Script)
// Responsabilidad: Prueba de carga k6 de extremo a extremo contra el API
//   Gateway. Envía imágenes reales a POST /processing/jobs para verificar:
//     - que los 6 filtros CUDA responden con métricas GPU reales (smoke),
//     - la cola acotada y el rechazo controlado 429 GPU_QUEUE_FULL con
//       Retry-After ante una ráfaga mayor que la capacidad (burst),
//     - latencias bajo carga sostenida (sustained),
//     - la correspondencia solicitud / usuario / resultado y el aislamiento
//       entre usuarios (GET /processing/jobs/{id}).
// Regla de Dependencia: Ejecutado externamente contra el API Gateway
//   (/api/v1/processing/filters, /jobs y /jobs/{id}). Contrato en
//   docs/architecture/openapi.yaml. Guía en load-tests/README.md.
// =============================================================================

import http from 'k6/http';
import encoding from 'k6/encoding';
import { check, fail, group } from 'k6';
import { Counter, Rate, Trend } from 'k6/metrics';
import { textSummary } from 'https://jslib.k6.io/k6-summary/0.1.0/index.js';

// ---------------------------------------------------------------------------
// Configuración (variables de entorno, -e NOMBRE=valor)
// ---------------------------------------------------------------------------
const BASE_URL = (__ENV.API_BASE_URL || 'http://localhost:8080/api/v1').replace(/\/$/, '');
const SCENARIO = (__ENV.SCENARIO || 'all').toLowerCase(); // smoke | burst | sustained | all
const IMAGE_PATH = __ENV.IMAGE_PATH || './fixtures/sample_1280x720.jpg';
const IMAGE_NAME = IMAGE_PATH.split(/[\\/]/).pop();
const IMAGE_TYPE = IMAGE_NAME.toLowerCase().endsWith('.png') ? 'image/png' : 'image/jpeg';

// Capacidad de ms-gpu-pycuda = permisos + cola (GPU_MAX_CONCURRENT_TASKS + GPU_QUEUE_MAX_SIZE).
const GPU_CAPACITY = parseInt(__ENV.GPU_CAPACITY || '20', 10);
const BURST_VUS = parseInt(__ENV.BURST_VUS || String(GPU_CAPACITY * 2), 10);
const SUSTAINED_RATE = parseInt(__ENV.SUSTAINED_RATE || '4', 10); // jobs/segundo
const SUSTAINED_DURATION = __ENV.SUSTAINED_DURATION || '60s';
const SUMMARY_PATH = __ENV.SUMMARY_PATH || 'results/summary.json';

const FILTER_CODES = ['MEDIA', 'NITIDEZ', 'LAPLACIANO', 'UPS_IDENTITY', 'EXTRA_1', 'EXTRA_2'];
const FILTER = __ENV.FILTER; // si se define, burst/sustained usan solo ese filtro
const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

// La imagen se lee una vez en la etapa init (compartida por todas las VUs).
const IMAGE = open(IMAGE_PATH, 'b');

// ---------------------------------------------------------------------------
// Métricas propias (aparecen en el resumen y en SUMMARY_PATH)
// ---------------------------------------------------------------------------
const jobsCompleted = new Counter('jobs_completed');
const jobsQueueFull = new Counter('jobs_rejected_queue_full'); // 429 GPU_QUEUE_FULL
const jobsQueueTimeout = new Counter('jobs_queue_timeout');    // 503 GPU_QUEUE_TIMEOUT
const jobsUnexpected = new Counter('jobs_unexpected');         // cualquier otra respuesta
const contractOk = new Rate('job_contract_ok');                // 200/429 que cumplen el contrato
const kernelMs = new Trend('gpu_kernel_ms', true);
const queueWaitMs = new Trend('gpu_queue_wait_ms', true);
const transferMs = new Trend('gpu_transfer_ms', true);
const jobTotalMs = new Trend('job_total_ms', true);

// ---------------------------------------------------------------------------
// Escenarios
// ---------------------------------------------------------------------------
const ALL_SCENARIOS = {
  // 1 VU recorre los 6 filtros y verifica el job con GET /jobs/{id}.
  smoke: {
    executor: 'per-vu-iterations',
    exec: 'smoke',
    vus: 1,
    iterations: 1,
    startTime: '0s',
    maxDuration: '2m',
    tags: { phase: 'smoke' },
  },
  // Todas las VUs disparan a la vez una sola solicitud: con BURST_VUS > GPU_CAPACITY
  // una parte debe recibir 429 GPU_QUEUE_FULL (rechazo controlado, sin 5xx).
  burst: {
    executor: 'per-vu-iterations',
    exec: 'burst',
    vus: BURST_VUS,
    iterations: 1,
    startTime: SCENARIO === 'all' ? '1m' : '0s',
    maxDuration: '2m',
    tags: { phase: 'burst' },
  },
  // Tasa constante de llegadas para medir latencias y cuellos de botella.
  sustained: {
    executor: 'constant-arrival-rate',
    exec: 'sustained',
    rate: SUSTAINED_RATE,
    timeUnit: '1s',
    duration: SUSTAINED_DURATION,
    preAllocatedVUs: Math.max(10, SUSTAINED_RATE * 5),
    maxVUs: Math.max(40, SUSTAINED_RATE * 15),
    startTime: SCENARIO === 'all' ? '2m' : '0s',
    tags: { phase: 'sustained' },
  },
};

function selectScenarios() {
  if (SCENARIO === 'all') return ALL_SCENARIOS;
  if (!ALL_SCENARIOS[SCENARIO]) {
    throw new Error(`SCENARIO inválido: ${SCENARIO}. Use smoke | burst | sustained | all`);
  }
  return { [SCENARIO]: ALL_SCENARIOS[SCENARIO] };
}

export const options = {
  scenarios: selectScenarios(),
  // 429 es una respuesta esperada (rechazo controlado), no un fallo HTTP.
  // Se aplica antes de que exista setup(), por eso se fija globalmente.
  thresholds: {
    jobs_unexpected: ['count==0'],
    job_contract_ok: ['rate==1'],
    'checks{phase:smoke}': ['rate==1'],
    'http_req_duration{phase:sustained,status:200}': ['p(95)<15000'],
  },
  summaryTrendStats: ['avg', 'min', 'med', 'p(90)', 'p(95)', 'max', 'count'],
};

http.setResponseCallback(http.expectedStatuses(200, 429));

// ---------------------------------------------------------------------------
// Autenticación
// ---------------------------------------------------------------------------
function jwtSub(token) {
  try {
    const payload = JSON.parse(encoding.b64decode(token.split('.')[1], 'rawurl', 's'));
    return payload.sub;
  } catch (e) {
    fail(`No se pudo leer el claim 'sub' del JWT: ${e}`);
  }
}

function supabaseLogin(email, password) {
  const url = `${__ENV.SUPABASE_URL.replace(/\/$/, '')}/auth/v1/token?grant_type=password`;
  const res = http.post(url, JSON.stringify({ email, password }), {
    headers: { 'Content-Type': 'application/json', apikey: __ENV.SUPABASE_ANON_KEY },
    tags: { name: 'supabase-login' },
  });
  if (res.status !== 200) {
    fail(`Login de Supabase falló para ${email} (HTTP ${res.status}): ${res.body}`);
  }
  return res.json('access_token');
}

/**
 * Obtiene uno o dos usuarios de prueba:
 *  - TOKEN / TOKEN_B: access tokens ya emitidos, o
 *  - TEST_EMAIL + TEST_PASSWORD (y opcional TEST_EMAIL_B + TEST_PASSWORD_B)
 *    con SUPABASE_URL y SUPABASE_ANON_KEY para iniciar sesión en setup().
 * El usuario B solo se usa para comprobar que no puede leer los jobs de A.
 */
function resolveUser(tokenVar, emailVar, passVar) {
  if (__ENV[tokenVar]) return __ENV[tokenVar];
  if (__ENV[emailVar] && __ENV[passVar]) {
    if (!__ENV.SUPABASE_URL || !__ENV.SUPABASE_ANON_KEY) {
      fail('Para iniciar sesión se requieren SUPABASE_URL y SUPABASE_ANON_KEY.');
    }
    return supabaseLogin(__ENV[emailVar], __ENV[passVar]);
  }
  return null;
}

export function setup() {
  const tokenA = resolveUser('TOKEN', 'TEST_EMAIL', 'TEST_PASSWORD');
  if (!tokenA) {
    fail('Defina TOKEN o TEST_EMAIL/TEST_PASSWORD (ver load-tests/README.md).');
  }
  const tokenB = resolveUser('TOKEN_B', 'TEST_EMAIL_B', 'TEST_PASSWORD_B');
  const userA = { token: tokenA, sub: jwtSub(tokenA) };
  const userB = tokenB ? { token: tokenB, sub: jwtSub(tokenB) } : null;

  // El catálogo confirma que el stack responde y fija los filtros disponibles.
  const res = http.get(`${BASE_URL}/processing/filters`, {
    headers: { Authorization: `Bearer ${tokenA}` },
    tags: { name: 'GET /processing/filters' },
  });
  if (res.status !== 200) {
    fail(`GET /processing/filters respondió ${res.status}: ${res.body}`);
  }
  const catalog = res.json();
  const codes = catalog.map((f) => f.code);
  const missing = FILTER_CODES.filter((c) => !codes.includes(c));
  if (missing.length > 0) {
    fail(`Faltan filtros en el catálogo: ${missing.join(', ')}`);
  }
  console.log(`Stack OK. Usuario A=${userA.sub}${userB ? `, B=${userB.sub}` : ''}. Filtros: ${codes.join(', ')}`);
  return { userA, userB, catalog };
}

// ---------------------------------------------------------------------------
// Llamadas y verificación del contrato
// ---------------------------------------------------------------------------
function authHeaders(user) {
  return { Authorization: `Bearer ${user.token}` };
}

function submitJob(user, filterCode, params = {}) {
  const body = { image: http.file(IMAGE, IMAGE_NAME, IMAGE_TYPE), filterCode };
  if (params.kernelSize !== undefined) body.kernelSize = String(params.kernelSize);
  if (params.intensity !== undefined) body.intensity = String(params.intensity);
  return http.post(`${BASE_URL}/processing/jobs`, body, {
    headers: authHeaders(user),
    timeout: '90s',
    tags: { name: 'POST /processing/jobs', filter: filterCode },
  });
}

function safeJson(res) {
  try {
    return res.json();
  } catch (e) {
    return null;
  }
}

/** Clasifica la respuesta, registra métricas y devuelve el job si fue 200. */
function evaluateJob(res, user, filterCode) {
  const body = safeJson(res);

  if (res.status === 200) {
    const m = body && body.gpuMetrics;
    const ok = check(res, {
      '200: status COMPLETED': () => body.status === 'COMPLETED',
      '200: id es UUID': () => UUID_RE.test(body.id),
      '200: userId = sub del JWT': () => body.userId === user.sub,
      '200: filterCode = solicitado': () => body.filterCode === filterCode,
      '200: processedImageUrl presente': () => typeof body.processedImageUrl === 'string' && body.processedImageUrl.length > 0,
      '200: métricas GPU reales': () => m && m.kernelTimeMs > 0 && m.imageWidth > 0 && m.imageHeight > 0,
      '200: totalThreads = grid·block': () => m && m.totalThreads ===
        m.gridDim.x * m.gridDim.y * m.gridDim.z * m.blockDim.x * m.blockDim.y * m.blockDim.z,
    });
    contractOk.add(ok);
    jobsCompleted.add(1, { filter: filterCode });
    if (m) {
      kernelMs.add(m.kernelTimeMs, { filter: filterCode });
      if (m.queueWaitMs !== undefined && m.queueWaitMs !== null) queueWaitMs.add(m.queueWaitMs);
      if (m.transferTimeMs !== undefined && m.transferTimeMs !== null) transferMs.add(m.transferTimeMs);
    }
    if (body && body.totalTimeMs) jobTotalMs.add(body.totalTimeMs, { filter: filterCode });
    return body;
  }

  if (res.status === 429) {
    const ok = check(res, {
      '429: errorCode GPU_QUEUE_FULL': () => body && body.errorCode === 'GPU_QUEUE_FULL',
      '429: header Retry-After': () => !!res.headers['Retry-After'],
      '429: sin métricas inventadas': () => body && body.metricsAvailable === false,
    });
    contractOk.add(ok);
    jobsQueueFull.add(1);
    return null;
  }

  if (res.status === 503 && body && body.errorCode === 'GPU_QUEUE_TIMEOUT') {
    // Esperó en cola más de GPU_TASK_TIMEOUT_SECONDS: comportamiento documentado,
    // pero indica que la cola es demasiado larga para la carga aplicada.
    jobsQueueTimeout.add(1);
    return null;
  }

  jobsUnexpected.add(1, { status: String(res.status) });
  console.error(`Respuesta inesperada ${res.status} (${filterCode}): ${String(res.body).slice(0, 300)}`);
  return null;
}

/** GET /jobs/{id}: el dueño ve el mismo job; otro usuario recibe 404. */
function verifyJob(job, owner, stranger) {
  const res = http.get(`${BASE_URL}/processing/jobs/${job.id}`, {
    headers: authHeaders(owner),
    tags: { name: 'GET /processing/jobs/{id}' },
  });
  const fetched = safeJson(res);
  check(res, {
    'GET job: 200': (r) => r.status === 200,
    'GET job: mismo id/usuario/filtro': () => fetched && fetched.id === job.id &&
      fetched.userId === owner.sub && fetched.filterCode === job.filterCode,
    'GET job: misma imagen procesada': () => fetched && fetched.processedImageUrl === job.processedImageUrl,
    'GET job: originalImageUrl firmada': () => fetched && typeof fetched.originalImageUrl === 'string',
  });

  if (stranger) {
    const foreign = http.get(`${BASE_URL}/processing/jobs/${job.id}`, {
      headers: authHeaders(stranger),
      tags: { name: 'GET /processing/jobs/{id} (ajeno)' },
    });
    check(foreign, { 'GET job ajeno: 404 JOB_NOT_FOUND': (r) => r.status === 404 });
  }
}

function pickFilter() {
  if (FILTER) return FILTER;
  return FILTER_CODES[(__VU + __ITER) % FILTER_CODES.length];
}

// ---------------------------------------------------------------------------
// Funciones de cada escenario
// ---------------------------------------------------------------------------
export function smoke(data) {
  const { userA, userB } = data;

  group('6 filtros con parámetros por defecto', () => {
    for (const code of FILTER_CODES) {
      const job = evaluateJob(submitJob(userA, code), userA, code);
      check(job, { [`${code}: procesado`]: (j) => j !== null });
      if (job) verifyJob(job, userA, userB);
    }
  });

  group('parámetros explícitos', () => {
    const job = evaluateJob(submitJob(userA, 'MEDIA', { kernelSize: 9 }), userA, 'MEDIA');
    check(job, { 'MEDIA kernelSize=9 se respeta': (j) => j && j.parameters.kernelSize === 9 });
  });

  group('validación barata (400, sin ocupar la GPU)', () => {
    const bad = submitJob(userA, 'MEDIA', { kernelSize: 4 });
    const badBody = safeJson(bad);
    check(bad, {
      'kernelSize par: 400 INVALID_PARAMETERS': (r) => r.status === 400 && badBody && badBody.errorCode === 'INVALID_PARAMETERS',
    });
    const unknown = submitJob(userA, 'NO_EXISTE');
    const unknownBody = safeJson(unknown);
    check(unknown, {
      'filtro desconocido: 400 UNKNOWN_FILTER': (r) => r.status === 400 && unknownBody && unknownBody.errorCode === 'UNKNOWN_FILTER',
    });
  });

  group('autenticación', () => {
    const res = http.get(`${BASE_URL}/processing/filters`, { tags: { name: 'sin token' } });
    check(res, { 'sin token: 401': (r) => r.status === 401 });
  });
}

export function burst(data) {
  const code = pickFilter();
  evaluateJob(submitJob(data.userA, code), data.userA, code);
}

export function sustained(data) {
  const code = pickFilter();
  evaluateJob(submitJob(data.userA, code), data.userA, code);
}

// ---------------------------------------------------------------------------
// Resumen: consola + JSON para docs/evidence
// ---------------------------------------------------------------------------
export function handleSummary(data) {
  // setup_data incluye los access tokens: nunca deben llegar al JSON de evidencias.
  if (data.setup_data) {
    const { userA, userB } = data.setup_data;
    data.setup_data = {
      userA: userA ? { sub: userA.sub } : null,
      userB: userB ? { sub: userB.sub } : null,
      filters: (data.setup_data.catalog || []).map((f) => f.code),
    };
  }
  return {
    stdout: textSummary(data, { indent: ' ', enableColors: !__ENV.NO_COLOR }),
    [SUMMARY_PATH]: JSON.stringify(data, null, 2),
  };
}
