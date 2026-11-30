/**
 * Capa: Infrastructure (Outbound HTTP Adapter)
 * Responsabilidad: Cliente WebClient reactivo hacia http://ms-gpu-pycuda:8000
 *   con manejo de timeouts y propagación de request_id.
 * Regla de Dependencia: Implementa el puerto de salida GpuServiceClientPort
 *   utilizando Spring WebClient reactivo. Tiene prohibido usar localhost para
 *   referenciar al contenedor GPU o simular métricas cuando el servicio falla.
 *
 * Traducción de errores:
 *   - Respuesta de error de la GPU -> su errorCode (GPU_QUEUE_FULL, INVALID_PARAMETERS, ...)
 *     con sus métricas solo si las reportó.
 *   - Timeout de respuesta -> GPU_TIMEOUT.
 *   - Conexión rechazada / DNS -> GPU_UNAVAILABLE.
 */
package ec.edu.ups.processing.infrastructure.adapter.out.gpu;

import ec.edu.ups.processing.domain.exception.ProcessingException;
import ec.edu.ups.processing.domain.model.FilterDescriptor;
import ec.edu.ups.processing.domain.model.FilterParameters;
import ec.edu.ups.processing.domain.model.ImageUpload;
import ec.edu.ups.processing.domain.model.ProcessingErrorCode;
import ec.edu.ups.processing.domain.port.out.GpuServiceClientPort;
import ec.edu.ups.processing.infrastructure.config.ProcessingProperties;
import ec.edu.ups.processing.infrastructure.config.WebClientConfig;
import java.time.Duration;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.TimeoutException;
import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.core.io.ByteArrayResource;
import org.springframework.http.HttpStatusCode;
import org.springframework.http.MediaType;
import org.springframework.http.client.MultipartBodyBuilder;
import org.springframework.stereotype.Component;
import org.springframework.web.reactive.function.BodyInserters;
import org.springframework.web.reactive.function.client.ClientResponse;
import org.springframework.web.reactive.function.client.WebClient;
import org.springframework.web.reactive.function.client.WebClientRequestException;
import reactor.core.publisher.Mono;

@Component
public class PyCudaWebClientAdapter implements GpuServiceClientPort {

    private final WebClient webClient;
    private final Duration hardTimeout;

    public PyCudaWebClientAdapter(@Qualifier(WebClientConfig.GPU) WebClient webClient, ProcessingProperties props) {
        this.webClient = webClient;
        this.hardTimeout = props.gpu().responseTimeout().plusSeconds(5);
    }

    @Override
    public Mono<GpuResult> process(UUID jobId, UUID userId, ImageUpload image, String filterCode, FilterParameters parameters) {
        MultipartBodyBuilder body = new MultipartBodyBuilder();
        body.part("image", new ByteArrayResource(image.bytes()) {
            @Override
            public String getFilename() {
                return "image." + image.format().extension();
            }
        }).contentType(MediaType.parseMediaType(image.format().mimeType()));
        body.part("filterCode", filterCode);
        if (parameters.kernelSize() != null) {
            body.part(FilterParameters.KERNEL_SIZE, String.valueOf(parameters.kernelSize()));
        }
        if (parameters.intensity() != null) {
            body.part(FilterParameters.INTENSITY, String.valueOf(parameters.intensity()));
        }

        return webClient.post()
                .uri("/internal/gpu/process")
                .header("X-Request-Id", jobId.toString())
                .header("X-User-Id", userId.toString())
                .contentType(MediaType.MULTIPART_FORM_DATA)
                .body(BodyInserters.fromMultipartData(body.build()))
                .retrieve()
                .onStatus(HttpStatusCode::isError, PyCudaWebClientAdapter::toProcessingException)
                .bodyToMono(GpuDtos.ProcessResponse.class)
                .timeout(hardTimeout)
                .map(r -> new GpuResult(r.parameters(), r.gpuMetrics().toDomain(), r.result().width(), r.result().height()))
                .onErrorMap(e -> !(e instanceof ProcessingException), PyCudaWebClientAdapter::transportError);
    }

    @Override
    public Mono<byte[]> downloadResult(UUID jobId) {
        return webClient.get()
                .uri("/internal/gpu/results/{id}", jobId)
                .accept(MediaType.IMAGE_PNG)
                .retrieve()
                .onStatus(HttpStatusCode::isError, PyCudaWebClientAdapter::toProcessingException)
                .bodyToMono(byte[].class)
                .timeout(hardTimeout)
                .onErrorMap(e -> !(e instanceof ProcessingException), PyCudaWebClientAdapter::transportError);
    }

    @Override
    public Mono<Void> deleteResult(UUID jobId) {
        return webClient.delete()
                .uri("/internal/gpu/results/{id}", jobId)
                .retrieve()
                .toBodilessEntity()
                .then();
    }

    @Override
    public Mono<List<FilterDescriptor>> listFilters() {
        return webClient.get()
                .uri("/internal/gpu/filters")
                .retrieve()
                .bodyToFlux(GpuDtos.FilterDto.class)
                .map(GpuDtos.FilterDto::toDomain)
                .collectList()
                .timeout(hardTimeout)
                .onErrorMap(e -> new ProcessingException(ProcessingErrorCode.GPU_UNAVAILABLE,
                        "El servicio GPU no está disponible para consultar el catálogo de filtros.", null, null, e));
    }

    private static Mono<? extends Throwable> toProcessingException(ClientResponse response) {
        return response.bodyToMono(GpuDtos.ErrorResponse.class)
                .map(err -> new ProcessingException(
                        ProcessingErrorCode.fromGpu(err.errorCode()),
                        err.message() != null ? err.message() : "Error del servicio GPU.",
                        null,
                        Boolean.TRUE.equals(err.metricsAvailable()) && err.gpuMetrics() != null
                                ? err.gpuMetrics().toDomain() : null,
                        null))
                .onErrorResume(e -> Mono.just(new ProcessingException(ProcessingErrorCode.GPU_PROCESSING_FAILED,
                        "El servicio GPU respondió " + response.statusCode().value() + " sin un cuerpo válido.")))
                .defaultIfEmpty(new ProcessingException(ProcessingErrorCode.GPU_PROCESSING_FAILED,
                        "El servicio GPU respondió " + response.statusCode().value() + "."))
                .cast(Throwable.class);
    }

    private static Throwable transportError(Throwable e) {
        if (hasCause(e, TimeoutException.class) || hasCauseNamed(e, "ReadTimeoutException")) {
            return new ProcessingException(ProcessingErrorCode.GPU_TIMEOUT,
                    "El servicio GPU no respondió a tiempo.", null, null, e);
        }
        if (e instanceof WebClientRequestException) {
            return new ProcessingException(ProcessingErrorCode.GPU_UNAVAILABLE,
                    "No se pudo conectar con el servicio GPU.", null, null, e);
        }
        return new ProcessingException(ProcessingErrorCode.GPU_PROCESSING_FAILED,
                "Respuesta inválida del servicio GPU.", null, null, e);
    }

    private static boolean hasCause(Throwable e, Class<? extends Throwable> type) {
        for (Throwable t = e; t != null; t = t.getCause()) {
            if (type.isInstance(t)) {
                return true;
            }
        }
        return false;
    }

    private static boolean hasCauseNamed(Throwable e, String simpleName) {
        for (Throwable t = e; t != null; t = t.getCause()) {
            if (t.getClass().getSimpleName().equals(simpleName)) {
                return true;
            }
        }
        return false;
    }
}
