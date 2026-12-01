# Metadatos para App Store Connect

Textos listos para pegar en App Store Connect. Los conteos de caracteres y de bytes
se calcularon con un script (UTF‑8: `á`, `ñ` y `⌘` ocupan más de un byte).
Si cambiás un texto, volvé a contar con:

```sh
python3 -c 'import sys; s=sys.argv[1]; print(len(s), "caracteres,", len(s.encode()), "bytes")' "texto"
```

Límites de App Store Connect: nombre 30, subtítulo 30, texto promocional 170,
descripción 4000, palabras clave 100 bytes.

**Producto:** Gemelo, solo para iPhone en la 1.0 (sin iPad). Descarga gratis con compras
dentro de la app (Gemelo Pro: suscripción anual con 7 días de prueba gratis, o compra de
por vida). La app para Mac es gratis y se baja de balosky.com/gemelo.

**Idiomas.** La interfaz de la app está solo en español (voseo rioplatense). Por eso:

- **Idioma principal:** Español (México). Es la ficha que ven Argentina y el resto de
  Latinoamérica. Va con voseo, igual que la app, para que la tienda y la app hablen igual.
- **Español (España):** la misma ficha en tuteo (más abajo).
- **Inglés (EE. UU.):** opcional. Si la agregás, la descripción ya aclara que la app está
  en español. Si no, el App Store muestra la ficha en español en todos los países.

---

## 1. Nombre

**Gemelo** (6 caracteres). Es la decisión final. Reservalo creando la app en App Store
Connect (Apps › + › Nueva app) antes de archivar. Antes, buscalo en el App Store y hacé
una búsqueda rápida de marcas en INPI (Argentina) y USPTO.

Si App Store Connect dice que el nombre ya está en uso, estas variantes mantienen la
marca (el nombre visible en el iPhone, `APP_DISPLAY_NAME`, sigue siendo «Gemelo»):

| Opción | Caracteres |
|---|---|
| Gemelo: escritorio remoto | 25 |
| Gemelo Remoto | 13 |
| Gemelo de Balosky | 17 |

Reglas: nada de «iPhone», «iPad», «Mac», «Duo» ni íconos con dispositivos de Apple en el
nombre ni en el ícono. En el subtítulo y la descripción, «Mac» e «iPhone» van solo para
decir con qué funciona, nunca adelante del nombre. El nombre visible sale de
`APP_DISPLAY_NAME` en `project.yml` (la app lo toma de ahí con `AppInfo.name`) y de la
constante `APP_NAME` de las páginas de `docs/`.

*Nota histórica: el nombre de trabajo era «Remote Duo». Se descartó por el parecido con
la app «Duo Remote» y con el iPhone Duo de Apple.*

---

## 2. Español (México): idioma principal, con voseo

### Subtítulo (máx. 30)

| Texto | Caracteres | Comentario |
|---|---|---|
| **Escritorio remoto para tu Mac** (recomendado) | 29 | «Gemelo» no dice qué hace la app: este subtítulo pone «escritorio remoto» en la búsqueda. Va con las palabras clave A. |
| Tu Mac en el bolsillo | 21 | El de la marca, más lindo pero sin palabras de búsqueda. Si lo elegís, usá las palabras clave B. |
| Tu Mac, con trackpad y teclado | 30 | Alternativa descriptiva. Va con las palabras clave A. |

### Texto promocional (máx. 170)

> Plan anual con 7 días gratis para nuevos suscriptores. Escaneá el QR de tu Mac con la cámara y listo: cada dispositivo se aprueba en el Mac y todo viaja cifrado.

144 caracteres. Se puede cambiar en cualquier momento sin enviar una versión nueva.

### Descripción (máx. 4000)

