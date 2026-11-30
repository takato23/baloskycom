# Remoto

Controlá tu Mac desde el iPhone o el iPad: pantalla en vivo, trackpad, teclado, dictado,
gestos del Mac y acceso desde cualquier lugar con Tailscale. Son dos apps:

| App | Qué hace |
|---|---|
| **Remoto Mac** (barra de menú) | Captura la pantalla (ScreenCaptureKit) → H.264 por hardware en modo baja latencia → la manda por red. Recibe mouse y teclado y los aplica con CGEvent. |
| **Remoto** (iOS / iPadOS) | Muestra el video, convierte tus gestos en mouse/teclado y descubre Macs en la red (Bonjour). |

La conexión va cifrada con TLS y una clave derivada del **código de vinculación** que muestra
el Mac. Sin el código correcto, el Mac rechaza la conexión.

## Requisitos

- Mac con macOS 14 o posterior y Xcode 15 o posterior
- iPhone/iPad con iOS 17 o posterior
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
     *Remoto Mac* en Ajustes del Sistema. Después de dar permiso de grabación, cerrá y
     volvé a abrir la app.
   - Recomendado: *Product › Archive › Distribute App › Custom › Copy App* y copiá
     `Remoto Mac.app` a `/Applications`. Activá *Abrir al iniciar sesión* en el menú.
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
