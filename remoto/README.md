# Gemelo (proyecto «Remoto»)

Controlá tu propio Mac desde el iPhone. Ves la pantalla en vivo y lo manejás con
trackpad, teclado, dictado, gestos del Mac y archivos. Funciona en tu Wi‑Fi, o desde
cualquier lugar con tu propia VPN (por ejemplo, Tailscale).

Son dos apps que se hablan directo, sin servidores de por medio:

| App | Qué hace |
|---|---|
| **Gemelo** (iPhone, App Store) | Muestra el video, convierte tus gestos en mouse y teclado, manda archivos y dictado, y encuentra los Macs de tu red (Bonjour) o se vincula escaneando un QR. |
| **Gemelo para Mac** (barra de menú, Developer ID, gratis, en balosky.com/gemelo) | Captura la pantalla con ScreenCaptureKit, la codifica en H.264 por hardware en modo de baja latencia y la manda por la red. Recibe el mouse y el teclado y los aplica con CGEvent. Muestra el código y el QR, y aprueba los dispositivos. |

El nombre visible sale de un solo lugar: `APP_DISPLAY_NAME` en `project.yml` («Gemelo»).
El código lo lee con `AppInfo.name`, y los textos de permisos con `$(APP_DISPLAY_NAME)`.
Nunca escribas el nombre a mano en un texto. El proyecto, los targets (`Remoto`,
`RemotoMac`) y los bundle IDs (`com.santiagobalosky.remoto.ios` / `.mac`) conservan el
nombre interno «Remoto» y no se cambian.

*Nota histórica: el nombre de trabajo era «Remote Duo»; la app sale como «Gemelo».*

**Versión 1.0: solo iPhone** (`TARGETED_DEVICE_FAMILY = 1`). Sin iPad por ahora.

**Precio:** la app de iPhone se descarga gratis; para conectarse al Mac hace falta
**Gemelo Pro**, que se compra dentro de la app: suscripción anual con 7 días de prueba
gratis (`com.santiagobalosky.gemelo.annual`, grupo «Gemelo Pro») o compra de por vida
(`com.santiagobalosky.gemelo.lifetime`). Los precios se cargan en App Store Connect (los
sugeridos son USD 19,99 por año y USD 39,99 de por vida) y la app los lee de StoreKit:
nunca se escriben en el código. La app del Mac es siempre gratis.

**Modo notebook:** tocá el botón de la notebook y la pantalla se reparte. Arriba ves el
Mac, y abajo tenés un teclado tipo notebook y un trackpad. En un iPhone plegable (por
ejemplo, el iPhone Duo) queda como una notebook chiquita.

---

## Requisitos

- Mac con **macOS 14** o posterior y **Xcode 26** o posterior.
  - Para compilar con las APIs del pliegue del iPhone plegable (`IPHONE_DUO_APIS`) hace
    falta **Xcode 27.1** (SDK de iOS 27.1). Para subir al App Store, la versión de Xcode
    que App Store Connect exija ese mes.
- iPhone con **iOS 17** o posterior.
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) para generar el proyecto.
- Cuenta del Apple Developer Program (Team ID `7XR484CXG5` en `project.yml`).

## Compilar

1. Revisá en `project.yml`:
   - `DEVELOPMENT_TEAM`: tu Team ID.
   - `BUNDLE_ID_PREFIX`: hoy `com.santiagobalosky.remoto`. Las apps quedan `.ios` y `.mac`.
   - `APP_DISPLAY_NAME`: el nombre visible («Gemelo»).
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
3. **App de iOS:** esquema `Remoto` › tu iPhone › Run. La primera vez, iOS pide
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
  Aplicaciones, y notariza y engrapa el DMG. El nombre sale de la app compilada (avisa si
  no es «Gemelo»). Deja `build/release-mac/Gemelo.dmg`, que se sube tal cual a
  `public/gemelo/Gemelo.dmg` del sitio (se baja desde
  `https://balosky.com/gemelo/descargar`), y una copia `Gemelo-<versión>.dmg` para
  archivar. Antes hay que guardar una sola vez las credenciales con
  `xcrun notarytool store-credentials "GemeloNotary" …`. Las instrucciones completas están
  al principio del script.

### Compras (StoreKit)

