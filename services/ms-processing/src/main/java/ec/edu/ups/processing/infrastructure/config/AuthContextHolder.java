/**
 * Capa: Infrastructure (Reactive Context)
 * Responsabilidad: Propagación no bloqueante del header Authorization del
 *   usuario a través del Reactor Context (mismo patrón que ms-social), para que
 *   las LECTURAS a PostgREST se hagan con su JWT y apliquen las políticas RLS.
 * Regla de Dependencia: Solo Reactor.
 */
package ec.edu.ups.processing.infrastructure.config;

import reactor.util.context.Context;
import reactor.util.context.ContextView;

public final class AuthContextHolder {

    private static final String KEY = AuthContextHolder.class.getName() + ".authorization";

    private AuthContextHolder() {
    }

    public static Context withAuthorization(Context context, String authorizationHeader) {
        return context.put(KEY, authorizationHeader);
    }

    public static String getAuthorization(ContextView contextView) {
        return contextView.getOrDefault(KEY, null);
    }
}