```
Gemelo pone tu Mac en tu mano. Ves su pantalla en vivo desde el iPhone y lo manejás con trackpad, teclado, dictado y gestos, como si estuvieras sentado frente a él.

Necesitás un Mac con macOS 14 o posterior y la app gratuita Gemelo para Mac, que descargás en balosky.com/gemelo.

TU MAC, EN TU MANO
• Pantalla en vivo, fluida y nítida, con video por hardware de baja latencia.
• Trackpad como el de una notebook: mover, clic, doble clic, arrastrar, clic derecho y scroll con inercia.
• Gestos del Mac: Mission Control, App Exposé y cambiar de escritorio con tres dedos.
• Pellizcá para hacer zoom: la vista sigue al puntero.
• Modo táctil: tocás justo donde querés hacer clic.

ESCRIBÍ COMO EN EL MAC
• Teclado completo con ⌘ ⌥ ⌃ ⇧, esc, tab, flechas y F1–F12.
• Atajos a mano: Spotlight, cambiar de app, copiar, pegar, deshacer, captura de pantalla y más.
• Habla para escribir: dictá, mirá el texto en vivo y mandalo al Mac donde esté el cursor.
• Tildes, ñ y emojis salen bien con cualquier distribución de teclado.

MODO NOTEBOOK
Tocá el botón de la notebook y la pantalla se reparte: arriba, tu Mac; abajo, un teclado tipo notebook y un trackpad. En un iPhone plegable, como el iPhone Duo, se siente como una notebook chiquita.

MITAD Y MITAD: ARCHIVOS
• Mitad Mac, mitad iPhone: arrastrá fotos y archivos de un lado al otro.
• Soltá un archivo sobre la pantalla del Mac y cae justo ahí: una carpeta, el escritorio o un mail.
• Llevá un archivo del Finder a la bandeja del iPhone. Las carpetas llegan como .zip.
• Portapapeles en los dos sentidos: texto, imágenes y archivos.

CONECTARTE ES FÁCIL
• Escaneá el QR que muestra el Mac con la cámara y se conecta solo.
• O elegí tu Mac en la lista de tu red Wi‑Fi y escribí su código.
• Si se corta, se reconecta solo.
• Desde cualquier lugar, con tu propia VPN (por ejemplo, Tailscale).

SEGURO Y PRIVADO
• Conexión cifrada con TLS y un código de vinculación de 12 caracteres.
• Cada dispositivo nuevo se aprueba en el Mac, y lo podés quitar cuando quieras.
• Sin cuentas, sin servidores propios, sin publicidad y sin rastreo. No juntamos ningún dato.

CALIDAD A TU GUSTO
Ahorro, Normal o Alta. Si la red no da abasto, el Mac baja la calidad solo y la recupera cuando mejora.

GEMELO PRO
Gemelo se descarga gratis. Para conectarte a tu Mac necesitás Gemelo Pro:
• Suscripción anual, con 7 días de prueba gratis si es tu primera suscripción.
• De por vida: un solo pago, sin renovaciones.

El precio se muestra en la app, en tu moneda, antes de confirmar. El pago se cobra a tu cuenta de Apple al confirmar la compra o, si empezás con la prueba gratis, cuando la prueba termina. La suscripción se renueva sola cada año al precio vigente, salvo que la canceles al menos 24 horas antes de que termine el período actual (o la prueba); la renovación se cobra dentro de las 24 horas anteriores al final del período. Administrala o cancelala en Ajustes › tu nombre › Suscripciones. Si comprás la versión de por vida durante la prueba, cancelá la suscripción para que no se cobre.

Términos de uso (EULA): https://www.apple.com/legal/internet-services/itunes/dev/stdeula/
Política de privacidad: https://balosky.com/gemelo/privacidad

Requisitos: iPhone con iOS 17 o posterior; Mac con macOS 14 o posterior y la app gratuita Gemelo para Mac. En el Mac hay que dar permiso de Grabación de pantalla y de Accesibilidad. Se transmite la pantalla principal, sin audio. La app está en español.

Soporte: balosky.com/gemelo/soporte
```

3469 caracteres.

### Palabras clave (máx. 100 bytes)

**A** (con el subtítulo «Escritorio remoto para tu Mac» o «Tu Mac, con trackpad y teclado»):

