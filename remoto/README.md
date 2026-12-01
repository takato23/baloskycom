# Remote Duo

Controlá tu Mac desde el iPhone o el iPad: pantalla en vivo, trackpad, teclado, dictado,
gestos del Mac y acceso desde cualquier lugar con Tailscale.

**Pensada para el iPhone Duo:** plegalo a medias como una notebook y se convierte en una
Mac chiquita. Arriba ves la pantalla del Mac, y abajo tenés un teclado tipo MacBook y un
trackpad. En cualquier otro iPhone, el botón 💻 de la barra activa el mismo *Modo Mac*.

Son dos apps:

| App | Qué hace |
|---|---|
| **Remote Duo para Mac** (barra de menú) | Captura la pantalla (ScreenCaptureKit) → H.264 por hardware en modo baja latencia → la manda por red. Recibe mouse y teclado y los aplica con CGEvent. |
| **Remote Duo** (iOS / iPadOS) | Muestra el video, convierte tus gestos en mouse/teclado y descubre Macs en la red (Bonjour). |

La conexión va cifrada con TLS y una clave derivada del **código de vinculación** que muestra
el Mac. Sin el código correcto, el Mac rechaza la conexión.

## Requisitos

- Mac con macOS 14 o posterior y Xcode 15 o posterior
- iPhone/iPad con iOS 17 o posterior. Para que el *Modo Mac* se active solo al
  plegar el iPhone Duo, hace falta Xcode 27.1 (SDK de iOS 27.1).
