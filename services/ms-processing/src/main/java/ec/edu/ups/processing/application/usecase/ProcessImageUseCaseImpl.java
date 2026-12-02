/**
 * Capa: Application (Use Case Implementation)
 * Responsabilidad: Orquestador reactivo no bloqueante: sube imagen original,
 *   invoca GPU, guarda resultado en Storage, persiste métricas/historial y
 *   maneja fallos sin inventar métricas.
 * Regla de Dependencia: Implementa ProcessImageUseCasePort y coordina los
 *   puertos de salida StoragePort, GpuServiceClientPort y JobRepositoryPort.
 *   Prohibido importar controladores HTTP, clientes WebClient concretos o
 *   repositorios de la capa Infrastructure.
 *
 * Flujo de process() (sin bloquear hilos del event loop):
 *   1. Validación sin efectos: tamaño, magic bytes, filtro y parámetros contra
 *      el catálogo GPU (en caché). Error -> 400 sin crear solicitud.
 *   2. INSERT processing_requests (QUEUED) con los parámetros enviados.
 *   3. Mono.zip en paralelo:
 *        a) subir original al bucket privado
 *        b) marcar PROCESSING y llamar a ms-gpu-pycuda (X-Request-Id = jobId)
 *   4. Descargar el PNG resultante, subirlo al bucket público.
 *   5. Guardar gpu_metrics + marcar COMPLETED (parámetros efectivos).
 *   6. Liberar el resultado temporal en la GPU (best effort, sin esperar).
 *   Cualquier error desde 2 -> FAILED con error_code; se responde con jobId.
 */
package ec.edu.ups.processing.application.usecase;

import ec.edu.ups.processing.domain.exception.ProcessingException;
import ec.edu.ups.processing.domain.model.FilterDescriptor;
import ec.edu.ups.processing.domain.model.FilterParameters;
import ec.edu.ups.processing.domain.model.FilterType;
import ec.edu.ups.processing.domain.model.ImageFormat;
import ec.edu.ups.processing.domain.model.ImageUpload;
import ec.edu.ups.processing.domain.model.ProcessingErrorCode;
import ec.edu.ups.processing.domain.model.ProcessingJob;
import ec.edu.ups.processing.domain.model.ProcessingStatus;
import ec.edu.ups.processing.domain.port.in.ProcessImageUseCasePort;
import ec.edu.ups.processing.domain.port.out.GpuServiceClientPort;
import ec.edu.ups.processing.domain.port.out.GpuServiceClientPort.GpuResult;
import ec.edu.ups.processing.domain.port.out.JobRepositoryPort;
import ec.edu.ups.processing.domain.port.out.StoragePort;
import java.time.Duration;
import java.time.Instant;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.atomic.AtomicBoolean;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import reactor.core.publisher.Flux;
import reactor.core.publisher.Mono;

public class ProcessImageUseCaseImpl implements ProcessImageUseCasePort {

    private static final Logger log = LoggerFactory.getLogger(ProcessImageUseCaseImpl.class);

    private final StoragePort storagePort;
    private final GpuServiceClientPort gpuServiceClientPort;
    private final JobRepositoryPort jobRepositoryPort;
    private final long maxFileBytes;
    private final Mono<List<FilterDescriptor>> catalog;

    public ProcessImageUseCaseImpl(
            StoragePort storagePort,
            GpuServiceClientPort gpuServiceClientPort,
            JobRepositoryPort jobRepositoryPort,
            long maxFileBytes,
            Duration catalogTtl
    ) {
        this.storagePort = storagePort;
        this.gpuServiceClientPort = gpuServiceClientPort;
        this.jobRepositoryPort = jobRepositoryPort;
        this.maxFileBytes = maxFileBytes;
        // Caché del catálogo: se reutiliza durante catalogTtl; los errores no se cachean.
        this.catalog = gpuServiceClientPort.listFilters()
                .cache(value -> catalogTtl, error -> Duration.ZERO, () -> Duration.ZERO);
    }

