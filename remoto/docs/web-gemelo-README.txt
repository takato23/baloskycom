GEMELO - archivos publicos de balosky.com/gemelo
================================================

(Estas notas viven en remoto/docs/ y no en public/gemelo/ para que no se publiquen
en balosky.com.)

Antes de mandar la app a App Review, subi aca el instalador del Mac:

    public/gemelo/Gemelo.dmg

- Tiene que ser el .dmg FIRMADO con Developer ID y NOTARIZADO por Apple
  (con el ticket "stapleado": xcrun stapler staple Gemelo.dmg), generado con
  remoto/scripts/release-mac.sh.
- El nombre tiene que ser exactamente "Gemelo.dmg" (mayuscula G).
- https://balosky.com/gemelo/descargar redirige (302) a /gemelo/Gemelo.dmg
  (ver vercel.json y server.ts). Mientras el archivo no exista, ese link da 404
  (vercel.json tiene una regla 404 para /gemelo/*.dmg y server.ts incluye dmg en
  DIRECT_FILE_RX, asi nunca se devuelve la SPA en lugar del .dmg),
  y App Review lo va a probar: subilo antes de enviar la version.
- Despues de subirlo, verificalo:
    curl -sI https://balosky.com/gemelo/descargar        (302 -> /gemelo/Gemelo.dmg)
    curl -sI https://balosky.com/gemelo/Gemelo.dmg       (200, application/x-apple-diskimage)
  y en un Mac: descargalo, abrilo y confirma que Gatekeeper no muestra avisos.
- Ojo con el tamano: si el .dmg es muy pesado para el repo, se puede alojar en
  otro lado (por ejemplo un release de GitHub) y cambiar el destino del redirect
  de /gemelo/descargar en vercel.json y server.ts.

Otros archivos de esta carpeta:
  index.html        landing (balosky.com/gemelo)
  privacidad.html   politica de privacidad en espanol (balosky.com/gemelo/privacidad)
  privacy.html      privacy policy in English (balosky.com/gemelo/privacy)
  soporte.html      soporte (balosky.com/gemelo/soporte)
  icon.png          icono de la app (1024 px, copiado de remoto/iOS/Assets.xcassets)
  apple-touch-icon.png  icono 180 px

Pendiente: cuando la app de iOS este publicada, reemplazar en index.html el link
placeholder "https://apps.apple.com/" por el link real de la app (hay un TODO).