- **En Xcode, sin App Store Connect:** el esquema `Remoto` usa `iOS/Gemelo.storekit` como
  *StoreKit Configuration* (lo configura `project.yml`; el archivo no viaja dentro de la
  app). Trae los dos productos con la prueba de 1 semana. Corré la app y comprá sin pagar;
  en *Debug › StoreKit › Manage Transactions* cancelás, reembolsás o borrás compras para
  volver a ver la pantalla de Gemelo Pro.
- **Sandbox:** con el *Paid Apps Agreement* activo y los productos creados en App Store
  Connect, iniciá sesión con un tester Sandbox en el iPhone y corré sin StoreKit
  Configuration (o desde TestFlight).
- Los Product IDs tienen que coincidir en `iOS/Store.swift`, `iOS/Gemelo.storekit` y App
  Store Connect. Pasos completos en `docs/release-checklist.md` (secciones 4 y 5).

### Pruebas

La lógica pura de `Shared/` (vinculación, mensajes, recepción de archivos) tiene pruebas
que corren en Linux con Docker:

```sh
Tests/linux/run.sh
```

Lo que usa frameworks de Apple (Network, ScreenCaptureKit, UIKit) se prueba en
dispositivos reales.

---

## Vincular un iPhone

1. Abrí la app en el Mac y tocá **Mostrar código**. Aparecen un QR, el código de
   vinculación (`XXXX-XXXX-XXXX`) y las direcciones del Mac.
2. En el iPhone, elegí una forma:
   - **QR:** apuntá la app Cámara al QR. Es un enlace `gemelo://pair?h=…&p=7420&c=…&n=…`
     que abre la app, pide confirmar y se conecta. El código se guarda recién cuando la
     conexión funciona.
   - **Lista y código:** elegí el Mac en *En esta red Wi‑Fi* y escribí el código.
   - **A mano:** en *Con la dirección*, escribí la IP o el nombre del Mac (con Tailscale,
     la `100.x` o su nombre MagicDNS) y el código.
3. **Gemelo Pro:** si el iPhone todavía no tiene Gemelo Pro, al conectarse aparece la
   pantalla de compra (prueba gratis de 7 días, anual o de por vida, y «Restaurar
   compras»). Explorar la app, la ayuda y la bandeja no lo pide.
4. **Aprobación:** la primera vez, el Mac pregunta «*dispositivo* quiere controlar este
   Mac». Elegí *Permitir* o *Rechazar*. Mientras tanto, el iPhone muestra «Aceptá la
   conexión en tu Mac», y el Mac no transmite ni acepta entrada. Los dispositivos aprobados
   aparecen en la lista del Mac. **Quitar** revoca uno, y si está conectado lo desconecta.
   Si nadie responde en 2 minutos, el pedido se cae. Se usa un dispositivo por vez: cuando
   se conecta otro dispositivo aprobado, el anterior ve «Se conectó *X* a este Mac» y no
   se reconecta solo.
5. El botón de **código nuevo** cambia el código: hace falta el nuevo para volver a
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

La detección automática del pliegue del iPhone plegable (*reserved regions* del SDK de iOS 27.1,
en `iOS/DuoSupport.swift`) está **apagada**. Para activarla, agregá `IPHONE_DUO_APIS` a
`SWIFT_ACTIVE_COMPILATION_CONDITIONS` del target `Remoto` en `project.yml`, pero solo
después de confirmar con Xcode 27.1 el nombre real de la API. Sin esa marca, todo se
activa con los botones, y los textos de ayuda que hablan del pliegue no aparecen.

### Mitad y mitad: archivos

Botón de pantalla partida: el Mac en una mitad y el panel de archivos en la otra. También
funciona con la app en Split View.

- **Del iPhone al Mac:** arrastrá un archivo desde la bandeja, Fotos, Archivos u otra app y
  soltalo sobre la pantalla del Mac. Mientras arrastrás, el puntero del Mac sigue al dedo.
  El Mac lo guarda en *Descargas › Gemelo*, lo copia y hace clic + ⌘V en ese punto: cae
  en esa carpeta, en el escritorio o adjunto en un mail o chat. El texto y los links se pegan.
- **Del Mac al iPhone:** arrastrá un archivo en el Finder y llevá el dedo hasta el panel.
  Al soltar, el archivo viaja a la **bandeja**. Las carpetas llegan como .zip.
