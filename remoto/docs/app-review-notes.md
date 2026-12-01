# Notas para App Review

Dónde va cada cosa en App Store Connect › la versión › **App Review Information**:

- **Sign-in required:** desmarcado. La app no tiene cuentas.
- **Contact information:** nombre, teléfono con código de país y `soporte@balosky.com`.
- **Notes:** pegá el bloque de abajo **tal cual**. Tiene 3882 caracteres (con el marcador
  `<VIDEO_URL>`), y el límite del campo es 4000. Antes, reemplazá `<VIDEO_URL>` por el
  link del video (un link de hasta unos 129 caracteres entra).
- **Attachment:** podés subir el mismo video ahí, además del link.
- **Compras dentro de la app:** las dos (`com.santiagobalosky.gemelo.annual` y
  `com.santiagobalosky.gemelo.lifetime`) van **en el mismo envío que el primer build**:
  en la página de la versión, sección *In-App Purchases and Subscriptions*, elegilas antes
  de tocar *Add for Review*. Cada una necesita su captura de revisión (la pantalla de
  Gemelo Pro) y sus notas (ver `appstore-metadata.md` §7).

El texto está en inglés porque App Review trabaja en inglés. Los nombres de los botones
quedan en español, con la traducción entre paréntesis, porque la interfaz está en español.

**Antes de pegarlo, confirmá con el build final** que la pantalla de Gemelo Pro aparece la
primera vez que tocás conectar (o confirmás un QR), antes de la aprobación en el Mac; que
tiene «Restaurar compras» (también está en Acerca de, que se abre con «?» › «Acerca de Gemelo») y los links a Términos de uso y a
Privacidad; y que los nombres de los botones citados coinciden con la app.

---

## Texto para pegar

```
Gemelo is a general-purpose remote desktop client for the user's OWN Mac. It mirrors the Mac's entire screen and sends mouse/keyboard input to it. It is a generic mirror of the host device, not of specific software (guideline 4.2.7). The UI is in Spanish; button names below are in Spanish with English in parentheses. iPhone only.

COMPANION MAC APP (required, free)
The iOS app needs our free Mac app, which captures the screen and applies the input. It is Developer ID signed and notarized. Direct DMG download:
https://balosky.com/gemelo/descargar
The iOS app explains this on first launch and in Help.

IN-APP PURCHASES (Gemelo Pro)
The app is free to download. Connecting to a Mac requires Gemelo Pro:
- com.santiagobalosky.gemelo.annual: auto-renewable yearly subscription (group "Gemelo Pro") with a 7-day free trial (introductory offer, new subscribers).
- com.santiagobalosky.gemelo.lifetime: one-time non-consumable.
The paywall appears the first time you connect to a Mac (step 5). Without a Mac: tap "?" (Ayuda/Help, top right of the home screen) > "Acerca de Gemelo" (About) > "Probá Gemelo Pro gratis" (Try Gemelo Pro free). Sandbox purchases work. "Restaurar compras" (Restore Purchases) is on the paywall and in About. Prices and entitlement come from StoreKit, on-device. The paywall links Terms of Use (standard EULA) and Privacy Policy.

HOW TO TEST
1. On a Mac with macOS 14+, download the DMG above, drag the app to Applications and open it.
2. In the app's window, click "Permitir" (Allow) for "Grabación de pantalla" (Screen Recording) and "Accesibilidad" (Accessibility), and enable the app in System Settings. After Screen Recording, click "Reabrir" (Relaunch).
3. Put the iPhone (iOS 17+) on the same Wi-Fi as the Mac and open the app. Tap "Empezar" (Start) and allow Local Network access.
4. Pair, either way:
   a) QR: in the Mac window click "Mostrar código" (Show code) and point the iPhone's Camera at the QR code. It opens the app; confirm the connection.
   b) List: tap your Mac under "En esta red Wi-Fi" (On this Wi-Fi network) and type the 12-character code shown on the Mac.
5. The Gemelo Pro paywall appears: start the 7-day free trial or buy Lifetime with the Sandbox account. The connection then continues.
6. The first time, the Mac shows "«device» quiere controlar este Mac" (wants to control this Mac). Click "Permitir" (Allow). The device then appears under "Dispositivos aprobados" (Approved devices); "Quitar" (Remove) revokes it.
7. The Mac's screen appears on the iPhone. Drag to move the pointer, tap to click.

FEATURES (no hidden features)
Bottom toolbar: keyboard; microphone ("Habla para escribir", speak to type, Apple Speech; text is sent only on "Enviar"); hand (trackpad/touch mode); laptop ("Modo notebook": Mac on top, keyboard and trackpad below); split ("Mitad y mitad": half Mac, half file panel to drag files both ways); ⌘ menu (shortcuts, Mission Control, desktops, clipboard, F1-F12); magnifier (reset zoom); "?" (help); chevron (extra keys); X (disconnect).
Gestures: 2-finger tap = right click, 2-finger drag = scroll, pinch = zoom, 3-finger swipes = Mission Control and desktops.
Files received from the Mac go to the app's tray, also visible in Files > On My iPhone. If the connection drops, it reconnects automatically.
Foldable automatic layout detection is disabled in this build; both layouts open only with the buttons above.

NETWORK AND PRIVACY
Devices connect directly over the local network. No servers of ours, no accounts, no analytics, no ads; App Privacy is "Data Not Collected". Use away from home works only through the user's own VPN (e.g. Tailscale); we run no relay. TLS 1.2 with a pre-shared key derived from the pairing code (Apple's Network framework and CommonCrypto only), plus per-device approval on the Mac.

DEMO VIDEO (physical iPhone and Mac)
<VIDEO_URL>

Contact: soporte@balosky.com
```

---

## Video de demostración (para App Review)

