# Metadatos para App Store Connect

Textos listos para pegar en App Store Connect. Los conteos de caracteres y de bytes
se calcularon con un script (UTF‑8: `á`, `ñ` y `⌘` ocupan más de un byte).
Si cambiás un texto, volvé a contar con:

```sh
python3 -c 'import sys; s=sys.argv[1]; print(len(s), "caracteres,", len(s.encode()), "bytes")' "texto"
```

Límites de App Store Connect: nombre 30, subtítulo 30, texto promocional 170,
descripción 4000, palabras clave 100 bytes.

**Idiomas.** La interfaz de la app está solo en español (voseo rioplatense). Por eso:

- **Idioma principal:** Español (México). Es la ficha que ven Argentina y el resto de
  Latinoamérica. Va con voseo, igual que la app, para que la tienda y la app hablen igual.
- **Español (España):** la misma ficha en tuteo (más abajo).
- **Inglés (EE. UU.):** opcional. Si la agregás, la descripción ya aclara que la app está
  en español. Si no, el App Store muestra la ficha en español en todos los países.

---

## 1. Nombre

Primero reservá el nombre en App Store Connect (Apps › + › Nueva app). Antes, buscalo en
el App Store y hacé una búsqueda rápida de marcas en INPI (Argentina) y USPTO.

| Opción | Caracteres | Comentario |
|---|---|---|
| **Remote Duo** | 10 | El actual. Es parecido a la app existente «Duo Remote» y al nombre del iPhone Duo de Apple: puede tener problemas de disponibilidad o de revisión. |
| Remoto: tu Mac a mano | 21 | En español, sin marcas de terceros adelante. |
| Balosky Remote | 14 | Usa tu marca, así que es el más fácil de registrar y defender. |
| Remoto Escritorio | 17 | Es descriptivo, pero cuesta más defenderlo como marca. |

Reglas: nada de «iPhone», «iPad», «Duo» de Apple ni íconos con dispositivos de Apple en
el nombre, el subtítulo o el ícono. Si cambiás el nombre, cambiá `APP_DISPLAY_NAME` en
`project.yml` (la app lo toma de ahí con `AppInfo.name`) y la constante `APP_NAME` de las
páginas de `docs/`.

---

## 2. Español (México): idioma principal, con voseo

### Subtítulo (máx. 30)

| Texto | Caracteres |
|---|---|
| **Escritorio remoto para tu Mac** (recomendado) | 29 |
| Tu Mac, con trackpad y teclado | 30 |
| Manejá tu Mac desde acá | 23 |

### Texto promocional (máx. 170)

> Vinculá en un segundo: escaneá el QR que muestra tu Mac con la cámara y listo. Cada dispositivo nuevo se aprueba en el Mac. Todo viaja cifrado entre tus equipos.

161 caracteres.

### Descripción (máx. 4000)

```
Necesitás un Mac con macOS 14 o posterior y la app gratuita para Mac, que descargás en balosky.com/remoteduo.

Controlá tu propio Mac desde el iPhone o el iPad. Ves su pantalla en vivo y lo manejás con trackpad, teclado, dictado y gestos, como si estuvieras sentado frente a él.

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

Requisitos: iPhone o iPad con iOS 17 o posterior; Mac con macOS 14 o posterior y la app gratuita para Mac. En el Mac hay que dar permiso de Grabación de pantalla y de Accesibilidad. Se transmite la pantalla principal, sin audio. La app está en español.

Soporte: balosky.com/remoteduo/soporte
```

2520 caracteres.

### Palabras clave (máx. 100 bytes)

```
control,trackpad,teclado,mouse,pantalla,archivos,dictado,portapapeles,notebook,acceso,distancia,vpn
```

99 caracteres, 99 bytes. Sin espacios después de las comas. No repiten palabras del nombre ni del subtítulo
(«remote», «duo», «escritorio», «remoto», «Mac»), porque esas ya las indexa Apple.

---

## 3. Español (España): tuteo

### Subtítulo

**Escritorio remoto para tu Mac**: 29 caracteres (el mismo).

### Texto promocional

> Vincula en un segundo: escanea el QR que muestra tu Mac con la cámara y listo. Cada dispositivo nuevo se aprueba en el Mac. Todo viaja cifrado entre tus equipos.

161 caracteres.

### Descripción

