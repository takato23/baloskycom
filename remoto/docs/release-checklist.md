# Checklist de lanzamiento: de hoy a «Ready for Sale»

Seguilo en orden. Cada paso depende de los anteriores. Los textos para App Store Connect
están en [`appstore-metadata.md`](appstore-metadata.md) y las notas para App Review en
[`app-review-notes.md`](app-review-notes.md).

Datos fijos del proyecto:

| | |
|---|---|
| Producto | **Gemelo** (iPhone + app gratuita para Mac) |
| Team ID | `7XR484CXG5` |
| Bundle ID iOS | `com.santiagobalosky.remoto.ios` (no se cambia) |
| Bundle ID Mac | `com.santiagobalosky.remoto.mac` (no se cambia) |
| Nombre visible | `APP_DISPLAY_NAME` en `project.yml` («Gemelo») |
| Dispositivos | Solo iPhone en la 1.0 (`TARGETED_DEVICE_FAMILY = 1`) |
| Esquema de enlaces | `gemelo://pair?…` (el QR del Mac) |
| Compras | `com.santiagobalosky.gemelo.annual` (grupo «Gemelo Pro») y `com.santiagobalosky.gemelo.lifetime` |
| Compras de prueba | `iOS/Gemelo.storekit` (StoreKit Configuration del esquema `Remoto`) |
| Versión / build | `MARKETING_VERSION` / `CURRENT_PROJECT_VERSION` en `project.yml` |
| Perfil de notarización | `GemeloNotary` (Llavero) |
| Sitio | `https://balosky.com/gemelo` (páginas en `public/gemelo/` del repo de balosky.com) |
| Soporte | `soporte@balosky.com` |

---

## 1. Decisiones (ya tomadas)

- [x] **Nombre:** Gemelo. Sin «Duo», «iPhone» ni «Mac» en el nombre de la app.
- [x] **Dispositivos:** solo iPhone en la 1.0. iPad queda para más adelante.
- [x] **Precio:** la app se descarga gratis y se cobra con compras dentro de la app:
      suscripción anual con 7 días de prueba gratis (sugerido USD 19,99 por año) y compra de
      por vida (sugerido USD 39,99). Los precios se cargan **solo** en App Store Connect; el
      código los lee de StoreKit. La app del Mac es siempre gratis.
- [ ] **Disponibilidad del nombre.** Buscá «Gemelo» en el App Store y hacé una búsqueda de
      marcas en INPI y USPTO. Reservalo creando la app en App Store Connect (paso 3). Si
      está tomado, usá una variante de `appstore-metadata.md` §1 como nombre de la ficha
      (el nombre visible en el iPhone puede seguir siendo «Gemelo»).
- [ ] **Países.** Todos, o empezá por Latinoamérica y España. Como vendés compras dentro de
      la app, para la Unión Europea necesitás el estado de comerciante de la DSA (paso 2).
- [ ] **Family Sharing** de las compras: decidilo antes de publicar. Una vez activado en un
      producto, no se puede desactivar.
- [ ] **Fold automático del iPhone plegable.** Decidí si va en la 1.0. Solo si verificaste
      la API real con el SDK de iOS 27.1, agregá `IPHONE_DUO_APIS` en `project.yml`. Si no,
      queda apagado y ni la ficha ni las capturas lo prometen.

## 2. Cuenta de Apple Developer y App Store Connect (Business)

Sin estos pasos, StoreKit no devuelve los productos (ni en Sandbox) y la app no se puede
publicar con compras.

- [ ] Membresía del Apple Developer Program vigente (renueva cada año).
- [ ] **Paid Apps Agreement:** en App Store Connect › Business, aceptalo. Hace falta para
      cualquier compra dentro de la app, aunque la app sea gratis. Tiene que quedar
      *Active*, y para eso hacen falta los dos puntos siguientes.
- [ ] **Impuestos:** completá el **W‑8BEN** (persona física, no residente de EE. UU.).
      Argentina no tiene convenio de doble imposición con EE. UU., así que Apple puede
      retener impuestos sobre las ventas en EE. UU. Consultalo con tu contador.
- [ ] **Datos bancarios:** una cuenta que reciba los pagos de Apple. En Argentina,
      normalmente una cuenta en dólares. Revisá el nombre del titular y el SWIFT.
- [ ] **App Store Small Business Program:** inscribite (comisión del 15 % en vez del 30 %
      en las compras; las suscripciones ya pasan al 15 % después del primer año de cada
      suscriptor). Se pide una vez y Apple lo aprueba en unos días.