```
control,trackpad,teclado,mouse,pantalla,archivos,dictado,portapapeles,notebook,acceso,distancia,vpn
```

99 caracteres, 99 bytes.

**B** (con el subtítulo «Tu Mac en el bolsillo»):

```
escritorio,remoto,control,trackpad,teclado,mouse,pantalla,archivos,dictado,portapapeles,acceso,vpn
```

98 caracteres, 98 bytes.

Sin espacios después de las comas. No repiten palabras del nombre ni del subtítulo
(«gemelo», «escritorio», «remoto», «Mac»…), porque esas ya las indexa Apple. Tampoco
llevan marcas de terceros ni «gratis».

---

## 3. Español (España): tuteo

### Subtítulo

**Escritorio remoto para tu Mac** (29 caracteres) o **Tu Mac en el bolsillo** (21): el mismo que elijas
para México.

### Texto promocional

> Plan anual con 7 días gratis para nuevos suscriptores. Escanea el QR de tu Mac con la cámara y listo: cada dispositivo se aprueba en el Mac y todo viaja cifrado.

145 caracteres.

### Descripción

```
Gemelo pone tu Mac en tu mano. Ves su pantalla en directo desde el iPhone y lo manejas con trackpad, teclado, dictado y gestos, como si estuvieras sentado delante.

Necesitas un Mac con macOS 14 o posterior y la app gratuita Gemelo para Mac, que descargas en balosky.com/gemelo.

TU MAC, EN TU MANO
• Pantalla en directo, fluida y nítida, con vídeo por hardware de baja latencia.
• Trackpad como el de un portátil: mover, clic, doble clic, arrastrar, clic derecho y scroll con inercia.
• Gestos del Mac: Mission Control, App Exposé y cambiar de escritorio con tres dedos.
• Pellizca para hacer zoom: la vista sigue al puntero.
• Modo táctil: tocas justo donde quieres hacer clic.

ESCRIBE COMO EN EL MAC
• Teclado completo con ⌘ ⌥ ⌃ ⇧, esc, tab, flechas y F1–F12.
• Atajos a mano: Spotlight, cambiar de app, copiar, pegar, deshacer, captura de pantalla y más.
• Habla para escribir: dicta, mira el texto en directo y envíalo al Mac donde esté el cursor.
• Tildes, ñ y emojis salen bien con cualquier distribución de teclado.

MODO PORTÁTIL
Toca el botón del portátil y la pantalla se reparte: arriba, tu Mac; abajo, un teclado de portátil y un trackpad. En un iPhone plegable, como el iPhone Duo, se siente como un portátil pequeño.

MITAD Y MITAD: ARCHIVOS
• Mitad Mac, mitad iPhone: arrastra fotos y archivos de un lado al otro.
• Suelta un archivo sobre la pantalla del Mac y cae justo ahí: una carpeta, el escritorio o un correo.
• Lleva un archivo del Finder a la bandeja del iPhone. Las carpetas llegan como .zip.
• Portapapeles en los dos sentidos: texto, imágenes y archivos.

CONECTARTE ES FÁCIL
• Escanea el QR que muestra el Mac con la cámara y se conecta solo.
• O elige tu Mac en la lista de tu red Wi‑Fi y escribe su código.
• Si se corta, se vuelve a conectar solo.
• Desde cualquier lugar, con tu propia VPN (por ejemplo, Tailscale).

SEGURO Y PRIVADO
• Conexión cifrada con TLS y un código de vinculación de 12 caracteres.
• Cada dispositivo nuevo se aprueba en el Mac, y puedes quitarlo cuando quieras.
• Sin cuentas, sin servidores propios, sin publicidad y sin rastreo. No recopilamos ningún dato.

CALIDAD A TU GUSTO
Ahorro, Normal o Alta. Si la red no da abasto, el Mac baja la calidad solo y la recupera cuando mejora.

GEMELO PRO
Gemelo se descarga gratis. Para conectarte a tu Mac necesitas Gemelo Pro:
• Suscripción anual, con 7 días de prueba gratis si es tu primera suscripción.
• De por vida: un solo pago, sin renovaciones.

El precio se muestra en la app, en tu moneda, antes de confirmar. El pago se carga a tu cuenta de Apple al confirmar la compra o, si empiezas con la prueba gratis, cuando la prueba termina. La suscripción se renueva sola cada año al precio vigente, salvo que la canceles al menos 24 horas antes de que termine el periodo actual (o la prueba); la renovación se cobra dentro de las 24 horas anteriores al final del periodo. Gestiónala o cancélala en Ajustes › tu nombre › Suscripciones. Si compras la versión de por vida durante la prueba, cancela la suscripción para que no se cobre.

Términos de uso (EULA): https://www.apple.com/legal/internet-services/itunes/dev/stdeula/
Política de privacidad: https://balosky.com/gemelo/privacidad

Requisitos: iPhone con iOS 17 o posterior; Mac con macOS 14 o posterior y la app gratuita Gemelo para Mac. En el Mac hay que dar permiso de Grabación de pantalla y de Accesibilidad. Se transmite la pantalla principal, sin audio. La app está en español (Argentina).

Soporte: balosky.com/gemelo/soporte
```

