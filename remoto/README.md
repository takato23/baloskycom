# Remote Duo (proyecto «Remoto»)

Controlá tu propio Mac desde el iPhone o el iPad. Ves la pantalla en vivo y lo manejás con
trackpad, teclado, dictado, gestos del Mac y archivos. Funciona en tu Wi‑Fi, o desde
cualquier lugar con tu propia VPN (por ejemplo, Tailscale).

Son dos apps que se hablan directo, sin servidores de por medio:

| App | Qué hace |
|---|---|
| **Remote Duo** (iOS / iPadOS, App Store) | Muestra el video, convierte tus gestos en mouse y teclado, manda archivos y dictado, y encuentra los Macs de tu red (Bonjour) o se vincula escaneando un QR. |
| **Remote Duo para Mac** (barra de menú, Developer ID, gratis) | Captura la pantalla con ScreenCaptureKit, la codifica en H.264 por hardware en modo de baja latencia y la manda por la red. Recibe el mouse y el teclado y los aplica con CGEvent. Muestra el código y el QR, y aprueba los dispositivos. |

El nombre visible sale de un solo lugar: `APP_DISPLAY_NAME` en `project.yml`. El código lo
lee con `AppInfo.name`, y los textos de permisos con `$(APP_DISPLAY_NAME)`. Nunca escribas
el nombre a mano en un texto.

**Modo notebook:** tocá el botón de la notebook y la pantalla se reparte. Arriba ves el
Mac, y abajo tenés un teclado tipo notebook y un trackpad. En un iPhone plegable, como el
iPhone Duo, queda como una notebook chiquita.

---

## Requisitos

- Mac con **macOS 14** o posterior y **Xcode 26** o posterior.
  - Para compilar con las APIs del pliegue del iPhone Duo (`IPHONE_DUO_APIS`) y para
    subir al App Store hace falta **Xcode 27.1** (SDK de iOS 27.1).
- iPhone o iPad con **iOS / iPadOS 17** o posterior.
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) para generar el proyecto.
- Cuenta del Apple Developer Program (Team ID `7XR484CXG5` en `project.yml`).

## Compilar

1. Revisá en `project.yml`:
   - `DEVELOPMENT_TEAM`: tu Team ID.
   - `BUNDLE_ID_PREFIX`: hoy `com.santiagobalosky.remoto`. Las apps quedan `.ios` y `.mac`.
   - `APP_DISPLAY_NAME`: el nombre visible.
   - `MARKETING_VERSION` / `CURRENT_PROJECT_VERSION`: subí el build en cada envío.
2. Instalá XcodeGen y generá el proyecto:
   ```sh
   brew install xcodegen
   xcodegen generate
   open Remoto.xcodeproj
   ```
   Sin Homebrew, bajá el binario. `scripts/release-mac.sh` también lo busca ahí:
   ```sh
   curl -L -o /tmp/xcodegen.zip \
     https://github.com/yonaskolb/XcodeGen/releases/latest/download/xcodegen.zip
   unzip -o -q /tmp/xcodegen.zip -d /tmp
   /tmp/xcodegen/bin/xcodegen generate
   ```
   `Remoto.xcodeproj` y los `Info.plist` se generan, así que no van al repositorio.
3. **App de iOS:** esquema `Remoto` › tu iPhone o iPad › Run. La primera vez, iOS pide
   permiso de *Red local*: aceptalo.

### Instalar la app del Mac

- **Para desarrollo:** esquema `RemotoMac` › *My Mac* › Run (⌘R). Aparece un ícono de
  pantalla en la barra de menú y se abre una ventana.
  - Dale **Grabación de pantalla** (después tocá *Reabrir*) y **Accesibilidad**.
  - macOS ata los permisos a la firma de la app. Si cada compilación de Xcode te los
    vuelve a pedir, instalala fija: *Product › Archive › Distribute App › Custom › Copy App*,
    copiá la `.app` a `/Applications` y activá *Abrir al iniciar sesión*.
