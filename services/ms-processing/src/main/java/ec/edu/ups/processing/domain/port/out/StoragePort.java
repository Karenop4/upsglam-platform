/**
 * Capa: Domain (Outbound Port)
 * Responsabilidad: Almacenamiento de imágenes en Supabase Storage:
 *   - originales en el bucket PRIVADO (solo URLs firmadas temporales),
 *   - resultados en el bucket PÚBLICO (se comparten en publicaciones).
 * Regla de Dependencia: Solo tipos del dominio y Reactor.
 */
package ec.edu.ups.processing.domain.port.out;

import java.time.Instant;
import java.util.List;
import java.util.Map;
import reactor.core.publisher.Mono;

public interface StoragePort {

    /** Ruta determinista del original: {userId}/{jobId}.{ext}. */
    String originalPath(String userId, String jobId, String extension);

    Mono<Void> uploadOriginal(String path, byte[] bytes, String contentType);

    /** Sube el resultado PNG a {userId}/processed/{jobId}.png y devuelve su URL pública. */
    Mono<String> uploadProcessed(String userId, String jobId, byte[] png);

    /** URLs firmadas (en lote) para rutas del bucket privado. Rutas inexistentes se omiten. */
    Mono<Map<String, SignedUrl>> signOriginals(List<String> paths);

    record SignedUrl(String url, Instant expiresAt) {
    }
}