```
Necesitas un Mac con macOS 14 o posterior y la app gratuita para Mac, que descargas en balosky.com/remoteduo.

Controla tu propio Mac desde el iPhone o el iPad. Ves su pantalla en directo y lo manejas con trackpad, teclado, dictado y gestos, como si estuvieras sentado delante.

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

Requisitos: iPhone o iPad con iOS 17 o posterior; Mac con macOS 14 o posterior y la app gratuita para Mac. En el Mac hay que dar permiso de Grabación de pantalla y de Accesibilidad. Se transmite la pantalla principal, sin audio. La app está en español (Argentina).

Soporte: balosky.com/remoteduo/soporte
```

Nota: dentro de la app el botón se llama «Modo notebook». En España, la ficha dice
«portátil», pero las capturas van a mostrar «notebook».

### Palabras clave

```
control,trackpad,teclado,ratón,pantalla,archivos,dictado,portapapeles,portátil,acceso,distancia
```

95 caracteres, 97 bytes («ó» y «á» ocupan 2 bytes cada una).

---

## 4. English (U.S.) (optional)

### Subtitle (max. 30)

| Text | Characters |
|---|---|
| **Remote desktop for your Mac** (recommended) | 27 |
| Your Mac, with trackpad & keys | 30 |

### Promotional text (max. 170)

> Pair in a second: point your camera at the QR code on your Mac and you're in. Every new device must be approved on the Mac, and everything stays encrypted between them.

168 characters.

### Description (max. 4000)

```
Requires a Mac with macOS 14 or later and the free Mac companion app from balosky.com/remoteduo. The app's interface is in Spanish.

Control your own Mac from your iPhone or iPad. See its screen live and drive it with a trackpad, keyboard, dictation and gestures, as if you were sitting in front of it.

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

Requirements: iPhone or iPad with iOS 17 or later; Mac with macOS 14 or later and the free Mac app. Screen Recording and Accessibility permissions must be granted on the Mac. Streams the main display, without audio.

Support: balosky.com/remoteduo/soporte
```

### Keywords (max. 100 bytes)

```
control,screen,mirror,trackpad,keyboard,mouse,access,files,clipboard,dictation,laptop,foldable,vpn
```

98 characters, 98 bytes.

---

## 5. Conteos verificados

| Campo | Texto | Caracteres | Bytes UTF‑8 | Límite |
|---|---|---|---|---|
| Subtítulo ES | Escritorio remoto para tu Mac | 29 | 29 | 30 |
| Subtítulo ES alt. | Tu Mac, con trackpad y teclado | 30 | 30 | 30 |
| Subtítulo ES alt. | Manejá tu Mac desde acá | 23 | 25 | 30 |
| Subtitle EN | Remote desktop for your Mac | 27 | 27 | 30 |
| Subtitle EN alt. | Your Mac, with trackpad & keys | 30 | 30 | 30 |
| Promocional es‑MX | (arriba) | 161 | 164 | 170 caracteres |
| Promocional es‑ES | (arriba) | 161 | 162 | 170 caracteres |
| Promotional EN | (arriba) | 168 | 168 | 170 caracteres |
| Palabras clave es‑MX | (arriba) | 99 | 99 | 100 bytes |
| Palabras clave es‑ES | (arriba) | 95 | 97 | 100 bytes |
| Keywords EN | (arriba) | 98 | 98 | 100 bytes |
| Descripción es‑MX | (arriba) | 2521 | 2612 | 4000 caracteres |
| Descripción es‑ES | (arriba) | 2546 | 2626 | 4000 caracteres |
| Description EN | (arriba) | 2490 | 2543 | 4000 caracteres |

---

## 6. Categoría, precio y disponibilidad

- **Categoría principal:** Utilidades (Utilities).
- **Categoría secundaria:** Productividad (Productivity).
- **Precio:** decisión pendiente (ver `release-checklist.md`). La app para Mac es gratis siempre.
- **Disponibilidad:** en *Pricing and Availability*, desmarcá **«iPhone and iPad Apps on
  Apple Silicon Macs»** (controlar un Mac desde el mismo Mac no tiene sentido) y
  **Apple Vision Pro** (no está probada).