3493 caracteres.

Nota: dentro de la app el botón se llama «Modo notebook». En España, la ficha dice
«portátil», pero las capturas van a mostrar «notebook».

### Palabras clave

**A** (con «Escritorio remoto para tu Mac»):

```
control,trackpad,teclado,ratón,pantalla,archivos,dictado,portapapeles,portátil,acceso,distancia
```

95 caracteres, 97 bytes («ó» y «á» ocupan 2 bytes cada una).

**B** (con «Tu Mac en el bolsillo»):

```
escritorio,remoto,control,trackpad,teclado,ratón,pantalla,archivos,dictado,portapapeles,acceso
```

94 caracteres, 95 bytes.

---

## 4. English (U.S.) (optional)

### Subtitle (max. 30)

| Text | Characters |
|---|---|
| **Remote desktop for your Mac** (recommended, keywords A) | 27 |
| Your Mac in your pocket (keywords B) | 23 |

### Promotional text (max. 170)

> Annual plan with a 7-day free trial for new subscribers. Scan your Mac's QR code with the Camera and you're in: each device is approved on the Mac, all encrypted.

155 characters.

### Description (max. 4000)

```
Gemelo puts your Mac in your hand. See its screen live on your iPhone and drive it with a trackpad, keyboard, dictation and gestures, as if you were sitting in front of it.

Requires a Mac with macOS 14 or later and the free Gemelo for Mac companion app from balosky.com/gemelo. The app's interface is in Spanish.

YOUR MAC, IN YOUR HAND
• Live, smooth, sharp screen with low-latency hardware video.
• A laptop-style trackpad: move, click, double-click, drag, right-click and inertial scrolling.
• Mac gestures: Mission Control, App Exposé and switching desktops with three fingers.
• Pinch to zoom: the view follows the pointer.
• Touch mode: tap exactly where you want to click.

TYPE LIKE YOU'RE AT THE MAC
• Full keyboard with ⌘ ⌥ ⌃ ⇧, esc, tab, arrows and F1–F12.
• Handy shortcuts: Spotlight, app switcher, copy, paste, undo, screenshot and more.
• Speak to type: dictate, watch the text appear live and send it to wherever the cursor is.
• Accents and emoji come out right with any Mac keyboard layout.

LAPTOP MODE
Tap the laptop button and the screen splits: your Mac on top, a laptop-style keyboard and trackpad below. On a foldable iPhone such as iPhone Duo it feels like a tiny laptop.

HALF AND HALF: FILES
• Half Mac, half iPhone: drag photos and files from one side to the other.
• Drop a file on the Mac's screen and it lands right there: a folder, the desktop or an email.
• Drag a file from Finder to the iPhone's tray. Folders arrive as .zip.
• Two-way clipboard: text, images and files.

EASY TO CONNECT
• Scan the QR code on your Mac with the Camera app and it connects by itself.
• Or pick your Mac from the list on your Wi‑Fi network and type its code.
• If the connection drops, it reconnects automatically.
• From anywhere, through your own VPN (for example, Tailscale).

SECURE AND PRIVATE
• TLS-encrypted connection authenticated with a 12-character pairing code.
• Every new device must be approved on the Mac, and you can remove it at any time.
• No accounts, no servers of ours, no ads, no tracking. We collect no data.

QUALITY YOUR WAY
Saver, Normal or High (shown in the app as Ahorro, Normal and Alta). If the network can't keep up, the Mac lowers quality automatically and raises it again when things improve.

GEMELO PRO
Gemelo is a free download. Connecting to your Mac requires Gemelo Pro:
• Annual subscription, with a 7-day free trial for first-time subscribers.
• Lifetime: a single payment, no renewals.

The price is shown in the app, in your currency, before you confirm. Payment is charged to your Apple Account when you confirm the purchase or, if you start with the free trial, when the trial ends. The subscription renews automatically every year at the current price unless you cancel it at least 24 hours before the end of the current period (or the trial); renewal is charged within the 24 hours before the period ends. Manage or cancel it in Settings › your name › Subscriptions. If you buy Lifetime during the trial, cancel the subscription so you aren't charged.

Terms of Use (EULA): https://www.apple.com/legal/internet-services/itunes/dev/stdeula/
Privacy Policy: https://balosky.com/gemelo/privacy

Requirements: iPhone with iOS 17 or later; Mac with macOS 14 or later and the free Gemelo for Mac app. Screen Recording and Accessibility permissions must be granted on the Mac. Streams the main display, without audio.

Support: balosky.com/gemelo/soporte
```

