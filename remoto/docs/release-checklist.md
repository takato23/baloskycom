# Checklist de lanzamiento: de hoy a «Ready for Sale»

Seguilo en orden. Cada paso depende de los anteriores. Los textos para App Store Connect
están en [`appstore-metadata.md`](appstore-metadata.md) y las notas para App Review en
[`app-review-notes.md`](app-review-notes.md).

Datos fijos del proyecto:

| | |
|---|---|
| Team ID | `7XR484CXG5` |
| Bundle ID iOS | `com.santiagobalosky.remoto.ios` |
| Bundle ID Mac | `com.santiagobalosky.remoto.mac` |
| Nombre visible | `APP_DISPLAY_NAME` en `project.yml` (hoy «Remote Duo») |
| Versión / build | `MARKETING_VERSION` / `CURRENT_PROJECT_VERSION` en `project.yml` |
| Perfil de notarización | `RemoteDuoNotary` (Llavero) |

---

## 1. Decisiones

- [ ] **Nombre (primero de todo, antes de archivar).** Buscá «Remote Duo» en el App Store
      (existe «Duo Remote», y «Duo» se cruza con el iPhone Duo de Apple) y hacé una búsqueda
      de marcas en INPI y USPTO. Reservalo creando la app en App Store Connect (paso 3):
      si App Store Connect no lo acepta, cambiarlo después obliga a recompilar y volver a subir. Si no está
      libre o te parece riesgoso, elegí otro (hay opciones en `appstore-metadata.md`) y
      cambialo en:
      - `project.yml` › `APP_DISPLAY_NAME`. La app, los textos de permisos y la carpeta
        de Descargas lo toman de ahí.
      - `APP_NAME` y el texto de respaldo en `docs/*.html`.
      - El texto de `app-review-notes.md`.
- [ ] **Precio de la app de iOS.** Puede ser gratis, o de pago único (por ejemplo, nivel
      USD 4,99). Sin suscripciones ni compras dentro de la app en la 1.0. La app del Mac
      es siempre gratis.
- [ ] **Países.** Todos, o empezá por Latinoamérica y España. Si incluís la Unión
      Europea, necesitás el estado de comerciante de la DSA (paso 2).
- [ ] **Fold automático del iPhone Duo.** Decidí si va en la 1.0. Solo si verificaste la API
      real con el SDK de iOS 27.1, agregá `IPHONE_DUO_APIS` en `project.yml`. Si no, queda
      apagado y ni la ficha ni las capturas lo prometen.

## 2. Cuenta de Apple Developer y App Store Connect (Business)

- [ ] Membresía del Apple Developer Program vigente (renueva cada año).
- [ ] **Acuerdos:** en App Store Connect › Business, aceptá el *Free Apps Agreement*
      (viene solo). Si la app es paga, aceptá también el **Paid Apps Agreement**.
- [ ] **Impuestos:** completá el **W‑8BEN** (persona física, no residente de EE. UU.). Argentina
      no tiene convenio de doble imposición con EE. UU., así que Apple puede retener
      impuestos sobre las ventas en EE. UU. Consultalo con tu contador.
- [ ] **Datos bancarios:** una cuenta que reciba los pagos de Apple. En Argentina,
      normalmente una cuenta en dólares. Revisá el nombre del titular y el SWIFT.
- [ ] **App Store Small Business Program:** inscribite (comisión del 15 % en vez del 30 %).
      Solo importa si la app es paga, pero no cuesta nada hacerlo.
- [ ] **Estado de comerciante de la DSA (Unión Europea):** en Business › *Digital Services
      Act*. Si cobrás por la app, sos comerciante: Apple va a mostrar en la ficha de la UE
      tu dirección, tu teléfono y tu email verificados. Si no lo declarás, la app no se
      publica en la UE.
- [ ] **Contacto:** completá los datos del equipo (Users and Access) y un teléfono para
      App Review.

## 3. Registro de la app en App Store Connect

- [ ] Apps › **+** › Nueva app: plataforma iOS, nombre, **idioma principal: Español (México)**,
      bundle ID `com.santiagobalosky.remoto.ios` y un SKU (por ejemplo `remoteduo-ios`).
      Si el bundle ID no aparece, compilá una vez en un dispositivo con firma automática
      o registralo en developer.apple.com › Identifiers.
- [ ] Agregá la localización Español (España) y, si querés, Inglés (EE. UU.).

## 4. Sitio web (antes de enviar a revisión)

Las páginas de `docs/` son HTML estático autocontenido. Los links entre ellas usan rutas
absolutas `/remoteduo/...`.

**Hoy esas rutas NO existen:** balosky.com devuelve el SPA del sitio (la regla comodín
`/.*` → `/index.html` de `vercel.json`, y lo mismo `server.ts` fuera de Vercel). App Review
abre la política de privacidad, la URL de soporte y el link a la app del Mac: si muestran
otro sitio, rechaza el envío. Hacelo antes de enviar:

- [ ] Copiá los archivos al repo del sitio:
      `docs/remoteduo.html` → `public/remoteduo/index.html`,
      `docs/privacidad.html` → `public/remoteduo/privacidad.html`,
      `docs/privacy.html` → `public/remoteduo/privacy.html`,
      `docs/soporte.html` → `public/remoteduo/soporte.html`,
      y el DMG notarizado → `public/remoteduo/RemoteDuo.dmg` (paso 6).
- [ ] En `vercel.json`, **antes** de la ruta `/api/(.*)` y del comodín `/.*`, agregá:
      ```json
      { "src": "/remoteduo/?", "dest": "/remoteduo/index.html" },
      { "src": "/remoteduo/privacidad/?", "dest": "/remoteduo/privacidad.html" },
      { "src": "/remoteduo/privacy/?", "dest": "/remoteduo/privacy.html" },
      { "src": "/remoteduo/soporte/?", "dest": "/remoteduo/soporte.html" }
      ```
- [ ] En `server.ts` (Railway / `npm run dev`), las mismas rutas con `app.get(...)` y
      `res.sendFile(...)`, junto a las de `pago-*`, y agregá `dmg` a `DIRECT_FILE_RX` para que
      un DMG que falta dé 404 y no el `index.html` guardado como `.dmg`.
- [ ] Probá en el iPhone: `https://balosky.com/remoteduo`, `/remoteduo/privacidad`,
      `/remoteduo/privacy` y `/remoteduo/soporte`, y en la app los botones «Ver la página»
      y «Descargar para Mac». En el Mac, que el botón baje el DMG de verdad.
- [ ] Abrilas en el iPhone (modo claro y oscuro) y verificá que los links funcionen.
- [ ] El correo `soporte@balosky.com` recibe mensajes (mandá uno de prueba).

## 5. Certificado Developer ID (una sola vez)

- [ ] El **Account Holder** del equipo crea el certificado **Developer ID Application**:
      Xcode › Settings › Accounts › el equipo › Manage Certificates › **+** ›
      *Developer ID Application*.
- [ ] Exportá un respaldo `.p12` con contraseña y guardalo fuera del Mac.
- [ ] Creá una contraseña específica para apps en account.apple.com › Inicio de sesión
      y seguridad, y guardá las credenciales de notarización en el Llavero:
      ```sh
      xcrun notarytool store-credentials "RemoteDuoNotary" \
        --apple-id "tu-apple-id@ejemplo.com" --team-id 7XR484CXG5 \
        --password "xxxx-xxxx-xxxx-xxxx"
      ```

## 6. App del Mac: firmar, notarizar y publicar

- [ ] Subí `CURRENT_PROJECT_VERSION` (y `MARKETING_VERSION` si corresponde) en `project.yml`.
- [ ] Confirmá en `project.yml` que `RemotoMac` tenga `ENABLE_HARDENED_RUNTIME: "YES"` y
      ninguna excepción `com.apple.security.cs.*` en `Mac/RemotoMac.entitlements`.
- [ ] Corré, desde la carpeta `remoto`:
      ```sh
      scripts/release-mac.sh
      ```
      El script genera el proyecto, archiva, exporta con Developer ID, notariza y engrapa
      la app, arma el DMG y notariza y engrapa el DMG.
- [ ] El script ya verifica la firma, el hardened runtime, la notarización y Gatekeeper.
      Para revisarlo a mano:
      ```sh
      codesign -dv --verbose=4 "build/release-mac/export/Remote Duo.app"   # flags=0x10000(runtime)
      spctl -a -vvv "build/release-mac/export/Remote Duo.app"              # accepted, source=Notarized Developer ID
      xcrun stapler validate "build/release-mac/RemoteDuo-1.0.dmg"
      ```
- [ ] **Probalo en un Mac limpio** (o en otro usuario de macOS): descargar desde el sitio,
      abrir el DMG, arrastrar a Aplicaciones y abrir sin avisos de Gatekeeper. Dar los dos
      permisos, tocar Reabrir, aceptar el permiso de Descargas al recibir el primer archivo,
      y probar *Abrir al iniciar sesión*.
- [ ] Probalo en macOS 14 y en la versión más nueva de macOS, y en Apple silicon (e Intel
      si tenés).
- [ ] Subí el DMG al sitio con un nombre estable (el link del sitio no cambia entre versiones).

## 7. App de iOS: archivar y subir (Xcode 27.1)

- [ ] Subí `CURRENT_PROJECT_VERSION`. Cada subida necesita un número de build mayor.
- [ ] `xcodegen generate` y abrí `Remoto.xcodeproj` con **Xcode 27.1**.
- [ ] Verificá que `PrivacyInfo.xcprivacy` esté en *Remoto › Build Phases › Copy Bundle
      Resources*.
- [ ] Esquema `Remoto` › destino *Any iOS Device (arm64)* › **Product › Archive**.
- [ ] En el Organizer, hacé clic derecho en el archivo › **Generate Privacy Report**. Tiene que
      decir *Data Not Collected* / sin tracking, y listar las razones de las APIs
      (UserDefaults CA92.1, File Timestamp C617.1 / 3B52.1, System Boot Time 35F9.1,
      Disk Space E174.1).