- **Para publicar** (Developer ID + notarización + DMG):
  ```sh
  scripts/release-mac.sh
  ```
  Genera el proyecto, archiva en Release, exporta con Developer ID
  (`scripts/ExportOptions.plist`), notariza y engrapa la app, arma un DMG con el atajo a
  Aplicaciones, y notariza y engrapa el DMG. El resultado queda en
  `build/release-mac/<Nombre>-<versión>.dmg`. Antes hay que guardar una sola vez las
  credenciales con `xcrun notarytool store-credentials "RemoteDuoNotary" …`. Las
  instrucciones completas están al principio del script.

### Pruebas

La lógica pura de `Shared/` (vinculación, mensajes, recepción de archivos) tiene pruebas
que corren en Linux con Docker:

```sh
Tests/linux/run.sh
```

Lo que usa frameworks de Apple (Network, ScreenCaptureKit, UIKit) se prueba en
dispositivos reales.

---

## Vincular un iPhone o iPad

1. Abrí la app en el Mac y tocá **Mostrar código**. Aparecen un QR, el código de
   vinculación (`XXXX-XXXX-XXXX`) y las direcciones del Mac.
2. En el iPhone, elegí una forma:
   - **QR:** apuntá la app Cámara al QR. Es un enlace `remoteduo://pair?h=…&p=7420&c=…&n=…`
     que abre la app, guarda el código y se conecta.
   - **Lista y código:** elegí el Mac en *En esta red Wi‑Fi* y escribí el código.
   - **A mano:** en *Con la dirección*, escribí la IP o el nombre del Mac (con Tailscale,
     la `100.x` o su nombre MagicDNS) y el código.
3. **Aprobación:** la primera vez, el Mac pregunta «*dispositivo* quiere controlar este
   Mac». Elegí *Permitir* o *Rechazar*. Mientras tanto, el iPhone muestra «Aceptá la
   conexión en tu Mac», y el Mac no transmite ni acepta entrada. Los dispositivos aprobados
   aparecen en la lista del Mac. **Quitar** revoca uno, y si está conectado lo desconecta.
   Si nadie responde en 2 minutos, el pedido se cae. Se usa un dispositivo por vez: cuando
   se conecta otro dispositivo aprobado, el anterior ve «Se conectó *X* a este Mac» y no
   se reconecta solo.
4. El botón de **código nuevo** cambia el código: hace falta el nuevo para volver a
   conectarse.

---

## Funciones

### Conexión

- Encuentra los Macs en la red local (Bonjour `_remoto._tcp`, puerto 7420), o se conecta
  por IP o nombre.
- Calidad: *Ahorro* (1280 px, 30 fps, 3 Mbps), *Normal* (1680 px, 60 fps, 8 Mbps) y
  *Alta* (2560 px, 60 fps, 16 Mbps). Con datos móviles, usá Ahorro.
- **Bitrate adaptativo:** si la red no da abasto, el Mac baja la calidad en vez de acumular
  demora, y la vuelve a subir de a poco.
- **Reconexión automática:** si la conexión se cae con la app abierta, hace hasta 3 intentos
  (1 s, 2 s, 4 s) mostrando «Reconectando…».
- **Pausa en segundo plano:** si salís de la app, el Mac deja de codificar y de mandar video.
- Se conecta un dispositivo a la vez.

### Modo trackpad (el predeterminado)

| Gesto | Acción |
|---|---|
| Arrastrar 1 dedo | Mover el puntero (con aceleración) |
| Tocar / tocar dos veces | Clic / doble clic |
| Mantener y arrastrar | Arrastrar (clic sostenido) |
| Tocar con 2 dedos | Clic derecho |
| Arrastrar 2 dedos | Scroll con inercia |
| Pellizcar | Zoom en el iPhone (la vista sigue al puntero) |
| 3 dedos ← / → | Cambiar de escritorio |
| 3 dedos ↑ / ↓ | Mission Control / App Exposé |

**Modo táctil** (botón de la mano): tocás donde querés hacer clic, arrastrar arrastra y
mantener hace clic derecho.

### Escribir

- **Teclado:** el botón del teclado abre el de iOS, y lo que escribís aparece en el Mac.
  ⌘ ⌥ ⌃ ⇧ quedan fijos hasta la próxima tecla (⌘ y después `c` = copiar).
- **Atajos (menú ⌘):** Spotlight, cambiar de app, cerrar ventana, copiar, pegar, deshacer,
  captura de pantalla, bloquear pantalla, Mission Control, escritorios y F1–F12.