    // ------------------------------------------------------------- process
    @Override
    public Mono<ProcessingJob> process(UUID userId, byte[] imageBytes, String filterCode, FilterParameters parameters) {
        long start = System.nanoTime();
        return Mono.defer(() -> {
            if (imageBytes.length > maxFileBytes) {
                return Mono.error(new ProcessingException(ProcessingErrorCode.IMAGE_TOO_LARGE_BYTES,
                        "El archivo supera el máximo permitido de " + (maxFileBytes / (1024 * 1024)) + " MB."));
            }
            ImageFormat format = ImageFormat.detect(imageBytes).orElse(null);
            if (format == null) {
                return Mono.error(new ProcessingException(ProcessingErrorCode.INVALID_IMAGE,
                        "El contenido no es una imagen JPEG, PNG o WEBP válida."));
            }
            FilterType type;
            try {
                type = FilterType.valueOf(filterCode);
            } catch (IllegalArgumentException | NullPointerException ex) {
                return Mono.error(new ProcessingException(ProcessingErrorCode.UNKNOWN_FILTER,
                        "Filtro desconocido: " + filterCode + "."));
            }
            return catalog
                    .doOnNext(cat -> FilterParameterValidator.validate(cat, filterCode, parameters))
                    .then(Mono.defer(() -> run(userId, new ImageUpload(imageBytes, format), type, parameters, start)));
        });
    }

    private Mono<ProcessingJob> run(UUID userId, ImageUpload image, FilterType type, FilterParameters parameters, long start) {
        UUID jobId = UUID.randomUUID();
        String path = storagePort.originalPath(userId.toString(), jobId.toString(), image.format().extension());
        ProcessingJob job = ProcessingJob.newJob(jobId, userId, type, parameters.provided(), path);
        AtomicBoolean created = new AtomicBoolean(false);
        long[] marks = new long[4];

        Mono<Boolean> uploadOriginal = storagePort.uploadOriginal(path, image.bytes(), image.format().mimeType())
                .thenReturn(Boolean.TRUE);
        Mono<GpuResult> gpuCall = jobRepositoryPort.markProcessing(jobId)
                .then(gpuServiceClientPort.process(jobId, userId, image, type.name(), parameters));

        log.info("JOB_SUBMITTED job_id={} user_id={} filter={} bytes={} format={}",
                jobId, userId, type, image.bytes().length, image.format());

        return jobRepositoryPort.create(job)
                .doOnSuccess(v -> {
                    created.set(true);
                    marks[0] = System.nanoTime();
                })
                .then(Mono.zip(uploadOriginal, gpuCall))
                .doOnNext(t -> marks[1] = System.nanoTime())
                .flatMap(tuple -> {
                    GpuResult result = tuple.getT2();
                    return gpuServiceClientPort.downloadResult(jobId)
                            .flatMap(png -> storagePort.uploadProcessed(userId.toString(), jobId.toString(), png))
                            .doOnNext(url -> marks[2] = System.nanoTime())
                            .flatMap(url -> {
                                Instant now = Instant.now();
                                return jobRepositoryPort.saveMetrics(jobId, result.metrics())
                                        .then(jobRepositoryPort.markCompleted(jobId, result.effectiveParameters(), url, now))
                                        .thenReturn(job.completed(result.effectiveParameters(), url, result.metrics(), now));
                            });
                })
                .doOnNext(done -> {
                    marks[3] = System.nanoTime();
                    gpuServiceClientPort.deleteResult(jobId).onErrorResume(e -> Mono.empty()).subscribe();
                })
                .flatMap(this::signOne)
                .map(done -> {
                    double totalMs = (System.nanoTime() - start) / 1e6;
                    log.info("JOB_COMPLETED job_id={} user_id={} filter={} total_ms={} insert_ms={} upload+gpu_ms={} "
                                    + "result_ms={} persist_ms={} gpu_kernel_ms={} gpu_queue_ms={} grid={} block={} threads={}",
                            jobId, userId, type, ms(totalMs), ms(marks[0] - start), ms(marks[1] - marks[0]),
                            ms(marks[2] - marks[1]), ms(marks[3] - marks[2]), done.gpuMetrics().kernelTimeMs(),
                            done.gpuMetrics().queueWaitMs(), done.gpuMetrics().gridDim().toDbString(),
                            done.gpuMetrics().blockDim().toDbString(), done.gpuMetrics().totalThreads());
                    return done.withTotalTimeMs(totalMs);
                })
                .onErrorResume(error -> fail(jobId, userId, type, created.get(), error, start));
    }