- [ ] **Validate App**, y después **Distribute App › App Store Connect › Upload**.
- [ ] Esperá el mail «build processed». Si llega un aviso ITMS (por ejemplo, ITMS‑91053 por
      APIs sin razón declarada), corregilo antes de seguir.

## 8. Ficha en App Store Connect

- [ ] Subtítulo, texto promocional, descripción y palabras clave (por idioma), desde
      `appstore-metadata.md`.
- [ ] URLs de soporte, marketing y política de privacidad.
- [ ] Categorías: Utilidades / Productividad.
- [ ] **Clasificación por edad:** todo «None/No» → 4+.
- [ ] **App Privacy:** «Data Not Collected». Publicá las respuestas.
- [ ] **Precio y disponibilidad.** Desmarcá *iPhone and iPad Apps on Apple Silicon Macs* y
      *Apple Vision Pro*.
- [ ] Derechos de contenido: la app no muestra contenido de terceros.
- [ ] Copyright: `2026 Santiago Balosky`.
- [ ] Cumplimiento de exportación: no pregunta, porque `ITSAppUsesNonExemptEncryption = NO`.

## 9. Capturas

- [ ] Sacá las tomas de la lista de `appstore-metadata.md` §10:
  - iPhone 6,9" (1320 × 2868).
  - iPad 13" (2064 × 2752).
  - Opcional: iPhone 6,3" (1206 × 2622).
  - iPhone Duo interna (2007 × 2853) y externa (1398 × 2034), si App Store Connect las ofrece.
- [ ] En las capturas, solo contenido propio en el Mac. Nada de fold automático si está apagado.
- [ ] Opcional: un video de vista previa de 15 a 30 segundos.

## 10. Notas para App Review y video

- [ ] Grabá el video de demostración con un iPhone real y el Mac (lista de tomas en
      `app-review-notes.md`). Subilo a un link que no venza.
- [ ] Pegá las notas, con el link del video, en *App Review Information*. Desmarcá *Sign-in
      required* y completá el contacto.

## 11. TestFlight

- [ ] **Pruebas internas** (sin revisión): instalá el build desde TestFlight en un iPhone y un
      iPad.
- [ ] Probá la instalación desde cero:
  - Introducción y link al Mac.
  - Red local denegada y después permitida.
  - QR con la Cámara.
  - Código a mano.
  - Aprobación en el Mac.
  - Rechazar en el Mac.
  - Quitar el dispositivo.
  - Reconexión.
  - Archivos en los dos sentidos.
  - Dictado.
  - Modo notebook.
  - Mitad y mitad.
  - Tailscale con datos móviles.
  - VoiceOver básico.
- [ ] Opcional: **pruebas externas**. Pasan por una revisión beta corta y son útiles para
      probar con amigos y otros Macs.

## 12. Enviar a revisión

- [ ] En la versión 1.0, elegí el build y el modo de publicación. Conviene *Manually release
      this version*, así controlás el día.
- [ ] **Add for Review › Submit**.
- [ ] Respondé rápido en *Resolution Center* si App Review pregunta (hay respuestas
      preparadas en `app-review-notes.md`).
- [ ] Aprobada: **Release this version** → **Ready for Sale**.
- [ ] Agregá el link del App Store a `balosky.com/remoteduo` y a la ventana de la app del Mac
      (próxima versión).

---

## Después del lanzamiento

- [ ] **Actualizaciones del Mac con Sparkle** (próxima versión): agregá Sparkle 2 por SPM,
      generá las claves EdDSA (`generate_keys`), publicá un `appcast.xml` en
      `balosky.com/remoteduo/` y firmá cada DMG con `sign_update`. Mientras tanto, avisá
      las versiones nuevas en el sitio, y que el DMG siga en el mismo link.
- [ ] **Confirmación mensual de grabación de pantalla:** macOS 15 y posteriores le piden al
      usuario cada tanto (aproximadamente una vez por mes) que vuelva a confirmar el
      permiso. Ya está explicado en `soporte.html`. Mantenelo en el sitio y en la ayuda.
- [ ] **Pedir el entitlement *Persistent Content Capture*** (`com.apple.developer.persistent-content-capture`)
      para `com.santiagobalosky.remoto.mac` en developer.apple.com › Account ›
      *Capability Requests*, describiendo la app como escritorio remoto. Cuando Apple lo
      apruebe, activalo en el App ID y agregalo a `Mac/RemotoMac.entitlements`. Así se
      evita la confirmación periódica. **No lo agregues antes**: sin aprobación, la firma
      falla.
- [ ] Opcional: pedir `com.apple.developer.device-information.user-assigned-device-name`,
      para que el Mac muestre el nombre real del iPhone. Mismo criterio: agregalo solo
      cuando esté aprobado.
- [ ] Revisá los fallos en Xcode › Organizer › Crashes, y las reseñas en App Store Connect,
      cada semana el primer mes.
- [ ] Cada actualización: subí el build, mantené el DMG compatible con el protocolo
      (`proto`) de la app de iOS publicada, y probá las combinaciones de app vieja y app nueva.
- [ ] Renovar la membresía de Apple Developer antes del vencimiento. Si vence, la app sale
      de la tienda, aunque los DMG ya notarizados siguen abriendo.
