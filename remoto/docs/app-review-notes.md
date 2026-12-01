# Notas para App Review

Dónde va cada cosa en App Store Connect › la versión › **App Review Information**:

- **Sign-in required:** desmarcado. La app no tiene cuentas.
- **Contact information:** nombre, teléfono con código de país y `soporte@balosky.com`.
- **Notes:** pegá el bloque de abajo **tal cual**. Tiene 3846 caracteres, y el límite del
  campo es 4000. Antes, reemplazá `<VIDEO_URL>` por el link del video y, si cambiaste el
  nombre de la app, «Remote Duo» por el nombre nuevo.
- **Attachment:** podés subir el mismo video ahí, además del link.

El texto está en inglés porque App Review trabaja en inglés. Los nombres de los botones
quedan en español, con la traducción entre paréntesis, porque la interfaz está en español.

---

## Texto para pegar

```
Remote Duo is a general-purpose remote desktop client for the user's OWN Mac. It mirrors the Mac's entire screen and sends mouse/keyboard input to it. It is a generic mirror of the host device, not of specific software (guideline 4.2.7): every app the user sees runs and renders on their Mac. The UI is in Spanish; button names below are in Spanish with English in parentheses.

COMPANION MAC APP (required, free)
The iOS app needs our free Mac app, which captures the screen and applies the input. It is Developer ID signed and notarized:
https://balosky.com/remoteduo
The iOS app explains this on first launch and links to it from the onboarding, from the connect screen ("¿No aparece tu Mac?") and from Help and About.

HOW TO TEST
1. On a Mac with macOS 14 or later, download the DMG from the link above, drag the app to Applications and open it. A display icon appears in the menu bar and a window opens.
2. In that window, click "Permitir" (Allow) for "Grabación de pantalla" (Screen Recording) and for "Accesibilidad" (Accessibility), and enable the app in System Settings. After Screen Recording, click "Reabrir" (Relaunch): macOS applies it only after a relaunch.
3. Put an iPhone or iPad (iOS 17+) on the same Wi-Fi network as the Mac and open the app. Tap "Empezar" (Start) and allow Local Network access when iOS asks.
4. Pair, either way:
   a) QR: in the Mac window click "Mostrar código" (Show code) and point the iPhone's Camera app at the QR code. It opens the app and connects.
   b) List: on the iPhone, tap your Mac under "En esta red Wi-Fi" (On this Wi-Fi network) and type the 12-character code shown on the Mac.
5. The first time, the Mac shows "«device» quiere controlar este Mac" (wants to control this Mac). Click "Permitir" (Allow). The device then appears under "Dispositivos aprobados" (Approved devices), where "Quitar" (Remove) revokes it.
6. The Mac's screen appears on the iPhone. Drag one finger to move the pointer, tap to click.

FEATURES AND WHERE TO FIND THEM (no hidden features)
Bottom toolbar while connected:
- Keyboard button: iOS keyboard; typing goes to the Mac.
- Microphone: "Habla para escribir" (speak to type) with Apple's Speech framework; the text is sent only when you tap "Enviar" (Send).
- Hand button: trackpad mode / touch mode.
- Laptop button: "Modo notebook" (Mac screen on top, keyboard and trackpad below).
- Split button: "Mitad y mitad" (half Mac, half file panel to drag files both ways; "+" menu sends photos, files and clipboard).
- ⌘ menu: Mac shortcuts, Mission Control, desktops, clipboard to/from the Mac, F1-F12, help.
- Magnifier: reset zoom (pinch to zoom).
- "?": help with every gesture.
- Chevron: extra keys (⌘ ⌥ ⌃ ⇧ esc tab, arrows, fn).
- X: disconnect.
Gestures: 2-finger tap = right click, 2-finger drag = scroll, 3-finger swipes = Mission Control and desktops.
Connect screen: Mac list (Bonjour), manual address, pairing code, quality (Ahorro/Normal/Alta), "Olvidar datos" (forget data), Help and About (privacy policy and support links).
Files received from the Mac go to the app's tray, also visible in Files > On My iPhone.
If the connection drops while the app is open, it reconnects automatically (up to 3 tries).
Foldable-specific automatic layout detection is disabled in this build; both layouts are opened only with the buttons above.

NETWORK AND PRIVACY
Devices connect directly over the local network. There are no servers of ours, no accounts, no analytics and no ads; App Privacy is "Data Not Collected". Use away from home works only through the user's own VPN (for example Tailscale); we run no relay. The connection is TLS 1.2 with a pre-shared key derived from the pairing code (Apple's Network framework and CommonCrypto only), plus per-device approval on the Mac.

DEMO VIDEO (physical iPhone and Mac)
<VIDEO_URL>

Contact: soporte@balosky.com
```