- [ ] **Estado de comerciante de la DSA (Unión Europea):** en Business › *Digital Services
      Act*. Si vendés, sos comerciante: Apple va a mostrar en la ficha de la UE tu
      dirección, tu teléfono y tu email verificados. Si no lo declarás, la app no se
      publica en la UE.
- [ ] **Contacto:** completá los datos del equipo (Users and Access) y un teléfono para
      App Review.

## 3. Registro de la app en App Store Connect

- [ ] Apps › **+** › Nueva app: plataforma iOS, nombre **Gemelo**, **idioma principal:
      Español (México)**, bundle ID `com.santiagobalosky.remoto.ios` y un SKU (por ejemplo
      `gemelo-ios`). Si el bundle ID no aparece, compilá una vez en un dispositivo con firma
      automática o registralo en developer.apple.com › Identifiers.
- [ ] Agregá la localización Español (España) y, si querés, Inglés (EE. UU.).
- [ ] *App Information › License Agreement:* dejá el **EULA estándar de Apple**
      (https://www.apple.com/legal/internet-services/itunes/dev/stdeula/).

## 4. Compras dentro de la app (StoreKit) en App Store Connect

Detalle de cada campo y textos listos en `appstore-metadata.md` §7.

- [ ] **Grupo de suscripciones:** Monetization › Subscriptions › **+** › nombre de
      referencia **Gemelo Pro**. Localizá el grupo (nombre visible «Gemelo Pro») en
      Español (México), Español (España) e Inglés.
- [ ] **Suscripción anual** dentro del grupo:
  - Reference name `Gemelo Pro anual`, Product ID **`com.santiagobalosky.gemelo.annual`**.
  - Duración **1 año**. Precio: elegí USD 19,99 como base y dejá que Apple calcule los
    demás países (revisá Argentina, México y España).
  - **Oferta introductoria:** *Subscription Prices › Introductory Offer* › todos los
    países › **Free**, duración **1 semana**, para nuevos suscriptores.
  - Localizaciones: nombre visible y descripción en los tres idiomas.
  - *Review Information:* captura de la pantalla de Gemelo Pro y notas (ver §7 de
    metadatos).
- [ ] **Compra de por vida:** Monetization › In-App Purchases › **+** › **Non-Consumable**:
  - Reference name `Gemelo Pro de por vida`, Product ID
    **`com.santiagobalosky.gemelo.lifetime`**.
  - Precio: USD 39,99 como base.
  - Localizaciones, captura y notas igual que la anual.
- [ ] **Captura de revisión:** sacala del build de la 1.0 (pantalla de compra con los dos
      productos, precios, prueba gratis, «Restaurar compras» y los links a Términos y
      Privacidad). Sirve la misma imagen para los dos productos.
- [ ] Los dos productos tienen que quedar en **Ready to Submit**. Las primeras compras
      **se envían junto con el primer build** (paso 13): si mandás el build sin ellas, App
      Review no las puede probar y rechaza.
- [ ] Los Product IDs no se pueden cambiar ni reutilizar nunca. Copialos tal cual: tienen
      que coincidir con el código (`iOS/Store.swift`) y con `iOS/Gemelo.storekit`.

## 5. Probar las compras

### En Xcode, sin App Store Connect (`Gemelo.storekit`)

- [ ] `xcodegen generate`: el esquema `Remoto` ya trae `iOS/Gemelo.storekit` como
      *StoreKit Configuration* (Edit Scheme › Run › Options). El archivo no viaja dentro de
      la app.
- [ ] Corré en el Simulador o en un iPhone desde Xcode y probá:
  - Empezar la prueba gratis de la anual. Con el archivo `.storekit` abierto, el menú
    *Editor* deja acelerar las renovaciones (*Subscription Renewal Rate* o *Time Rate*,
    según la versión de Xcode).
  - Que el precio y la prueba se vean en la moneda del storefront elegido
    (*Editor › Default Storefront*).
  - Compra de por vida.
  - Cancelar, dejar vencer, reembolsar y borrar transacciones en *Debug › StoreKit ›
    Manage Transactions*: la app tiene que volver a mostrar la pantalla de compra.
  - Compra pendiente (*Ask to Buy*) y compra interrumpida.
  - «Restaurar compras» después de borrar la app.
  - Abrir la app sin internet con una compra ya hecha: sigue funcionando.

### Sandbox (con App Store Connect, en un iPhone real)

- [ ] El *Paid Apps Agreement* tiene que estar **Active** (paso 2).
- [ ] Creá testers en Users and Access › **Sandbox** › Test Accounts (un email que no sea
      una cuenta de Apple real). Podés crear uno por país para ver los precios locales.
- [ ] En el iPhone: Ajustes › App Store › **Cuenta Sandbox** (en versiones nuevas de iOS,
      Ajustes › Desarrollador). No cierres la sesión de tu cuenta real.
- [ ] El esquema `Remoto` usa `iOS/Gemelo.storekit`, así que desde Xcode las compras son
      locales y **no** pasan por Sandbox. Para Sandbox: *Edit Scheme › Run › Options ›
      StoreKit Configuration: None* (no guardes ese cambio en git; XcodeGen lo vuelve a
      poner al regenerar), o instalá desde TestFlight. Repetí las pruebas: prueba gratis, renovación, cancelación, por vida y restaurar. En
      Sandbox la renovación es acelerada (un año dura minutos) y se puede ajustar por
      tester en App Store Connect.
- [ ] Revisá que la suscripción aparezca en Ajustes › tu nombre › Suscripciones (Sandbox)
      y que «Administrar suscripción» de Acerca de la abra.

## 6. Sitio web (antes de enviar a revisión)

Las páginas viven en el repo de balosky.com, en `public/gemelo/`, y **esas son las
versiones publicadas y vigentes** (revisadas contra el código: permisos, accesibilidad,
contraste, rutas). Las de `docs/` de este proyecto son borradores anteriores: **no** las
copies encima de `public/gemelo/`; si cambia algo, editá directamente `public/gemelo/`.
Las notas para subir el DMG están en `docs/web-gemelo-README.txt`.

| Borrador (`remoto/docs/`) | Publicada (`public/gemelo/`) | URL |
|---|---|---|
| `gemelo.html` | `index.html` | https://balosky.com/gemelo |
| `privacidad.html` | `privacidad.html` | https://balosky.com/gemelo/privacidad |
| `privacy.html` | `privacy.html` | https://balosky.com/gemelo/privacy |
| `soporte.html` | `soporte.html` | https://balosky.com/gemelo/soporte |
| DMG de `scripts/release-mac.sh` | `Gemelo.dmg` | https://balosky.com/gemelo/descargar |

Los links entre páginas usan rutas absolutas `/gemelo/...`.

Por defecto balosky.com devuelve el SPA del sitio para cualquier ruta. App Review abre la
política de privacidad, la URL de soporte y el link a la app del Mac: si muestran otro
sitio, rechaza el envío. Verificá:

- [ ] En `vercel.json`, rutas explícitas **antes** de `{"handle": "filesystem"}` y del
      comodín: `/gemelo/?`, `/gemelo/privacidad/?`, `/gemelo/privacy/?`,
      `/gemelo/soporte/?` a sus `.html`, y `/gemelo/descargar/?` a `/gemelo/Gemelo.dmg`
      (redirección o destino directo).
- [ ] En `server.ts` (fuera de Vercel / `npm run dev`), las mismas rutas con `servePage`,
      y `dmg` en `DIRECT_FILE_RX`, para que un DMG que falta dé 404 y no el `index.html`
      guardado como `.dmg`.
- [ ] Subí el DMG notarizado a `public/gemelo/Gemelo.dmg` (paso 8).
- [ ] Probá en el iPhone y en el Mac: `https://balosky.com/gemelo`, `/gemelo/privacidad`,
      `/gemelo/privacy`, `/gemelo/soporte` y `/gemelo/descargar` (tiene que bajar el DMG
      de verdad), en modo claro y oscuro. En la app, los botones «Ver la página»,
      «Descargar para Mac», Términos de uso y Privacidad.
- [ ] El correo `soporte@balosky.com` recibe mensajes (mandá uno de prueba).

## 7. Certificado Developer ID (una sola vez)

- [ ] El **Account Holder** del equipo crea el certificado **Developer ID Application**:
      Xcode › Settings › Accounts › el equipo › Manage Certificates › **+** ›
      *Developer ID Application*.
- [ ] Exportá un respaldo `.p12` con contraseña y guardalo fuera del Mac.
- [ ] Creá una contraseña específica para apps en account.apple.com › Inicio de sesión
      y seguridad, y guardá las credenciales de notarización en el Llavero:
      ```sh
      xcrun notarytool store-credentials "GemeloNotary" \
        --apple-id "tu-apple-id@ejemplo.com" --team-id 7XR484CXG5 \
        --password "xxxx-xxxx-xxxx-xxxx"
      ```

## 8. App del Mac: firmar, notarizar y publicar

- [ ] Subí `CURRENT_PROJECT_VERSION` (y `MARKETING_VERSION` si corresponde) en `project.yml`.
- [ ] Confirmá en `project.yml` que `RemotoMac` tenga `ENABLE_HARDENED_RUNTIME: "YES"` y
      ninguna excepción `com.apple.security.cs.*` en `Mac/RemotoMac.entitlements`.
- [ ] Corré, desde la carpeta `remoto`:
      ```sh
      scripts/release-mac.sh
      ```
      El script genera el proyecto, archiva, exporta con Developer ID, notariza y engrapa
      la app, arma el DMG y notariza y engrapa el DMG. El nombre sale de la app compilada
      (avisa si no es «Gemelo»). Deja `build/release-mac/Gemelo.dmg` (para el sitio) y
      `build/release-mac/Gemelo-<versión>.dmg` (para archivar).
- [ ] El script ya verifica la firma, el hardened runtime, la notarización y Gatekeeper.
      Para revisarlo a mano:
      ```sh
      codesign -dv --verbose=4 "build/release-mac/export/Gemelo.app"   # flags=0x10000(runtime)
      spctl -a -vvv "build/release-mac/export/Gemelo.app"              # accepted, source=Notarized Developer ID
      xcrun stapler validate "build/release-mac/Gemelo.dmg"
      ```
- [ ] Subí `Gemelo.dmg` a `public/gemelo/Gemelo.dmg` del repo de balosky.com, siempre con
      ese nombre (el link `/gemelo/descargar` no cambia entre versiones).
- [ ] **Probalo en un Mac limpio** (o en otro usuario de macOS): descargar desde
      `balosky.com/gemelo`, abrir el DMG, arrastrar a Aplicaciones y abrir sin avisos de
      Gatekeeper. Dar los dos permisos, tocar Reabrir, aceptar el permiso de Descargas al
      recibir el primer archivo, y probar *Abrir al iniciar sesión*.
- [ ] Probalo en macOS 14 y en la versión más nueva de macOS, y en Apple silicon (e Intel
      si tenés).

## 9. App de iOS: archivar y subir

- [ ] Subí `CURRENT_PROJECT_VERSION`. Cada subida necesita un número de build mayor.
- [ ] `xcodegen generate` y abrí `Remoto.xcodeproj` con **Xcode 26** o posterior
      (**Xcode 27.1** si activaste `IPHONE_DUO_APIS`). Revisá que la versión de Xcode
      cumpla el SDK mínimo que App Store Connect exige ese mes.
- [ ] Verificá que `PrivacyInfo.xcprivacy` esté en *Remoto › Build Phases › Copy Bundle
      Resources* y que `Gemelo.storekit` **no** esté.
- [ ] En *Remoto › General › Supported Destinations* tiene que figurar solo iPhone.
- [ ] Esquema `Remoto` › destino *Any iOS Device (arm64)* › **Product › Archive**.
- [ ] En el Organizer, hacé clic derecho en el archivo › **Generate Privacy Report**. Tiene que
      decir *Data Not Collected* / sin tracking, y listar las razones de las APIs
      (UserDefaults CA92.1, File Timestamp C617.1 / 3B52.1, System Boot Time 35F9.1,
      Disk Space E174.1).
- [ ] **Validate App**, y después **Distribute App › App Store Connect › Upload**.
- [ ] Esperá el mail «build processed». Si llega un aviso ITMS (por ejemplo, ITMS‑91053 por
      APIs sin razón declarada), corregilo antes de seguir.

## 10. Ficha en App Store Connect

- [ ] Subtítulo, texto promocional, descripción y palabras clave (por idioma), desde
      `appstore-metadata.md`. La descripción ya trae las condiciones de la suscripción y
      los links a Términos de uso y Privacidad (obligatorios con renovación automática).
- [ ] URLs: soporte `https://balosky.com/gemelo/soporte`, marketing
      `https://balosky.com/gemelo`, privacidad `https://balosky.com/gemelo/privacidad`
      (en inglés, `/gemelo/privacy`).
- [ ] Categorías: Utilidades / Productividad.
- [ ] **Clasificación por edad:** todo «None/No» → 4+.
- [ ] **App Privacy:** «Data Not Collected». Publicá las respuestas.
- [ ] **Precio y disponibilidad:** precio de la app **gratis**. Desmarcá *iPhone and iPad
      Apps on Apple Silicon Macs* y *Apple Vision Pro*.
- [ ] Derechos de contenido: la app no muestra contenido de terceros.
- [ ] Copyright: `2026 Santiago Balosky`.
- [ ] Cumplimiento de exportación: no pregunta, porque `ITSAppUsesNonExemptEncryption = NO`.

## 11. Capturas

- [ ] Sacá las tomas de la lista de `appstore-metadata.md` §11. Solo iPhone:
  - iPhone 6,9" (1320 × 2868): obligatorio.
  - iPhone 6,3" (1206 × 2622): recomendado.
  - iPhone plegable, interna (2007 × 2853) y externa (1398 × 2034): opcionales, solo si
    App Store Connect ofrece esos tamaños.
- [ ] Sin capturas de iPad (la 1.0 es solo para iPhone).
- [ ] En las capturas, solo contenido propio en el Mac. Nada de fold automático si está
      apagado, y ningún precio escrito en el texto de la captura.
- [ ] Opcional: un video de vista previa de 15 a 30 segundos.

## 12. Notas para App Review y video

- [ ] Grabá el video de demostración con un iPhone real y el Mac, con una cuenta Sandbox
      (lista de tomas en `app-review-notes.md`). Subilo a un link que no venza.
- [ ] Pegá las notas, con el link del video, en *App Review Information*. Desmarcá *Sign-in
      required* y completá el contacto.

## 13. TestFlight

- [ ] **Pruebas internas** (sin revisión): instalá el build desde TestFlight en un iPhone.
      En TestFlight las compras no se cobran y las suscripciones se renuevan rápido.
- [ ] Probá la instalación desde cero:
  - Introducción y link al Mac.
  - Red local denegada y después permitida.
  - Pantalla de Gemelo Pro: precios en moneda local, prueba gratis, por vida, «Restaurar
    compras», links a Términos y Privacidad.
  - QR con la Cámara (`gemelo://…`).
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

## 14. Enviar a revisión

- [ ] En la versión 1.0, elegí el build y el modo de publicación. Conviene *Manually release
      this version*, así controlás el día.
- [ ] En la sección **In-App Purchases and Subscriptions** de la versión, agregá
      `com.santiagobalosky.gemelo.annual` y `com.santiagobalosky.gemelo.lifetime`.
- [ ] **Add for Review › Submit**. El build y las dos compras quedan en *Waiting for Review*.
- [ ] Respondé rápido en *Resolution Center* si App Review pregunta (hay respuestas
      preparadas en `app-review-notes.md`).
- [ ] Aprobada: **Release this version** → **Ready for Sale**. Comprobá que las compras
      pasen a *Approved* y que se puedan comprar con una cuenta real.
- [ ] Agregá el link del App Store a `balosky.com/gemelo` (está comentado en
      `docs/gemelo.html` y en `public/gemelo/index.html`) y a la ventana de la app del Mac
      (próxima versión).

---

## Después del lanzamiento

- [ ] **Actualizaciones del Mac con Sparkle** (próxima versión): agregá Sparkle 2 por SPM,
      generá las claves EdDSA (`generate_keys`), publicá un `appcast.xml` en
      `balosky.com/gemelo/` y firmá cada DMG con `sign_update`. Mientras tanto, avisá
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
- [ ] Revisá cada semana el primer mes: fallos en Xcode › Organizer › Crashes, reseñas, y
      en App Store Connect › Trends las suscripciones, las conversiones de la prueba gratis
      y las cancelaciones.
- [ ] Precios: si los cambiás, hacelo en App Store Connect (nunca en el código). Para subir
      el precio a suscriptores existentes, Apple puede pedir su consentimiento.
- [ ] Cada actualización: subí el build, mantené el DMG compatible con el protocolo
      (`proto`) de la app de iOS publicada, y probá las combinaciones de app vieja y app nueva.
- [ ] iPad: si lo agregás en otra versión, cambiá `TARGETED_DEVICE_FAMILY`, sumá capturas
      de iPad 13" (2064 × 2752) y revisá la ficha y las páginas.
- [ ] Renovar la membresía de Apple Developer antes del vencimiento. Si vence, la app sale
      de la tienda, aunque los DMG ya notarizados siguen abriendo.