- **Menú +:** mandar fotos, videos o archivos, traer lo copiado en el Mac y copiar al Mac
  lo copiado acá. Funciona con texto, imágenes y archivos.
- La bandeja también está en **Archivos › En mi iPhone › Gemelo › Bandeja**.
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
- **Enlaces de vinculación:** el esquema es propio (`gemelo://`, no uno genérico que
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
dispositivos. Las compras de Gemelo Pro las procesa Apple: la app verifica el derecho de
uso en el iPhone con StoreKit y no recibimos datos de pago. El dictado usa el reconocimiento de voz de Apple: si el dispositivo no puede
hacerlo solo, Apple puede procesar el audio. El manifiesto `iOS/PrivacyInfo.xcprivacy`
declara *sin tracking y sin datos recopilados*, con las razones de las APIs que usa.
Política completa en [`docs/privacidad.html`](docs/privacidad.html) (en inglés:
[`docs/privacy.html`](docs/privacy.html)).

## Documentos de lanzamiento

| Archivo | Para qué |
|---|---|
| [`docs/release-checklist.md`](docs/release-checklist.md) | Checklist en orden, de hoy a *Ready for Sale* (incluye acuerdos, impuestos, compras y pruebas de StoreKit), y lo que sigue después |
| [`docs/appstore-metadata.md`](docs/appstore-metadata.md) | Nombre, subtítulo, descripción, palabras clave (con conteos), compras dentro de la app, clasificación, privacidad, cifrado y capturas |
| [`docs/app-review-notes.md`](docs/app-review-notes.md) | Texto para pegar en las notas de App Review y lista de tomas del video |
| [`docs/gemelo.html`](docs/gemelo.html) | Página principal y descarga → `balosky.com/gemelo` |
| [`docs/privacidad.html`](docs/privacidad.html), [`docs/privacy.html`](docs/privacy.html) | Política de privacidad → `balosky.com/gemelo/privacidad` y `/gemelo/privacy` |
| [`docs/soporte.html`](docs/soporte.html) | Página de soporte (incluye suscripción, cancelar y restaurar) → `balosky.com/gemelo/soporte` |
| [`scripts/release-mac.sh`](scripts/release-mac.sh) | Firma, notarización y `Gemelo.dmg` de la app del Mac |

### Sitio web

Las páginas se publican desde el repo de balosky.com (este mismo repo, un nivel arriba de
`remoto/`), en **`public/gemelo/`**: `index.html`, `privacidad.html`, `privacy.html`,
`soporte.html` y `Gemelo.dmg` (esas son las versiones vigentes; los `.html` de `docs/` son
borradores anteriores y no se copian encima). Cada URL tiene su ruta
explícita en `vercel.json` (antes de `{"handle": "filesystem"}`) y en `server.ts`
(`servePage`, para fuera de Vercel):

| URL | Archivo |
|---|---|
| https://balosky.com/gemelo | `public/gemelo/index.html` |
| https://balosky.com/gemelo/privacidad | `public/gemelo/privacidad.html` |
| https://balosky.com/gemelo/privacy | `public/gemelo/privacy.html` |
| https://balosky.com/gemelo/soporte | `public/gemelo/soporte.html` |
| https://balosky.com/gemelo/descargar | `public/gemelo/Gemelo.dmg` (lo sube el dueño en cada versión del Mac) |

Términos de uso: el EULA estándar de Apple
(https://www.apple.com/legal/internet-services/itunes/dev/stdeula/). Soporte:
`soporte@balosky.com`. Si cambiás una página en `docs/`, copiala también a
`public/gemelo/`.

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
- Solo iPhone en la 1.0 (sin iPad).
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
iOS/       App del iPhone: conexión, video, gestos, teclado, modo notebook,
           archivos y bandeja, dictado, introducción, ayuda, Acerca de,
           Gemelo Pro (Store.swift, PaywallView.swift, Gemelo.storekit)
Tests/     Pruebas de Shared/ que corren en Linux (Docker)
docs/      Páginas web (Gemelo, privacidad, soporte; se publican en public/gemelo/)
           y documentos de lanzamiento
scripts/   release-mac.sh y ExportOptions.plist
```