- **Habla para escribir:** tocá el micrófono, hablá, mirá el texto en vivo y tocá *Enviar*.
  Se escribe en el Mac donde esté el cursor. Usa el idioma del dispositivo y, si el
  dispositivo lo permite, reconoce la voz sin conexión.
- El texto se manda como texto, así que tildes, ñ y emojis salen bien con cualquier
  distribución de teclado del Mac.

### Modo notebook

Botón de la notebook: arriba la pantalla del Mac (tocás directo donde querés hacer clic) y
abajo un teclado completo con ñ, ⌘ ⌥ ⌃ y flechas (⌫ y las flechas repiten si las mantenés),
más un trackpad en el medio. A los costados quedan el micrófono, la ayuda, los atajos y la
salida.

La detección automática del pliegue del iPhone Duo (*reserved regions* del SDK de iOS 27.1,
en `iOS/DuoSupport.swift`) está **apagada**. Para activarla, agregá `IPHONE_DUO_APIS` a
`SWIFT_ACTIVE_COMPILATION_CONDITIONS` del target `Remoto` en `project.yml`, pero solo
después de confirmar con Xcode 27.1 el nombre real de la API. Sin esa marca, todo se
activa con los botones, y los textos de ayuda que hablan del pliegue no aparecen.

### Mitad y mitad: archivos

Botón de pantalla partida: el Mac en una mitad y el panel de archivos en la otra. También
funciona con la app en Split View.

- **Del iPhone al Mac:** arrastrá un archivo desde la bandeja, Fotos, Archivos u otra app y
  soltalo sobre la pantalla del Mac. Mientras arrastrás, el puntero del Mac sigue al dedo.
  El Mac lo guarda en *Descargas › Remote Duo*, lo copia y hace clic + ⌘V en ese punto: cae
  en esa carpeta, en el escritorio o adjunto en un mail o chat. El texto y los links se pegan.
- **Del Mac al iPhone:** arrastrá un archivo en el Finder y llevá el dedo hasta el panel.
  Al soltar, el archivo viaja a la **bandeja**. Las carpetas llegan como .zip.
- **Menú +:** mandar fotos, videos o archivos, traer lo copiado en el Mac y copiar al Mac
  lo copiado acá. Funciona con texto, imágenes y archivos.
- La bandeja también está en **Archivos › En mi iPhone › Remote Duo › Bandeja**.
- Las transferencias van en partes de 256 KB, con una sola en vuelo, para que la pantalla
  siga fluida. Se leen en una cola propia, no en la de la conexión.

---

## Modelo de seguridad

- **Código de vinculación:** 12 símbolos de un alfabeto de 31 sin caracteres ambiguos
  (`ABCDEFGHJKMNPQRSTUVWXYZ23456789`), unos 59 bits. Lo genera el Mac y se guarda en el
  Llavero (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`, sin iCloud ni backups) en
  los dos dispositivos.
- **Clave:** PBKDF2‑HMAC‑SHA256 con 300.000 iteraciones y sal fija `remoto-psk-v2` deriva una
  PSK de 32 bytes a partir del código (`Shared/PairingKDF.swift`). Se calcula fuera del hilo
  principal, una vez por código.
- **Canal:** TLS 1.2 con PSK (`TLS_PSK_WITH_AES_128_GCM_SHA256`) de Network.framework. Sin
  el código correcto, el handshake falla y la conexión nunca llega a la app.
- **Aprobación por dispositivo:** cada dispositivo manda un identificador aleatorio (en el
  Llavero; «Olvidar datos» lo borra). Un dispositivo nuevo queda en espera, aparte, hasta
  que lo apruebes en el Mac: no desplaza a la sesión que ya está conectada, no hay video y
  no se acepta entrada ni archivos. Lo aprobado se puede revocar (*Quitar*).
- **Enlaces de vinculación:** el esquema es propio (`remoteduo://`, no uno genérico que
  otra app pueda reclamar), y la app de iOS pide confirmación antes de conectarse a lo que
  trae un enlace. El código y la dirección se guardan recién cuando la conexión funciona.