- **URL de soporte:** https://balosky.com/remoteduo/soporte
- **URL de marketing:** https://balosky.com/remoteduo
- **URL de la política de privacidad:** https://balosky.com/remoteduo/privacidad
  (en la ficha en inglés: https://balosky.com/remoteduo/privacy)
- **Copyright:** `2026 Santiago Balosky`

---

## 7. Clasificación por edad (cuestionario de App Store Connect)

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

Resultado esperado: **4+**.

---

## 8. Privacidad de la app (App Privacy)

- **¿Recopilás datos de esta app?** → **No, no recopilamos datos de esta app.**
  Resultado en la ficha: **«Datos no recopilados» / «Data Not Collected»**.
- Por qué: según la definición de Apple, «recopilar» es mandar datos fuera del dispositivo
  de modo que vos o terceros puedan acceder a ellos. Acá todo viaja solo entre los
  dispositivos del usuario (iPhone/iPad ↔ su Mac), sin servidores nuestros, sin
  analíticas ni SDK de terceros. El dictado lo procesa Apple con su framework Speech:
  nosotros no recibimos nada.
- **Tracking:** No.
- El manifiesto `iOS/PrivacyInfo.xcprivacy` dice lo mismo: `NSPrivacyTracking = false`, sin
  dominios de rastreo y sin tipos de datos recopilados. Antes de subir, revisá el
  *Privacy Report* del archivo en el Organizer (ver checklist).

---

## 9. Cumplimiento de exportación (cifrado)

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

## 10. Capturas de pantalla

### Tamaños

| Dispositivo | Vertical | Horizontal | ¿Obligatorio? |
|---|---|---|---|
| iPhone 6,9" | 1320 × 2868 | 2868 × 1320 | Sí (App Store Connect escala al resto) |
| iPhone 6,3" | 1206 × 2622 | 2622 × 1206 | Opcional (se ve mejor que el escalado) |
| iPad 13" | 2064 × 2752 | 2752 × 2064 | Sí (la app corre en iPad) |
| iPhone Duo, pantalla interna | 2007 × 2853 | — | Solo cuando App Store Connect ofrezca ese tamaño |
| iPhone Duo, pantalla externa | 1398 × 2034 | — | Solo cuando App Store Connect ofrezca ese tamaño |

De 3 a 10 capturas por tamaño. Sacalas en un dispositivo real o en el Simulador, conectado
a un Mac real, en modo oscuro.

**Qué mostrar en el Mac:** un escritorio prolijo con apps de Apple (Finder, Notas,
Fotos, Pages) y contenido propio. Nada de logos o marcas de terceros, datos personales,
notificaciones ni contenido con derechos de otros. No muestres la detección automática del
pliegue: está desactivada (`IPHONE_DUO_APIS` apagado).

### Lista de tomas (mismo orden para todos los tamaños)

| # | Toma | Texto (es) | Text (en) |
|---|---|---|---|
| 1 | Pantalla del Mac a pantalla completa en horizontal, con la barra de teclas abajo. | Tu Mac, en tu mano | Your Mac, in your hand |
| 2 | Modo notebook en vertical: Mac arriba, teclado y trackpad abajo. | Modo notebook: teclado y trackpad | Laptop mode: keyboard and trackpad |
| 3 | Mitad y mitad: arrastrando una foto de la bandeja sobre una carpeta del Finder. | Arrastrá archivos entre los dos | Drag files between them |
| 4 | Habla para escribir: el cartel «Escuchando…» con texto en vivo sobre Notas. | Hablá y se escribe en el Mac | Speak and it types on your Mac |
| 5 | Pantalla de conexión con el Mac en la lista, más un recorte de la ventana del Mac con el QR. | Escaneá el QR y listo | Scan the QR and you're in |
| 6 | Aviso «Aceptá la conexión en tu Mac» junto al cartel del Mac «… quiere controlar este Mac». | Vos decidís quién entra | You decide who gets in |
| 7 (iPad) | iPad en horizontal con el Mac y el menú ⌘ de atajos abierto. | Atajos del Mac a un toque | Mac shortcuts in one tap |

En iPhone Duo, pantalla interna: tomas 2 y 3 (es donde más se luce). En la externa:
tomas 1 y 5.

### Video de vista previa (opcional)

Entre 15 y 30 segundos, grabado en el dispositivo: escanear el QR, aprobar en el Mac,
mover el puntero, modo notebook y arrastrar un archivo. Sin música con derechos de terceros.