    private Mono<ProcessingJob> fail(UUID jobId, UUID userId, FilterType type, boolean created, Throwable error, long start) {
        ProcessingException pe = error instanceof ProcessingException p
                ? p
                : new ProcessingException(ProcessingErrorCode.GPU_PROCESSING_FAILED, "Error interno al procesar la imagen.",
                        null, null, error);
        log.warn("JOB_FAILED job_id={} user_id={} filter={} error_code={} total_ms={} message={}",
                jobId, userId, type, pe.code(), ms((System.nanoTime() - start) / 1e6), pe.getMessage(), pe.getCause());
        if (!created) {
            // No llegó a existir la fila: no hay job que reportar.
            return Mono.error(pe);
        }
        Mono<Void> saveMetrics = pe.metrics() != null
                ? jobRepositoryPort.saveMetrics(jobId, pe.metrics()).onErrorResume(e -> Mono.empty())
                : Mono.empty();
        return jobRepositoryPort.markFailed(jobId, pe.code(), pe.getMessage(), Instant.now())
                .onErrorResume(e -> {
                    log.error("JOB_FAIL_NOT_PERSISTED job_id={} error={}", jobId, e.toString());
                    return Mono.empty();
                })
                .then(saveMetrics)
                .then(Mono.error(pe.withJobId(jobId)));
    }

    // ---------------------------------------------------------- consultas
    @Override
    public Mono<ProcessingJob> getJob(UUID userId, UUID jobId) {
        return jobRepositoryPort.findForUser(userId, jobId)
                .switchIfEmpty(Mono.error(new ProcessingException(ProcessingErrorCode.JOB_NOT_FOUND,
                        "La solicitud no existe o no pertenece al usuario.")))
                .flatMap(this::signOne);
    }

    @Override
    public Flux<ProcessingJob> history(UUID userId, int limit, int offset, ProcessingStatus status) {
        return jobRepositoryPort.history(userId, limit, offset, status)
                .collectList()
                .flatMapMany(jobs -> {
                    if (jobs.isEmpty()) {
                        return Flux.empty();
                    }
                    List<String> paths = jobs.stream().map(ProcessingJob::originalImagePath).toList();
                    return storagePort.signOriginals(paths)
                            .onErrorResume(e -> {
                                log.warn("SIGN_FAILED count={} error={}", paths.size(), e.toString());
                                return Mono.just(java.util.Map.of());
                            })
                            .flatMapMany(signed -> Flux.fromIterable(jobs).map(j -> {
                                StoragePort.SignedUrl s = signed.get(j.originalImagePath());
                                return s == null ? j : j.withSignedOriginal(s.url(), s.expiresAt());
                            }));
                });
    }

    @Override
    public Mono<List<FilterDescriptor>> listFilters() {
        return catalog;
    }

    private Mono<ProcessingJob> signOne(ProcessingJob job) {
        return storagePort.signOriginals(List.of(job.originalImagePath()))
                .map(signed -> {
                    StoragePort.SignedUrl s = signed.get(job.originalImagePath());
                    return s == null ? job : job.withSignedOriginal(s.url(), s.expiresAt());
                })
                .onErrorResume(e -> {
                    log.warn("SIGN_FAILED job_id={} error={}", job.id(), e.toString());
                    return Mono.just(job);
                });
    }

    private static String ms(double millis) {
        return String.format(java.util.Locale.ROOT, "%.1f", millis);
    }

    private static String ms(long nanos) {
        return ms(nanos / 1e6);
    }
}
