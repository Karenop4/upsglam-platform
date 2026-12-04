# UPSGlam Mobile (`mobile-app`)

Cliente Flutter de la plataforma **UPSGlam** con Clean Architecture, identidad visual azul medianoche + dorado champán, autenticación vía Supabase Auth, feed social en tiempo real y subida de fotografías a Supabase Storage.

## Funcionalidades implementadas

- **Autenticación (`features/auth/`):** inicio de sesión, registro con `username` (crea perfil vía trigger SQL) y sesión reactiva sin acoplar `supabase_flutter` a la capa Presentation.
- **Configuración dinámica del servidor (`core/config/`):** cambio en caliente de la URL base del API Gateway (persistida con `SharedPreferences`) y prueba de conectividad contra `/actuator/health`.
- **Feed social + Realtime (`features/feed/`):**
  - Barra superior de **Historias de 24 h** (propias y de los usuarios que sigo) con visor a pantalla completa (`story_viewer_page.dart`): barras de progreso, avance automático cada 5 s, navegación táctil, pausa al mantener presionado y borrado para el autor.
  - Flujo de **Nueva publicación** (`create_post_page.dart`): cámara delantera/trasera o galería, carrusel de los 6 filtros CUDA con controles generados desde `GET /processing/filters`, **procesamiento en GPU** vía `POST /processing/jobs` y publicación como post permanente o como historia de 24 h.
  - **Vista previa en vivo** de los filtros con el shader GLSL `shaders/live_filters.frag` (Impeller), con respaldo por `ColorFilter`/`ImageFilter` en Web y en tests. La imagen final siempre la procesa la GPU del servidor.
  - Pull-to-refresh, paginación infinita, **like optimista** con rollback, modal de comentarios en vivo, edición de descripción y borrado propio.
  - Suscripción encapsulada a **Supabase Realtime** (`posts`, `likes`, `comments`, `stories`) con prevención de doble conteo.
- **Búsqueda y Perfil (`features/profile/`):**
  - Pestaña **Buscar** por `@username` con debounce y vista de perfiles públicos.
  - **Seguidores:** botón Seguir/Siguiendo optimista y listas de seguidores y seguidos (`follow_list_bottom_sheet.dart`) con navegación al perfil.
  - **Mi Perfil:** foto de perfil editable (cámara/galería subida a `upsglam-images/{userId}/avatars/`), edición de `@username`/bio, subida rápida de fotos y grilla de publicaciones de 3 columnas.
  - **Historial GPU** (`profile_history_page.dart`): procesamientos propios desde `GET /processing/history`, con las métricas CUDA reales de cada trabajo.
- **Procesamiento (`features/studio/`):** capa de datos y dominio del cliente de `ms-processing` (`/processing/filters`, `/jobs`, `/history`), usada por la creación de publicaciones y por el historial. `studio_page.dart` todavía es un placeholder.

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
