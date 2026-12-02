/**
 * Capa: Infrastructure (Configuration)
 * Responsabilidad: Clientes WebClient reactivos (Reactor Netty, no bloqueantes)
 *   con timeouts acotados:
 *   - gpuWebClient: http://ms-gpu-pycuda:8000 (nombre de servicio de Docker
 *     Compose, nunca localhost).
 *   - supabaseServiceWebClient: PostgREST con service_role (escrituras).
 *   - supabaseUserWebClient: PostgREST con el JWT del usuario (lecturas con RLS).
 *   - storageWebClient: Supabase Storage con service_role.
 * Regla de Dependencia: Spring WebFlux / Reactor Netty.
 */
package ec.edu.ups.processing.infrastructure.config;

import io.netty.channel.ChannelOption;
import org.springframework.boot.context.properties.EnableConfigurationProperties;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.http.client.reactive.ReactorClientHttpConnector;
import org.springframework.web.reactive.function.client.ClientRequest;
import org.springframework.web.reactive.function.client.ExchangeFilterFunction;
import org.springframework.web.reactive.function.client.ExchangeStrategies;
import org.springframework.web.reactive.function.client.WebClient;
import reactor.core.publisher.Mono;
import reactor.netty.http.client.HttpClient;

@Configuration
@EnableConfigurationProperties(ProcessingProperties.class)
public class WebClientConfig {

    public static final String GPU = "gpuWebClient";
    public static final String SUPABASE_SERVICE = "supabaseServiceWebClient";
    public static final String SUPABASE_USER = "supabaseUserWebClient";
    public static final String STORAGE = "storageWebClient";

    private static final int MAX_IN_MEMORY = 32 * 1024 * 1024; // resultados PNG de hasta 4096x4096

    private static HttpClient httpClient(int connectTimeoutMs, java.time.Duration responseTimeout) {
        return HttpClient.create()
                .option(ChannelOption.CONNECT_TIMEOUT_MILLIS, connectTimeoutMs)
                .responseTimeout(responseTimeout);
    }

    private static ExchangeStrategies strategies() {
        return ExchangeStrategies.builder()
                .codecs(c -> c.defaultCodecs().maxInMemorySize(MAX_IN_MEMORY))
                .build();
    }

    @Bean(GPU)
    public WebClient gpuWebClient(ProcessingProperties props) {
        ProcessingProperties.Gpu gpu = props.gpu();
        return WebClient.builder()
                .baseUrl(gpu.baseUrl())
                .clientConnector(new ReactorClientHttpConnector(httpClient(gpu.connectTimeoutMs(), gpu.responseTimeout())))
                .exchangeStrategies(strategies())
                .build();
    }

    @Bean(SUPABASE_SERVICE)
    public WebClient supabaseServiceWebClient(ProcessingProperties props) {
        ProcessingProperties.Supabase s = props.supabase();
        return WebClient.builder()
                .baseUrl(s.restUrl())
                .clientConnector(new ReactorClientHttpConnector(httpClient(s.connectTimeoutMs(), s.responseTimeout())))
                .defaultHeader("apikey", s.serviceRoleKey())
                .defaultHeader(HttpHeaders.AUTHORIZATION, "Bearer " + s.serviceRoleKey())
                .defaultHeader(HttpHeaders.ACCEPT, MediaType.APPLICATION_JSON_VALUE)
                .defaultHeader(HttpHeaders.CONTENT_TYPE, MediaType.APPLICATION_JSON_VALUE)
                .build();
    }

    @Bean(SUPABASE_USER)
    public WebClient supabaseUserWebClient(ProcessingProperties props) {
        ProcessingProperties.Supabase s = props.supabase();
        return WebClient.builder()
                .baseUrl(s.restUrl())
                .clientConnector(new ReactorClientHttpConnector(httpClient(s.connectTimeoutMs(), s.responseTimeout())))
                .defaultHeader("apikey", s.anonKey())
                .defaultHeader(HttpHeaders.ACCEPT, MediaType.APPLICATION_JSON_VALUE)
                .filter(propagateAuthorizationHeader())
                .build();
    }

    @Bean(STORAGE)
    public WebClient storageWebClient(ProcessingProperties props) {
        ProcessingProperties.Supabase s = props.supabase();
        return WebClient.builder()
                .baseUrl(s.storageUrl())
                .clientConnector(new ReactorClientHttpConnector(httpClient(s.connectTimeoutMs(), s.responseTimeout())))
                .exchangeStrategies(strategies())
                .defaultHeader("apikey", s.serviceRoleKey())
                .defaultHeader(HttpHeaders.AUTHORIZATION, "Bearer " + s.serviceRoleKey())
                .build();
    }

    /** Inyecta el Authorization del usuario (Reactor Context) en cada request. */
    public static ExchangeFilterFunction propagateAuthorizationHeader() {
        return (request, next) -> Mono.deferContextual(ctx -> {
            String auth = AuthContextHolder.getAuthorization(ctx);
            if (auth == null || auth.isBlank()) {
                return next.exchange(request);
            }
            return next.exchange(ClientRequest.from(request).header(HttpHeaders.AUTHORIZATION, auth).build());
        });
    }
}