- **Contra ataques:**
  - Una conexión nueva nunca tira la sesión activa antes de autenticarse.
  - Después de 5 fallos, ese host queda bloqueado 60 segundos.
  - Se limitan las conexiones pendientes, el texto (10.000 caracteres) y las transferencias
    entrantes (4 a la vez).
  - Antes de aceptar un archivo se revisa el espacio libre, dejando siempre 200 MB.
  - El listener del Mac no usa AWDL.
- **Límite conocido:** no hay *forward secrecy*. Si alguien graba el tráfico y después
  consigue el código, podría descifrarlo. Si sospechás que el código se filtró, generá
  uno nuevo.

## Privacidad

No juntamos ningún dato: no hay cuentas, servidores, analíticas, publicidad ni rastreo. La
pantalla, la entrada, el portapapeles, los archivos y el dictado viajan solo entre tus
dispositivos. El dictado usa el reconocimiento de voz de Apple: si el dispositivo no puede
hacerlo solo, Apple puede procesar el audio. El manifiesto `iOS/PrivacyInfo.xcprivacy`
declara *sin tracking y sin datos recopilados*, con las razones de las APIs que usa.
Política completa en [`docs/privacidad.html`](docs/privacidad.html) (en inglés:
[`docs/privacy.html`](docs/privacy.html)).

## Documentos de lanzamiento

| Archivo | Para qué |
|---|---|
| [`docs/release-checklist.md`](docs/release-checklist.md) | Checklist en orden, de hoy a *Ready for Sale*, y lo que sigue después |
| [`docs/appstore-metadata.md`](docs/appstore-metadata.md) | Nombre, subtítulo, descripción, palabras clave (con conteos), clasificación, privacidad, cifrado y capturas |
| [`docs/app-review-notes.md`](docs/app-review-notes.md) | Texto para pegar en las notas de App Review y lista de tomas del video |
| [`docs/privacidad.html`](docs/privacidad.html), [`docs/privacy.html`](docs/privacy.html) | Política de privacidad → `balosky.com/remoteduo/privacidad` y `/privacy` |
| [`docs/soporte.html`](docs/soporte.html) | Página de soporte → `balosky.com/remoteduo/soporte` |
| [`scripts/release-mac.sh`](scripts/release-mac.sh) | Firma, notarización y DMG de la app del Mac |

## Limitaciones conocidas

- Se transmite solo la pantalla principal y no hay audio.
- Con el Mac bloqueado o en la pantalla de inicio de sesión, macOS no deja capturar ni
  controlar. Desbloquealo antes o configurá que no se bloquee.
- **macOS 15 y posteriores** le piden al usuario cada tanto (más o menos una vez por mes)
  que vuelva a confirmar el permiso de grabación de pantalla. Eso corta el acceso remoto
  hasta que alguien acepte en el Mac. La solución es el entitlement *Persistent Content
  Capture*, que hay que pedirle a Apple (ver checklist).
- Las teclas sueltas con modificadores asumen la distribución US. El texto común, con tildes,
  ñ y emojis, se escribe tal cual en cualquier distribución.
- Un dispositivo conectado a la vez.
- Sin *forward secrecy* (ver «Modelo de seguridad»).
- La interfaz está solo en español.
- Sin el entitlement `user-assigned-device-name`, iOS da un nombre genérico («iPhone»), así
  que el Mac muestra ese nombre al pedir aprobación. Se puede fijar uno propio con la clave
  `deviceName` de UserDefaults.
- Las actualizaciones de la app del Mac son manuales hasta que se agregue Sparkle.

## Estructura

```
Shared/    Protocolo (mensajes, TLS-PSK), vinculación (código, enlace QR), PBKDF2,
           Llavero, transferencia de archivos, códigos de tecla, AppInfo
Mac/       App de barra de menú: servidor, captura y codificador, inyección de eventos,
           aprobación de dispositivos, QR
iOS/       App del iPhone/iPad: conexión, video, gestos, teclado, modo notebook,
           archivos y bandeja, dictado, introducción, ayuda, Acerca de
Tests/     Pruebas de Shared/ que corren en Linux (Docker)
docs/      Páginas web (privacidad, soporte) y documentos de lanzamiento
scripts/   release-mac.sh y ExportOptions.plist
```
