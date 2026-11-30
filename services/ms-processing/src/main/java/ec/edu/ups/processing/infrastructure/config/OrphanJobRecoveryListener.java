/**
 * Capa: Infrastructure (Startup Lifecycle / Fault Recovery Adapter)
 * Responsabilidad: Recuperación de trabajos PROCESSING o QUEUED huérfanos al
 *   arrancar el microservicio ms-processing, marcándolos como FAILED por
 *   reinicio inesperado del contenedor sin inventar métricas GPU.
 * Regla de Dependencia: Escucha el evento ApplicationReadyEvent de Spring Boot
 *   e invoca JobRepositoryPort para sanear estados inconsistentes al arranque.
 *   Un fallo de Supabase solo se registra: no impide que el servicio arranque.
 *   Supuesto: una sola instancia de ms-processing (despliegue con Compose).
 */
package ec.edu.ups.processing.infrastructure.config;

import ec.edu.ups.processing.domain.port.out.JobRepositoryPort;
import java.time.Duration;
import java.time.Instant;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.boot.context.event.ApplicationReadyEvent;
import org.springframework.context.event.EventListener;
import org.springframework.stereotype.Component;

@Component
public class OrphanJobRecoveryListener {

    private static final Logger log = LoggerFactory.getLogger(OrphanJobRecoveryListener.class);

    private final JobRepositoryPort jobRepositoryPort;

    public OrphanJobRecoveryListener(JobRepositoryPort jobRepositoryPort) {
        this.jobRepositoryPort = jobRepositoryPort;
    }

    @EventListener(ApplicationReadyEvent.class)
    public void recoverOrphanProcessingJobsOnStartup() {
        jobRepositoryPort.failOrphans(Instant.now())
                .timeout(Duration.ofSeconds(15))
                .subscribe(
                        count -> log.info("ORPHAN_RECOVERY marked_failed={}", count),
                        error -> log.warn("ORPHAN_RECOVERY_FAILED error={}", error.toString()));
    }
}