3412 characters.

### Keywords (max. 100 bytes)

**A** (with «Remote desktop for your Mac»):

```
control,screen,mirror,trackpad,keyboard,mouse,access,files,clipboard,dictation,laptop,foldable,vpn
```

98 characters, 98 bytes.

**B** (with «Your Mac in your pocket»):

```
remote,desktop,control,screen,mirror,trackpad,keyboard,mouse,access,files,clipboard,dictation,vpn
```

97 characters, 97 bytes.

---

## 5. Conteos verificados

| Campo | Texto | Caracteres | Bytes UTF‑8 | Límite |
|---|---|---|---|---|
| Nombre | Gemelo | 6 | 6 | 30 |
| Nombre alt. | Gemelo: escritorio remoto | 25 | 25 | 30 |
| Nombre alt. | Gemelo Remoto | 13 | 13 | 30 |
| Nombre alt. | Gemelo de Balosky | 17 | 17 | 30 |
| Subtítulo ES | Escritorio remoto para tu Mac | 29 | 29 | 30 |
| Subtítulo ES alt. | Tu Mac en el bolsillo | 21 | 21 | 30 |
| Subtítulo ES alt. | Tu Mac, con trackpad y teclado | 30 | 30 | 30 |
| Subtitle EN | Remote desktop for your Mac | 27 | 27 | 30 |
| Subtitle EN alt. | Your Mac in your pocket | 23 | 23 | 30 |
| Promocional es‑MX | (arriba) | 161 | 164 | 170 caracteres |
| Promocional es‑ES | (arriba) | 161 | 163 | 170 caracteres |
| Promotional EN | (arriba) | 162 | 162 | 170 caracteres |
| Palabras clave es‑MX A | (arriba) | 99 | 99 | 100 bytes |
| Palabras clave es‑MX B | (arriba) | 98 | 98 | 100 bytes |
| Palabras clave es‑ES A | (arriba) | 95 | 97 | 100 bytes |
| Palabras clave es‑ES B | (arriba) | 94 | 95 | 100 bytes |
| Keywords EN A | (arriba) | 98 | 98 | 100 bytes |
| Keywords EN B | (arriba) | 97 | 97 | 100 bytes |
| Descripción es‑MX | (arriba) | 3469 | 3583 | 4000 caracteres |
| Descripción es‑ES | (arriba) | 3493 | 3593 | 4000 caracteres |
| Description EN | (arriba) | 3412 | 3473 | 4000 caracteres |

