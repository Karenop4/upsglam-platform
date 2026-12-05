# UPSGlam Mobile (`mobile-app`)

Cliente Flutter de la plataforma **UPSGlam** con Clean Architecture, identidad visual azul medianoche + dorado champán, autenticación vía Supabase Auth, feed social en tiempo real y subida de fotografías a Supabase Storage.

## Funcionalidades implementadas

- **Autenticación (`features/auth/`):** inicio de sesión, registro con `username` (crea perfil vía trigger SQL) y sesión reactiva sin acoplar `supabase_flutter` a la capa Presentation.
- **Configuración dinámica del servidor (`core/config/`):** cambio en caliente de la URL base del API Gateway (persistida con `SharedPreferences`) y prueba de conectividad contra `/actuator/health`.
- **Feed social + Realtime (`features/feed/`):**
  - Barra superior de **Historias de 24 h** (propias y de los usuarios que sigo) con visor a pantalla completa (`story_viewer_page.dart`):
    - Cada historia dura 30 s **contados desde que su imagen terminó de cargar**, y la siguiente se precarga.
    - Tocar a la derecha avanza y a la izquierda regresa. Mantener presionado pausa y oculta la interfaz. Deslizar hacia abajo cierra.
    - **Reacciones** en historias ajenas con el catálogo ❤️ 😂 😮 😢 😡 👏 🔥 😍 (otro toque al mismo emoji la quita).
    - En las historias propias: "N reacciones" con la lista de quién reaccionó (también deslizando hacia arriba) y opción de eliminar.
  - Flujo de **Nueva publicación** (`create_post_page.dart`): cámara delantera/trasera o galería, carrusel de los 6 filtros CUDA con controles generados desde `GET /processing/filters`, **procesamiento en GPU** vía `POST /processing/jobs`, botón **Comparar** que superpone la original y el resultado con un divisor arrastrable (`studio/presentation/widgets/before_after_compare.dart`) y publicación como post permanente o como historia de 24 h.
  - **Vista previa en vivo** de los filtros con el shader GLSL `shaders/live_filters.frag` (Impeller), con respaldo por `ColorFilter`/`ImageFilter` en Web y en tests. La imagen final siempre la procesa la GPU del servidor.
  - Pull-to-refresh, paginación infinita, **like optimista** con rollback y **doble toque sobre la foto para dar me gusta** (con corazón animado; nunca quita el like), modal de comentarios en vivo.
  - Menú `⋯` de cada publicación: **Descargar imagen** para cualquier usuario (descarga en web, galería en Android, álbum "UPSGlam") y, si es propia, editar la descripción o eliminarla con confirmación. Funciona igual en el feed y en el detalle desde el perfil.
  - Suscripción encapsulada a **Supabase Realtime** (`posts`, `likes`, `comments`, `stories`) con prevención de doble conteo.
- **Búsqueda y Perfil (`features/profile/`):**
  - Pestaña **Buscar** por `@username` con debounce y vista de perfiles públicos.
  - **Seguidores:** botón Seguir/Siguiendo optimista y listas de seguidores y seguidos (`follow_list_bottom_sheet.dart`) con navegación al perfil.
  - **Mi Perfil:** foto de perfil editable (cámara/galería subida a `upsglam-images/{userId}/avatars/`), edición de `@username`/bio, subida rápida de fotos y grilla de publicaciones de 3 columnas.
  - **Historial GPU** (`profile_history_page.dart`): procesamientos propios desde `GET /processing/history`, con las métricas CUDA reales de cada trabajo; al tocar uno se abre su detalle (`processing_job_detail_page.dart`) con la **comparación original vs filtrada** (la original llega como URL firmada del bucket privado).
- **Procesamiento (`features/studio/`):** capa de datos y dominio del cliente de `ms-processing` (`/processing/filters`, `/jobs`, `/history`), usada por la creación de publicaciones y por el historial.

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

## APK de Android

### Instalar la APK y configurar la API

1. **Levante el servidor** en el equipo con la GPU (`docker compose up -d` desde la raíz del repo) y busque su IP en la red local (`ipconfig` en Windows, `ip addr` en Linux), por ejemplo `192.168.1.50`.
2. **Abra el puerto 8080** del Gateway a la red local. En Windows, desde PowerShell como administrador:
   ```powershell
   Set-NetConnectionProfile -InterfaceAlias "Wi-Fi" -NetworkCategory Private
   New-NetFirewallRule -DisplayName "UPSGlam Gateway 8080" -Direction Inbound -Protocol TCP -LocalPort 8080 -Action Allow -Profile Private
   ```
3. **Compruebe el acceso desde el celular**, conectado a la misma red Wi-Fi: el navegador debe mostrar `{"status":"UP"}` en `http://<IP_HOST>:8080/actuator/health`.
4. **Instale la APK** (`app-release.apk`) en el celular. Android pedirá permitir la instalación de apps de origen desconocido para el navegador o el gestor de archivos.
5. **Configure la URL de la API:** en la pantalla de inicio de sesión toque el ícono de ajustes (`⚙️`, "Configuración de API"), escriba `http://<IP_HOST>:8080`, toque **Probar conexión** (debe responder `Conexión exitosa: 200 OK`) y luego **Guardar**. La URL queda guardada en el dispositivo. También se puede cambiar después desde el `⚙️` del feed.
6. **Inicie las pruebas:** registre una cuenta (o inicie sesión), toque `+` en el feed, elija una foto, aplique un filtro (por ejemplo `UPS_IDENTITY`), compare la original con el resultado (ícono de comparación) y publique.

La APK usa HTTP sin TLS (`usesCleartextTraffic`) porque el Gateway se sirve en la red local. Solo contiene las claves **públicas** de Supabase (URL y `anon key`); la `service_role` nunca se incluye.

### Generar la APK

```bash
cd mobile-app
set -a && source ../.env && set +a
flutter build apk --release \
  --dart-define=SUPABASE_URL="$SUPABASE_URL" \
  --dart-define=SUPABASE_ANON_KEY="$SUPABASE_ANON_KEY"
# Resultado: build/app/outputs/flutter-apk/app-release.apk
```

Requisitos: Flutter 3.50 (estable), Android SDK con NDK 28.2.13676358 (se instala desde el SDK Manager de Android Studio) y JDK 17 o superior.

Problemas conocidos en Windows:
- Gradle falla si la ruta del proyecto tiene caracteres no ASCII (por ejemplo, `Computación`). Copie `mobile-app/` a una ruta ASCII (por ejemplo `C:\upsglam-build\mobile-app`) y compile ahí.
- Si Flutter rechaza la versión de Gradle del proyecto, agregue `--android-skip-build-dependency-validation`.

## Pruebas y análisis estático

```bash
cd mobile-app
flutter analyze
flutter test
```
