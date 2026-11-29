# UPSGlam Mobile (`mobile-app`)

Cliente Flutter de la plataforma **UPSGlam** con Clean Architecture, identidad visual azul medianoche + dorado champán, autenticación vía Supabase Auth, feed social en tiempo real y subida de fotografías a Supabase Storage.

## Funcionalidades implementadas

- **Autenticación (`features/auth/`):** inicio de sesión, registro con `username` (crea perfil vía trigger SQL) y sesión reactiva sin acoplar `supabase_flutter` a la capa Presentation.
- **Configuración dinámica del servidor (`core/config/`):** cambio en caliente de la URL base del API Gateway (persistida con `SharedPreferences`) y prueba de conectividad contra `/actuator/health`.
- **Feed social + Realtime (`features/feed/`):**
  - Barra superior tipo **Historias** (`Tu historia +` y accesos a perfiles recientes).
  - Flujo de **Nueva publicación** con cámara/galería (`image_picker`), carrusel horizontal deslizable de filtros (alineado con los 6 filtros CUDA) y paso de descripción.
  - Pull-to-refresh, paginación infinita, **like optimista** con rollback, modal de comentarios en vivo, edición de descripción y borrado propio.
  - Suscripción encapsulada a **Supabase Realtime** (`posts`, `likes`, `comments`) con prevención de doble conteo.
- **Búsqueda y Perfil (`features/profile/`):**
  - Pestaña **Buscar** por `@username` con debounce y vista de perfiles públicos.
  - **Mi Perfil:** foto de perfil editable (cámara/galería subida a `upsglam-images/{userId}/avatars/`), edición de `@username`/bio, subida rápida de fotos y grilla de publicaciones de 3 columnas.

## Ejecución en desarrollo

Las claves públicas de Supabase se inyectan mediante `--dart-define` desde el `.env` de la raíz (nunca se incluye `SUPABASE_SERVICE_ROLE_KEY`):

```bash
cd mobile-app
set -a && source ../.env && set +a
flutter run \
  --dart-define=SUPABASE_URL="$SUPABASE_URL" \
  --dart-define=SUPABASE_ANON_KEY="$SUPABASE_ANON_KEY"
```

### URL por defecto del API Gateway
- **Flutter Web:** `http://localhost:8080`
- **Emulador Android:** `http://10.0.2.2:8080`
- **Dispositivo físico:** configurar `http://<IP_HOST>:8080` desde el ícono de ajustes (`⚙️`).

## Pruebas y análisis estático

```bash
cd mobile-app
flutter analyze
flutter test
```