---

## 6. Categoría, precio, disponibilidad y URLs

- **Categoría principal:** Utilidades (Utilities).
- **Categoría secundaria:** Productividad (Productivity).
- **Precio de la app:** gratis (nivel 0). Se cobra con compras dentro de la app (sección 7).
  La app para Mac es gratis siempre y no vende nada.
- **Dispositivos:** solo iPhone en la 1.0 (`TARGETED_DEVICE_FAMILY = 1`). No hacen falta
  capturas de iPad.
- **Disponibilidad:** en *Pricing and Availability*, desmarcá **«iPhone and iPad Apps on
  Apple Silicon Macs»** (controlar un Mac desde el mismo Mac no tiene sentido) y
  **Apple Vision Pro** (no está probada).
- **URL de soporte:** https://balosky.com/gemelo/soporte
- **URL de marketing:** https://balosky.com/gemelo
- **URL de la política de privacidad:** https://balosky.com/gemelo/privacidad
  (en la ficha en inglés: https://balosky.com/gemelo/privacy)
- **Términos de uso (EULA):** el estándar de Apple,
  https://www.apple.com/legal/internet-services/itunes/dev/stdeula/. En *App Information › License Agreement*
  dejá el EULA estándar (no subas uno propio). Igual va el link en la descripción, porque
  Apple lo exige para las suscripciones con renovación automática.
- **Copyright:** `2026 Santiago Balosky`

---

## 7. Compras dentro de la app (Gemelo Pro)

Los precios se cargan **solo en App Store Connect**. La app los lee de StoreKit y los
muestra en la moneda de cada país: nunca escribas un precio en el código ni en las capturas.

| | Suscripción anual | De por vida |
|---|---|---|
| Tipo | Suscripción con renovación automática | No consumible |
| Product ID | `com.santiagobalosky.gemelo.annual` | `com.santiagobalosky.gemelo.lifetime` |
| Reference name (interno) | Gemelo Pro anual | Gemelo Pro de por vida |
| Grupo de suscripciones | **Gemelo Pro** (nivel 1) | — |
| Duración | 1 año | — |
| Precio sugerido (base EE. UU.) | USD 19,99 por año | USD 39,99, pago único |
| Oferta introductoria | Prueba gratis de **1 semana**, nuevos suscriptores, todos los países | — |
| Family Sharing | Decidilo antes de publicar (una vez activado no se puede desactivar) | Ídem |

El Product ID no se puede cambiar ni reutilizar nunca, aunque borres el producto: copialo
tal cual. Tiene que coincidir con el código y con `Gemelo.storekit`.

### Textos localizados

App Store Connect limita el nombre visible y la descripción de cada compra (mirá el
contador del formulario): los textos de abajo tienen como máximo 22 y 39 caracteres, así
que entran con margen. `iOS/Gemelo.storekit` (las compras de prueba de Xcode) trae textos
parecidos; lo que ve el usuario sale de App Store Connect. Si querés que coincidan,
copiá estos textos en el archivo (Xcode lo abre como un formulario).

| Producto | Idioma | Nombre visible | Car. | Descripción | Car. |
|---|---|---|---|---|---|
| Anual | Español (México) | Gemelo Pro anual | 16 | Controlá tu Mac. Se renueva cada año. | 37 |
| Anual | Español (España) | Gemelo Pro anual | 16 | Controla tu Mac. Se renueva cada año. | 37 |
| Anual | English (U.S.) | Gemelo Pro Annual | 17 | Control your Mac. Renews every year. | 36 |
| De por vida | Español (México) | Gemelo Pro de por vida | 22 | Un solo pago, para siempre. | 27 |
| De por vida | Español (España) | Gemelo Pro de por vida | 22 | Un solo pago, para siempre. | 27 |
| De por vida | English (U.S.) | Gemelo Pro Lifetime | 19 | Pay once, keep it forever. | 26 |

**Grupo de suscripciones, localización:** nombre visible «Gemelo Pro» en los tres idiomas;
en *App Name Display Options*, usá el nombre de la app («Gemelo»).

### Captura y notas para la revisión (por producto)

- **Review screenshot:** una captura del iPhone de la pantalla de compra (Gemelo Pro) con
  los dos productos, el precio, la prueba gratis, «Restaurar compras» y los links a
  Términos y Privacidad. Sacala con el build de la 1.0. Sirve la misma para los dos.
- **Review notes:** «Unlocks connecting to the user's Mac. The paywall appears the first
  time the user connects to a Mac. Without a Mac: tap "?" (top right of the home screen) >
  "Acerca de Gemelo" > "Probá Gemelo Pro gratis". Restore Purchases ("Restaurar compras")
  is on the paywall and in About. See the app's review notes.»

---

## 8. Clasificación por edad (cuestionario de App Store Connect)

Respondé **None / No** en todo:

| Pregunta | Respuesta |
|---|---|
| Parental Controls / Age Assurance | No |
| Unrestricted Web Access | **No.** La app no trae navegador: muestra la pantalla del Mac del propio usuario. Si App Review lo objeta, cambiá a *Yes* (la clasificación sube). |
| User-Generated Content | No |
| Messaging and Chat | No |
| Advertising | No |
| Profanity or Crude Humor | None |
| Horror/Fear Themes | None |
| Alcohol, Tobacco, or Drug Use or References | None |
| Mature or Suggestive Themes | None |
| Medical or Treatment Information | None |
| Health or Wellness Topics | No |
| Sexual Content or Nudity / Graphic Sexual Content and Nudity | None |
| Cartoon or Fantasy Violence / Realistic Violence / Prolonged Graphic or Sadistic Realistic Violence | None |
| Guns or Other Weapons | None |
| Simulated Gambling / Gambling / Contests / Loot Boxes | None / No |

Resultado esperado: **4+**. Las compras dentro de la app no cambian la clasificación (la
ficha muestra «Ofrece compras dentro de la app»).

---

## 9. Privacidad de la app (App Privacy)

- **¿Recopilás datos de esta app?** → **No, no recopilamos datos de esta app.**
  Resultado en la ficha: **«Datos no recopilados» / «Data Not Collected»**.
- Por qué: según la definición de Apple, «recopilar» es mandar datos fuera del dispositivo
  de modo que vos o terceros puedan acceder a ellos. Acá todo viaja solo entre los
  dispositivos del usuario (iPhone ↔ su Mac), sin servidores nuestros, sin analíticas ni
  SDK de terceros. El dictado lo procesa Apple con su framework Speech: nosotros no
  recibimos nada.
- **Compras:** las procesa Apple con StoreKit. La app verifica el derecho de uso en el
  iPhone, sin servidor propio, y no manda el historial de compras a ningún lado. Lo que
  Apple procesa para cobrar no lo declara el desarrollador. Si algún día se agrega un
  servidor que reciba las transacciones (por ejemplo, App Store Server Notifications), hay
  que declarar «Compras» (*Purchases*) y revisar esta respuesta.
- **Tracking:** No.
- El manifiesto `iOS/PrivacyInfo.xcprivacy` dice lo mismo: `NSPrivacyTracking = false`, sin
  dominios de rastreo y sin tipos de datos recopilados. Antes de subir, revisá el
  *Privacy Report* del archivo en el Organizer (ver checklist).

---

## 10. Cumplimiento de exportación (cifrado)

- El `Info.plist` de las dos apps ya tiene `ITSAppUsesNonExemptEncryption = NO`, así que
  App Store Connect no pregunta nada en cada build.
- Si alguna vez lo pregunta: **«¿Tu app usa cifrado?» → Sí**; tipo de algoritmos →
  **«Ninguno de los anteriores»**. La app solo usa el cifrado que trae el sistema operativo
  de Apple: TLS 1.2 con PSK de Network.framework, y PBKDF2 de CommonCrypto para derivar la
  clave del código de vinculación. No trae ninguna biblioteca criptográfica propia ni de
  terceros. Con eso queda exenta y no hace falta subir documentación (tampoco la
  declaración para Francia).
- La app del Mac se distribuye fuera del App Store con el mismo criterio.
- Esto no es asesoramiento legal. Si agregás cifrado propio o de terceros (por ejemplo,
  una biblioteca de Noise o libsodium), hay que revisar esta respuesta.

---

## 11. Capturas de pantalla

### Tamaños (solo iPhone)

| Dispositivo | Vertical | Horizontal | ¿Obligatorio? |
|---|---|---|---|
| iPhone 6,9" | 1320 × 2868 | 2868 × 1320 | Sí (App Store Connect escala al resto) |
| iPhone 6,3" | 1206 × 2622 | 2622 × 1206 | Recomendado (se ve mejor que el escalado) |
| iPhone plegable, pantalla interna | 2007 × 2853 | — | Opcional, solo si App Store Connect ofrece ese tamaño |
| iPhone plegable, pantalla externa | 1398 × 2034 | — | Opcional, solo si App Store Connect ofrece ese tamaño |

Sin iPad: la 1.0 es solo para iPhone. De 3 a 10 capturas por tamaño. Sacalas en un
dispositivo real o en el Simulador, conectado a un Mac real, en modo oscuro.

**Qué mostrar en el Mac:** un escritorio prolijo con apps de Apple (Finder, Notas,
Fotos, Pages) y contenido propio. Nada de logos o marcas de terceros, datos personales,
notificaciones ni contenido con derechos de otros. No muestres la detección automática del
pliegue: está desactivada (`IPHONE_DUO_APIS` apagado). Si mostrás la pantalla de Gemelo Pro,
que no se vea un precio fijo en el texto de la captura (cambia según el país).

### Lista de tomas (mismo orden para todos los tamaños)

| # | Toma | Texto (es) | Text (en) |
|---|---|---|---|
| 1 | Pantalla del Mac a pantalla completa en horizontal, con la barra de teclas abajo. | Tu Mac, en tu mano | Your Mac, in your hand |
| 2 | Modo notebook en vertical: Mac arriba, teclado y trackpad abajo. | Modo notebook: teclado y trackpad | Laptop mode: keyboard and trackpad |
| 3 | Mitad y mitad: arrastrando una foto de la bandeja sobre una carpeta del Finder. | Arrastrá archivos entre los dos | Drag files between them |
| 4 | Habla para escribir: el cartel «Escuchando…» con texto en vivo sobre Notas. | Hablá y se escribe en el Mac | Speak and it types on your Mac |
| 5 | Pantalla de conexión con el Mac en la lista, más un recorte de la ventana del Mac con el QR. | Escaneá el QR y listo | Scan the QR and you're in |
| 6 | Aviso «Aceptá la conexión en tu Mac» junto al cartel del Mac «… quiere controlar este Mac». | Vos decidís quién entra | You decide who gets in |
| 7 | En horizontal, con el Mac y el menú ⌘ de atajos abierto. | Atajos del Mac a un toque | Mac shortcuts in one tap |
| 8 (opcional) | Pantalla de Gemelo Pro con la prueba gratis. | Probalo 7 días gratis | Try it free for 7 days |

En el iPhone plegable, pantalla interna: tomas 2 y 3 (es donde más se luce). En la
externa: tomas 1 y 5.

### Video de vista previa (opcional)

Entre 15 y 30 segundos, grabado en el dispositivo: escanear el QR, aprobar en el Mac,
mover el puntero, modo notebook y arrastrar un archivo. Sin música con derechos de terceros.
