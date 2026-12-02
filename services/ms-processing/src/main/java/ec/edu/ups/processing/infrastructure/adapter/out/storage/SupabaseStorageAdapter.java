/**
 * Capa: Infrastructure (Outbound Storage Adapter)
 * Responsabilidad: Cliente reactivo para subida de archivos y generación de
 *   URLs públicas/firmadas en Supabase Storage.
 * Regla de Dependencia: Implementa el puerto de dominio StoragePort mediante
 *   WebClient reactivo hacia la API REST de Supabase Storage. Prohibido
 *   acoplar detalles del protocolo de Supabase en la capa Domain o Application.
 *
 * Buckets y permisos (ver docs/database/migrations/003_processing_history_hardening.sql):
 *   - PRIVADO (upsglam-originals): {userId}/{jobId}.{ext}. Solo service_role escribe;
 *     el dueño solo lee mediante URLs firmadas con expiración (signedUrlTtlSeconds).
 *   - PÚBLICO (upsglam-images): {userId}/processed/{jobId}.png, para compartir en posts.
 *   Las rutas se construyen en el servidor con UUIDs (nunca con datos del cliente),
 *   por lo que un usuario no puede sobrescribir objetos ajenos.
 */
package ec.edu.ups.processing.infrastructure.adapter.out.storage;

import com.fasterxml.jackson.annotation.JsonIgnoreProperties;
import ec.edu.ups.processing.domain.exception.ProcessingException;
import ec.edu.ups.processing.domain.model.ProcessingErrorCode;
import ec.edu.ups.processing.domain.port.out.StoragePort;
import ec.edu.ups.processing.infrastructure.config.ProcessingProperties;
import ec.edu.ups.processing.infrastructure.config.WebClientConfig;
import java.time.Instant;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.http.MediaType;
import org.springframework.stereotype.Component;
import org.springframework.web.reactive.function.client.WebClient;
import reactor.core.publisher.Mono;

@Component
public class SupabaseStorageAdapter implements StoragePort {

    private final WebClient webClient;
    private final ProcessingProperties.Supabase props;

    public SupabaseStorageAdapter(@Qualifier(WebClientConfig.STORAGE) WebClient webClient, ProcessingProperties properties) {
        this.webClient = webClient;
        this.props = properties.supabase();
    }

    @Override
    public String originalPath(String userId, String jobId, String extension) {
        return userId + "/" + jobId + "." + extension;
    }

    @Override
    public Mono<Void> uploadOriginal(String path, byte[] bytes, String contentType) {
        return upload(props.privateBucket(), path, bytes, contentType);
    }

    @Override
    public Mono<String> uploadProcessed(String userId, String jobId, byte[] png) {
        String path = userId + "/processed/" + jobId + ".png";
        return upload(props.publicBucket(), path, png, MediaType.IMAGE_PNG_VALUE)
                .thenReturn(props.storageUrl() + "/object/public/" + props.publicBucket() + "/" + path);
    }

    @Override
    public Mono<Map<String, SignedUrl>> signOriginals(List<String> paths) {
        if (paths.isEmpty()) {
            return Mono.just(Map.of());
        }
        Instant expiresAt = Instant.now().plusSeconds(props.signedUrlTtlSeconds());
        return webClient.post()
                .uri("/object/sign/" + props.privateBucket())
                .contentType(MediaType.APPLICATION_JSON)
                .bodyValue(Map.of("expiresIn", props.signedUrlTtlSeconds(), "paths", paths))
                .retrieve()
                .bodyToFlux(SignedEntry.class)
                .filter(e -> e.error() == null && e.signedURL() != null && e.path() != null)
                .collectMap(SignedEntry::path, e -> new SignedUrl(props.storageUrl() + e.signedURL(), expiresAt))
                .map(m -> (Map<String, SignedUrl>) new HashMap<>(m));
    }

    private Mono<Void> upload(String bucket, String path, byte[] bytes, String contentType) {
        return webClient.post()
                .uri("/object/" + bucket + "/" + path)
                .header("x-upsert", "true")
                .header("cache-control", "max-age=3600")
                .contentType(MediaType.parseMediaType(contentType))
                .bodyValue(bytes)
                .retrieve()
                .toBodilessEntity()
                .then()
                .onErrorMap(e -> new ProcessingException(ProcessingErrorCode.STORAGE_ERROR,
                        "No se pudo guardar la imagen en Supabase Storage (" + bucket + ").", null, null, e));
    }

    @JsonIgnoreProperties(ignoreUnknown = true)
    record SignedEntry(String path, String signedURL, String error) {
    }
}