---

## Video de demostración (para App Review)

Grabalo con el **iPhone real** (grabación de pantalla de iOS) y, en paralelo, el Mac con
otra cámara o con *Captura de pantalla › Grabar*. Lo ideal es editarlo en pantalla
dividida: iPhone a un lado, Mac al otro. Entre 2 y 4 minutos, sin cortes en la vinculación.
Subilo a un link que no venza (YouTube «No listado», iCloud Drive o tu sitio).

1. **Mac limpio:** abrir `balosky.com/remoteduo` en Safari, descargar el DMG, arrastrar
   la app a Aplicaciones y abrirla. Se ve el ícono en la barra de menú y la ventana.
2. **Permisos en el Mac:** Permitir Grabación de pantalla, activarla en Ajustes, tocar
   Reabrir. Permitir Accesibilidad. Los dos quedan en verde.
3. **Primer arranque en el iPhone:** la introducción que explica que hace falta la app
   del Mac (mostrar el botón «Mandar el link al Mac»), Empezar y aceptar Red local.
4. **Vinculación por QR:** en el Mac, Mostrar código. En el iPhone, abrir la app Cámara,
   escanear el QR y tocar el aviso. Se abre la app.
5. **Aprobación:** en el iPhone, «Aceptá la conexión en tu Mac». En el Mac, el aviso
   «… quiere controlar este Mac» → Permitir. Aparece la pantalla del Mac en el iPhone.
6. **Uso básico:** mover el puntero, clic, doble clic, clic derecho con 2 dedos, scroll,
   pellizcar para hacer zoom y restablecer el zoom.
7. **Gestos de 3 dedos:** Mission Control y cambiar de escritorio.
8. **Teclado:** abrir el teclado y escribir en Notas. Usar ⌘ fijo + c y menú ⌘ › Pegar.
9. **Habla para escribir:** micrófono, dictar una frase, Enviar. Aparece en Notas.
10. **Modo notebook:** botón de la notebook. Usar el teclado y el trackpad de abajo.
    Salir del modo.
11. **Mitad y mitad:** botón de pantalla partida. Arrastrar una foto de la bandeja a una
    carpeta del Finder (cae ahí). Arrastrar un archivo del Finder al panel del iPhone
    (llega a la bandeja). Menú + › Traer lo copiado en el Mac.
12. **Bandeja en Archivos:** abrir la app Archivos › En mi iPhone › la app › Bandeja.
13. **Reconexión:** apagar y prender el Wi‑Fi del Mac. Aparece «Reconectando…» y vuelve solo.
14. **Vinculación por lista y código:** desconectar (X › Desconectar), elegir el Mac en la
    lista y escribir el código de 12 caracteres. Como ya está aprobado, entra directo.
15. **Revocar:** en el Mac, Dispositivos aprobados › Quitar. El iPhone se desconecta.
16. **Ayuda y Acerca de:** mostrar la ayuda (?) y Acerca de, con los links de privacidad y
    soporte.
17. *(Opcional)* **Tailscale:** con datos móviles y Tailscale activo, conectarse por la
    IP 100.x.

Mostrá siempre contenido propio en el Mac (sin logos de terceros ni datos personales).

---

## Si App Review pregunta…

- **«La app necesita otra app» (2.1 / 4.2.3):** como cualquier cliente de escritorio
  remoto, el Mac necesita un componente que capture la pantalla. Es gratis, está
  notarizado, se explica en el primer arranque y se enlaza desde varias pantallas.
  Mandá de nuevo el link y el video.
- **«4.2.7: tiene que funcionar solo en la red local»:** esa condición aplica a las apps
  que reflejan software o servicios específicos. Esta app refleja la pantalla completa del
  Mac del usuario (espejo genérico). El acceso remoto pasa por la VPN del propio usuario,
  sin servidores nuestros.
- **Clasificación por edad: «Unrestricted Web Access» (2.3.6):** respondé (en inglés) algo
  así: *"The app contains no browser or web view. It only renders the screen of the user's
  own Mac, which the user pairs with a code and approves on that Mac. This matches other
  remote-desktop clients rated 4+."* Si insisten, cambiá la respuesta a *Yes* en App Store
  Connect (no hay que tocar el código).
- **«No pudimos conectar»:** pedí detalles (versión de macOS, si aceptaron Red local en
  iOS, si la red de prueba aísla clientes) y ofrecé una videollamada para hacer la
  demostración en vivo.
