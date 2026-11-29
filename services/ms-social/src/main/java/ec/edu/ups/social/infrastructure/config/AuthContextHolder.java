package ec.edu.ups.social.infrastructure.config;

import reactor.util.context.Context;
import reactor.util.context.ContextView;

/**
 * Capa: Infrastructure (Reactive Auth Context)
 * Responsabilidad: Propagación no bloqueante del header Authorization a través
 *   del Reactor Context sin contaminar las firmas de la capa Domain.
 */
public final class AuthContextHolder {

    private static final String AUTH_HEADER_KEY = AuthContextHolder.class.getName() + ".AUTHORIZATION";

    private AuthContextHolder() {
    }

    public static Context withAuthorization(Context context, String authorizationHeader) {
        return context.put(AUTH_HEADER_KEY, authorizationHeader);
    }

    public static String getAuthorization(ContextView contextView) {
        return contextView.getOrDefault(AUTH_HEADER_KEY, null);
    }
}