- [XcodeGen](https://github.com/yonaskolb/XcodeGen): `brew install xcodegen`
- Tu cuenta de Apple Developer

## Instalación

1. Abrí `project.yml` y completá dos líneas:
   - `DEVELOPMENT_TEAM`: tu Team ID (developer.apple.com › Account › Membership details)
   - `BUNDLE_ID_PREFIX`: algo único, por ejemplo `com.tunombre.remoto`
2. Generá el proyecto y abrilo:
   ```sh
   xcodegen generate
   open Remoto.xcodeproj
   ```
3. **App del Mac**: elegí el esquema `RemotoMac` › *My Mac* › Run (⌘R). Aparece un ícono
   de pantalla en la barra de menú.
   - Tocá **Permitir** en *Grabación de pantalla* y en *Accesibilidad*, y activá
     *Remote Duo* en Ajustes del Sistema. Después de dar permiso de grabación, cerrá y
     volvé a abrir la app.
   - Recomendado: *Product › Archive › Distribute App › Custom › Copy App* y copiá
     `Remote Duo.app` a `/Applications`. Activá *Abrir al iniciar sesión* en el menú.
     Así los permisos quedan fijos y no dependés de Xcode.
4. **App del iPhone**: conectá el iPhone, elegí el esquema `Remoto` y tu dispositivo, y
   ejecutá con Run. La primera vez, iOS te pide permiso de *Red local*: aceptalo.
   - Con cuenta paga la app instalada dura 1 año. Con cuenta gratis, 7 días.

## Conectarse

- **Misma red Wi-Fi**: el Mac aparece solo en *Macs en esta red*. Ingresá el código y tocalo.
- **Desde cualquier lugar**: instalá [Tailscale](https://tailscale.com) en el Mac y en el
  iPhone con la misma cuenta. En Remoto escribí la IP `100.x.y.z` del Mac (la ves en el
  menú de Remoto Mac, marcada como *Tailscale*) o su nombre MagicDNS.
- Calidad: *Ahorro* (1280 px, 30 fps, 3 Mbps), *Normal* (1680 px, 60 fps, 8 Mbps),
  *Alta* (2560 px, 60 fps, 16 Mbps). Con datos móviles, usá Ahorro.

## Mitad y mitad: archivos entre el Mac y el iPhone

Abrí el Duo como un libro (o tocá el botón ◫ de la barra) y queda **el Mac en una mitad y
el iPhone en la otra**. También funciona con Remoto en Split View al lado de otra app.

- **Del iPhone al Mac**: arrastrá un archivo desde la bandeja, Fotos, Archivos o cualquier
  app, y soltalo sobre la pantalla del Mac. Mientras arrastrás, el puntero del Mac sigue al
  dedo. El archivo **cae justo donde lo soltaste**: el Mac lo guarda en
  *Descargas › Remote Duo*, lo copia y hace clic + ⌘V en ese punto. Así entra en esa carpeta del
  Finder, en el escritorio o adjunto en un mail o chat. El texto y los links se pegan igual.
- **Del Mac al iPhone**: en la mitad del Mac, arrastrá un archivo del Finder y llevá el dedo
  hasta el panel del iPhone. Al soltar, el arrastre se cancela en el Mac y el archivo viaja
  a la **bandeja**. Las carpetas llegan como .zip. Desde la bandeja lo arrastrás a
  WhatsApp, Mail, Fotos u otra app, o lo compartís.
- **Portapapeles**: copiá en el Mac (⌘C) y tocá **+ › Traer lo copiado en el Mac**.
  Funciona con texto, imágenes y archivos. También al revés.
- La bandeja también aparece en la app **Archivos › En mi iPhone › Remote Duo › Bandeja**.

## Optimizaciones

- **Bitrate adaptativo**: si la red no da abasto, el Mac baja la calidad del video en vez de
  acumular demora, y la vuelve a subir de a poco cuando la red se recupera.
- **Pausa en segundo plano**: si salís de la app, el Mac deja de codificar y mandar video.
- Las transferencias van por partes de 256 KB, con una sola parte en vuelo a la vez, así
  la pantalla sigue fluida mientras se copia un archivo grande.

## Modo Mac (iPhone Duo)

Abrí el Duo a medias como una notebook, con la mitad de abajo apoyada en la mesa. La app detecta el
pliegue con las *reserved regions* de iOS 27.1 y reparte la pantalla:

- **Arriba**: la pantalla del Mac. Tocás directo donde querés hacer clic.
- **Abajo**: teclado completo con ñ, ⌘ ⌥ ⌃ y flechas (⌫ y las flechas repiten si las
  mantenés), y en el medio un trackpad que funciona como el de una MacBook. A los
  costados están el micrófono, la ayuda, los atajos (⌘) y la salida del modo Mac.

Las letras y los símbolos se escriben como texto, así que salen bien con cualquier
distribución de teclado del Mac. Con ⌘ ⌥ ⌃ activos se mandan como atajo (⌘C, ⌘V…).

> Si tu Xcode no tiene el SDK de iOS 27.1, o el archivo `iOS/DuoSupport.swift` no
> compila, sacá `IPHONE_DUO_APIS` de `project.yml` y volvé a correr
> `xcodegen generate`. El Modo Mac sigue andando con el botón 💻.

## Gestos

**Modo trackpad** (el predeterminado):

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

**Modo táctil** (botón 🖐): tocás donde querés hacer clic, arrastrar arrastra y mantener
hace clic derecho.

**Habla para escribir**: tocá el micrófono 🎙 de la barra, hablá, mirá el texto en vivo y
tocá *Enviar*. Se escribe en el Mac donde esté el cursor.

**Teclado**: el botón ⌨️ abre el teclado de iOS. El dictado del teclado también funciona. ⌘ ⌥ ⌃ ⇧ quedan fijos hasta
la próxima tecla, por ejemplo ⌘ y después `c` = copiar. El botón ⌘ tiene atajos
(Spotlight, cambiar de app, captura de pantalla…) y `fn` tiene F1–F12.

## Limitaciones conocidas

- Solo se transmite la pantalla principal y no hay audio.
- Con el Mac bloqueado o en la pantalla de inicio de sesión, macOS no deja capturar
  ni controlar. Desbloquealo antes o configurá que no se bloquee.
- macOS Sequoia puede volver a pedir confirmación del permiso de grabación de pantalla
  cada tanto. Es una restricción del sistema.
- Las teclas sueltas con modificadores asumen la distribución US. El texto común,
  con tildes, ñ y emojis, se escribe tal cual en cualquier distribución.

## Estructura

```
Shared/   Protocolo (mensajes, TLS con PSK) y códigos de tecla
Mac/      App de la barra de menú: captura, codificador, inyección de eventos
iOS/      App del iPhone/iPad: conexión, video, gestos, teclado
```