Grabalo con el **iPhone real** (grabación de pantalla de iOS) y, en paralelo, el Mac con
otra cámara o con *Captura de pantalla › Grabar*. Lo ideal es editarlo en pantalla
dividida: iPhone a un lado, Mac al otro. Entre 2 y 4 minutos, sin cortes en la vinculación.
Subilo a un link que no venza (YouTube «No listado», iCloud Drive o tu sitio). Grabalo con
un build de TestFlight o de Xcode y una cuenta Sandbox, para que se vea la compra de prueba.

1. **Mac limpio:** abrir `balosky.com/gemelo` en Safari, tocar «Descargar para Mac» (baja
   `Gemelo.dmg` desde `/gemelo/descargar`), arrastrar la app a Aplicaciones y abrirla. Se
   ve el ícono en la barra de menú y la ventana.
2. **Permisos en el Mac:** Permitir Grabación de pantalla, activarla en Ajustes, tocar
   Reabrir. Permitir Accesibilidad. Los dos quedan en verde.
3. **Primer arranque en el iPhone:** la introducción que explica que hace falta la app
   del Mac (mostrar el botón «Mandar el link al Mac»), Empezar y aceptar Red local.
4. **Vinculación por QR:** en el Mac, Mostrar código. En el iPhone, abrir la app Cámara,
   escanear el QR y tocar el aviso. Se abre Gemelo y pide confirmar la conexión.
5. **Gemelo Pro:** aparece la pantalla de compra. Mostrar los dos productos con su precio,
   los links a Términos y Privacidad, y empezar la prueba gratis de 7 días con la cuenta
   Sandbox. La conexión sigue sola.
6. **Aprobación:** en el iPhone, «Aceptá la conexión en tu Mac». En el Mac, el aviso
   «… quiere controlar este Mac» → Permitir. Aparece la pantalla del Mac en el iPhone.
7. **Uso básico:** mover el puntero, clic, doble clic, clic derecho con 2 dedos, scroll,
   pellizcar para hacer zoom y restablecer el zoom.
8. **Gestos de 3 dedos:** Mission Control y cambiar de escritorio.
9. **Teclado:** abrir el teclado y escribir en Notas. Usar ⌘ fijo + c y menú ⌘ › Pegar.
10. **Habla para escribir:** micrófono, dictar una frase, Enviar. Aparece en Notas.
11. **Modo notebook:** botón de la notebook. Usar el teclado y el trackpad de abajo.
    Salir del modo.
12. **Mitad y mitad:** botón de pantalla partida. Arrastrar una foto de la bandeja a una
    carpeta del Finder (cae ahí). Arrastrar un archivo del Finder al panel del iPhone
    (llega a la bandeja). Menú + › Traer lo copiado en el Mac.
13. **Bandeja en Archivos:** abrir la app Archivos › En mi iPhone › Gemelo › Bandeja.
14. **Reconexión:** apagar y prender el Wi‑Fi del Mac. Aparece «Reconectando…» y vuelve solo.
15. **Vinculación por lista y código:** desconectar (X › Desconectar), elegir el Mac en la
    lista y escribir el código de 12 caracteres. Como ya está aprobado, entra directo.
16. **Revocar:** en el Mac, Dispositivos aprobados › Quitar. El iPhone se desconecta.
17. **Restaurar compras:** borrar y reinstalar la app (o usar otro iPhone con la misma
    cuenta Sandbox), tocar «Restaurar compras» en Acerca de (o en la pantalla de Gemelo
    Pro al conectarse) y seguir sin pagar de nuevo.
18. **Ayuda y Acerca de:** mostrar la ayuda (?) y Acerca de, con los links de privacidad y
    soporte.
19. *(Opcional)* **Tailscale:** con datos móviles y Tailscale activo, conectarse por la
    IP 100.x.

Mostrá siempre contenido propio en el Mac (sin logos de terceros ni datos personales).

---

## Si App Review pregunta…

- **«La app necesita otra app» (2.1 / 4.2.3):** como cualquier cliente de escritorio
  remoto, el Mac necesita un componente que capture la pantalla. Es gratis, está
  notarizado, se explica en el primer arranque y se enlaza desde varias pantallas.
  Mandá de nuevo el link (`https://balosky.com/gemelo/descargar`) y el video.
- **«No pudimos probar la compra» / «el paywall no aparece» (2.1):** pedí que usen una
  cuenta Sandbox (las compras en revisión no se cobran) y recordales que la pantalla de
  Gemelo Pro aparece la primera vez que se conectan a un Mac (paso 5 de las notas), antes
  de la aprobación en el Mac. Sin un Mac: «?» (Ayuda, arriba a la derecha) › «Acerca de
  Gemelo» › «Probá Gemelo Pro gratis» (o «Ver planes de Gemelo Pro» si la cuenta ya usó
  la prueba).
  Confirmá que las compras estén en *Waiting for Review* junto con el build y que el
  *Paid Apps Agreement* esté activo: sin eso, StoreKit no devuelve los productos.
- **«3.1.2: faltan datos de la suscripción»:** la pantalla de compra tiene que mostrar el
  nombre, la duración (1 año), el precio de cada producto, que la prueba es de 7 días y qué
  se cobra al terminar, más los links funcionales a Términos de uso (EULA estándar de
  Apple: https://www.apple.com/legal/internet-services/itunes/dev/stdeula/) y a la política
  de privacidad. La descripción de la ficha también los tiene. Si falta algo en la app, se
  corrige en el código y se vuelve a subir.
- **«3.1.1: la app del Mac desbloquea funciones»:** no. La app del Mac es gratis, no vende
  nada y no tiene links de compra. Lo único que se cobra es Gemelo Pro, dentro de la app
  de iOS, con compras de Apple.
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
