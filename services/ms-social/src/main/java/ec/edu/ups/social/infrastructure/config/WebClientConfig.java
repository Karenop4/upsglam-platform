package ec.edu.ups.social.infrastructure.config;

import io.netty.channel.ChannelOption;
import org.springframework.boot.context.properties.EnableConfigurationProperties;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.http.client.reactive.ReactorClientHttpConnector;
import org.springframework.web.reactive.function.client.ClientRequest;
import org.springframework.web.reactive.function.client.ExchangeFilterFunction;
import org.springframework.web.reactive.function.client.WebClient;
import reactor.core.publisher.Mono;
import reactor.netty.http.client.HttpClient;

/**
 * Capa: Infrastructure (Reactive HTTP Client Configuration)
 * Responsabilidad: Configura el WebClient hacia Supabase PostgREST con timeouts
 *   acotados, apikey por defecto e inyección automática del Bearer JWT desde
 *   el Reactor Context para que PostgreSQL aplique RLS en cada operación.
 */
@Configuration
@EnableConfigurationProperties(SupabaseProperties.class)
public class WebClientConfig {

    @Bean
    public WebClient supabaseWebClient(SupabaseProperties properties) {
        HttpClient httpClient = HttpClient.create()
                .option(ChannelOption.CONNECT_TIMEOUT_MILLIS, properties.connectTimeoutMs())
                .responseTimeout(properties.responseTimeout());

        return WebClient.builder()
                .baseUrl(properties.restUrl())
                .clientConnector(new ReactorClientHttpConnector(httpClient))
                .defaultHeader("apikey", properties.anonKey())
                .defaultHeader(HttpHeaders.ACCEPT, MediaType.APPLICATION_JSON_VALUE)
                .defaultHeader(HttpHeaders.CONTENT_TYPE, MediaType.APPLICATION_JSON_VALUE)
                .filter(propagateAuthorizationHeader())
                .build();
    }

    public static ExchangeFilterFunction propagateAuthorizationHeader() {
        return (request, next) -> Mono.deferContextual(ctx -> {
            String authHeader = AuthContextHolder.getAuthorization(ctx);
            if (authHeader == null || authHeader.isBlank()) {
                return next.exchange(request);
            }
            ClientRequest authorizedRequest = ClientRequest.from(request)
                    .header(HttpHeaders.AUTHORIZATION, authHeader)
                    .build();
            return next.exchange(authorizedRequest);
        });
    }
}
