/**
 * Capa: Infrastructure (Configuration)
 * Responsabilidad: Límites del parser multipart reactivo: máximo de partes,
 *   tamaño en memoria y tamaño máximo por archivo (GPU_MAX_FILE_SIZE_MB). Un
 *   archivo mayor se corta durante la lectura (DataBufferLimitException -> 413)
 *   sin cargarlo completo en memoria.
 * Regla de Dependencia: Spring WebFlux.
 */
package ec.edu.ups.processing.infrastructure.config;

import org.springframework.context.annotation.Configuration;
import org.springframework.http.codec.ServerCodecConfigurer;
import org.springframework.http.codec.multipart.DefaultPartHttpMessageReader;
import org.springframework.http.codec.multipart.MultipartHttpMessageReader;
import org.springframework.web.reactive.config.WebFluxConfigurer;

@Configuration
public class MultipartConfig implements WebFluxConfigurer {

    private final ProcessingProperties properties;

    public MultipartConfig(ProcessingProperties properties) {
        this.properties = properties;
    }

    @Override
    public void configureHttpMessageCodecs(ServerCodecConfigurer configurer) {
        DefaultPartHttpMessageReader partReader = new DefaultPartHttpMessageReader();
        partReader.setMaxParts(8);
        partReader.setMaxInMemorySize(256 * 1024);                       // > 256 KB va a disco temporal
        partReader.setMaxDiskUsagePerPart(properties.gpu().maxFileBytes()); // límite duro por archivo
        configurer.defaultCodecs().multipartReader(new MultipartHttpMessageReader(partReader));
    }
}
