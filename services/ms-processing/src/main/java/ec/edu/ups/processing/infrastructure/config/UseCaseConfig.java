/**
 * Capa: Infrastructure (Dependency Injection)
 * Responsabilidad: Ensamblar el caso de uso (clase de Application sin
 *   anotaciones de Spring) con los adaptadores de salida.
 * Regla de Dependencia: Spring; es el único lugar que conoce ambas capas.
 */
package ec.edu.ups.processing.infrastructure.config;

import ec.edu.ups.processing.application.usecase.ProcessImageUseCaseImpl;
import ec.edu.ups.processing.domain.port.in.ProcessImageUseCasePort;
import ec.edu.ups.processing.domain.port.out.GpuServiceClientPort;
import ec.edu.ups.processing.domain.port.out.JobRepositoryPort;
import ec.edu.ups.processing.domain.port.out.StoragePort;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

@Configuration
public class UseCaseConfig {

    @Bean
    ProcessImageUseCasePort processImageUseCase(StoragePort storage, GpuServiceClientPort gpu,
                                                JobRepositoryPort repository, ProcessingProperties props) {
        return new ProcessImageUseCaseImpl(storage, gpu, repository, props.gpu().maxFileBytes(), props.gpu().catalogTtl());
    }
}
