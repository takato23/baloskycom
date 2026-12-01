#!/usr/bin/env bash
#
# Arma la app del Mac para publicarla fuera del App Store: archiva, firma con
# Developer ID, notariza y engrapa la app, arma un DMG y lo notariza y engrapa.
#
# Uso (en un Mac con Xcode, desde cualquier carpeta):
#
#   scripts/release-mac.sh
#
# Resultado, en build/release-mac/:
#   - <Nombre>.dmg (hoy Gemelo.dmg): el que se sube al sitio, siempre con el mismo nombre,
#     a public/gemelo/Gemelo.dmg del repo de balosky.com. El link público
#     https://balosky.com/gemelo/descargar apunta a ese archivo, así que no cambia entre
#     versiones.
#   - <Nombre>-<versión>.dmg: la misma imagen, con la versión en el nombre, para archivarla.
#
# El nombre sale del producto compilado (CFBundleDisplayName, que viene de
# APP_DISPLAY_NAME en project.yml). No está escrito a mano en el script.
#
# Antes de usarlo, una sola vez:
#
#   1. Certificado "Developer ID Application" en el Llavero. Solo lo puede crear el
#      Account Holder: Xcode › Settings › Accounts › Manage Certificates › + ›
#      Developer ID Application.
#   2. Credenciales de notarización en el Llavero, con una contraseña específica para
#      apps (account.apple.com › Inicio de sesión y seguridad):
#
#        xcrun notarytool store-credentials "GemeloNotary" \
#          --apple-id "tu-apple-id@ejemplo.com" --team-id 7XR484CXG5 \
#          --password "xxxx-xxxx-xxxx-xxxx"
#
#   3. XcodeGen: `brew install xcodegen`, o descomprimido en /tmp/xcodegen (ver README).
#
# Variables opcionales:
#   NOTARY_PROFILE     perfil del Llavero para notarytool (por defecto GemeloNotary)
#   EXPECTED_APP_NAME  nombre que tiene que tener la app compilada (por defecto Gemelo).
#                      Si no coincide, el script avisa y sigue.
#   SKIP_NOTARIZE=1    arma todo sin notarizar (solo para probar el script)
#
# Antes de cada versión, subí CURRENT_PROJECT_VERSION (y MARKETING_VERSION si
# corresponde) en project.yml.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

SCHEME="RemotoMac"
CONFIGURATION="Release"
PROJECT="$ROOT/Remoto.xcodeproj"
EXPORT_OPTIONS="$SCRIPT_DIR/ExportOptions.plist"
NOTARY_PROFILE="${NOTARY_PROFILE:-GemeloNotary}"
EXPECTED_APP_NAME="${EXPECTED_APP_NAME:-Gemelo}"
SKIP_NOTARIZE="${SKIP_NOTARIZE:-0}"

OUT="$ROOT/build/release-mac"
ARCHIVE="$OUT/$SCHEME.xcarchive"
EXPORT_DIR="$OUT/export"
STAGING="$OUT/dmg"

log() { printf '\n==> %s\n' "$*"; }
die() { printf 'Error: %s\n' "$*" >&2; exit 1; }

# Manda un archivo a notarizar, espera el resultado y, si Apple lo rechaza, muestra el log.
notarize() {
    local file="$1"
    local name result
    name="$(basename "$file")"
    result="$OUT/notary-$name.plist"
    if [[ "$SKIP_NOTARIZE" == "1" ]]; then
        log "SKIP_NOTARIZE=1: no se notariza $name"
        return 0
    fi
    log "Notarizando $name (puede tardar unos minutos)"
    xcrun notarytool submit "$file" \
        --keychain-profile "$NOTARY_PROFILE" \
        --wait \
        --output-format plist > "$result"

    local status submission_id
    status="$(/usr/libexec/PlistBuddy -c 'Print :status' "$result" 2>/dev/null || echo "desconocido")"
    submission_id="$(/usr/libexec/PlistBuddy -c 'Print :id' "$result" 2>/dev/null || echo "")"
    if [[ "$status" != "Accepted" ]]; then
        printf 'La notarización terminó con estado: %s\n' "$status" >&2
        if [[ -n "$submission_id" ]]; then
            xcrun notarytool log "$submission_id" --keychain-profile "$NOTARY_PROFILE" >&2 || true
        fi
        die "Apple no aceptó $name."
    fi
    log "Notarización aceptada ($submission_id)"
}

staple() {
    local file="$1"
    if [[ "$SKIP_NOTARIZE" == "1" ]]; then
        return 0
    fi
    xcrun stapler staple "$file"
    xcrun stapler validate "$file"
}

# --- Requisitos -------------------------------------------------------------

OS_NAME="$(uname -s)"
[[ "$OS_NAME" == "Darwin" ]] || die "este script corre en macOS."
command -v xcodebuild > /dev/null || die "no encuentro xcodebuild. Instalá Xcode."
[[ -f "$EXPORT_OPTIONS" ]] || die "falta $EXPORT_OPTIONS."

if [[ -f /tmp/xcodegen/bin/xcodegen && -x /tmp/xcodegen/bin/xcodegen ]]; then
    XCODEGEN="/tmp/xcodegen/bin/xcodegen"
elif [[ -f /tmp/xcodegen && -x /tmp/xcodegen ]]; then
    XCODEGEN="/tmp/xcodegen"
elif command -v xcodegen > /dev/null; then
    XCODEGEN="$(command -v xcodegen)"
else
    die "no encuentro XcodeGen. Instalalo con 'brew install xcodegen' o mirá el README."
fi

# --- Proyecto y archivo -------------------------------------------------------

rm -rf "${OUT:?}"
mkdir -p "$OUT"

log "Generando el proyecto con XcodeGen"
(cd "$ROOT" && "$XCODEGEN" generate)

log "Archivando $SCHEME ($CONFIGURATION)"
xcodebuild archive \
    -project "$PROJECT" \
    -scheme "$SCHEME" \
    -configuration "$CONFIGURATION" \
    -destination "generic/platform=macOS" \
    -archivePath "$ARCHIVE" \
    -allowProvisioningUpdates

log "Exportando con Developer ID"
xcodebuild -exportArchive \
    -archivePath "$ARCHIVE" \
    -exportOptionsPlist "$EXPORT_OPTIONS" \
    -exportPath "$EXPORT_DIR" \
    -allowProvisioningUpdates

APP=""
for candidate in "$EXPORT_DIR"/*.app; do
    if [[ -d "$candidate" ]]; then
        APP="$candidate"
        break
    fi
done
[[ -n "$APP" ]] || die "la exportación no generó ninguna .app en $EXPORT_DIR."

# El nombre y la versión salen del producto compilado (project.yml › APP_DISPLAY_NAME).
INFO_PLIST="$APP/Contents/Info.plist"
APP_NAME="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleDisplayName' "$INFO_PLIST" 2>/dev/null \
    || /usr/libexec/PlistBuddy -c 'Print :CFBundleName' "$INFO_PLIST")"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$INFO_PLIST")"
BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$INFO_PLIST")"
[[ -n "$APP_NAME" ]] || die "no pude leer el nombre de la app de $INFO_PLIST."
if [[ "$APP_NAME" != "$EXPECTED_APP_NAME" ]]; then
    printf 'Aviso: la app se llama "%s" y se esperaba "%s". Revisá APP_DISPLAY_NAME en project.yml.\n' \
        "$APP_NAME" "$EXPECTED_APP_NAME" >&2
fi
# Nombre de archivo sin espacios: "Gemelo" → Gemelo.dmg y Gemelo-1.0.dmg.
FILE_NAME="${APP_NAME// /}"
FILE_BASE="$FILE_NAME-$VERSION"
log "Producto: $APP_NAME $VERSION ($BUILD)"

log "Verificando la firma"
codesign --verify --deep --strict --verbose=2 "$APP"
SIGN_INFO="$(codesign -dvv "$APP" 2>&1)"
IDENTITY=""
while IFS= read -r line; do
    if [[ "$line" == "Authority=Developer ID Application: "* ]]; then
        IDENTITY="${line#Authority=}"
        break
    fi
done <<< "$SIGN_INFO"
[[ -n "$IDENTITY" ]] || die "la app no quedó firmada con Developer ID Application."
[[ "$SIGN_INFO" == *"(runtime)"* ]] \
    || die "la app no tiene hardened runtime (ENABLE_HARDENED_RUNTIME en project.yml)."
log "Firmada por: $IDENTITY"

# --- Notarizar y engrapar la app --------------------------------------------

ZIP="$OUT/$FILE_BASE.zip"
log "Comprimiendo la app para notarizarla"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"
notarize "$ZIP"
log "Engrapando el ticket en la app"
staple "$APP"

# --- DMG ----------------------------------------------------------------------

DMG="$OUT/$FILE_NAME.dmg"
DMG_VERSIONED="$OUT/$FILE_BASE.dmg"
log "Armando el DMG"
mkdir -p "$STAGING"
ditto "$APP" "$STAGING/$(basename "$APP")"
ln -s /Applications "$STAGING/Applications"
hdiutil create \
    -volname "$APP_NAME" \
    -srcfolder "$STAGING" \
    -fs HFS+ \
    -format UDZO \
    -ov \
    "$DMG"
# Firmar el DMG necesita la clave privada del certificado en este Mac. Si Xcode firmó la
# app en la nube (firma administrada), no está: el DMG se notariza igual sin firma propia.
IDENTITIES="$(security find-identity -v -p codesigning 2>/dev/null || true)"
DMG_SIGNED=0
if [[ "$IDENTITIES" == *"\"$IDENTITY\""* ]]; then
    codesign --force --sign "$IDENTITY" --timestamp "$DMG"
    DMG_SIGNED=1
else
    printf 'Aviso: "%s" no está en el Llavero; el DMG queda sin firma propia.\n' "$IDENTITY" >&2
fi

notarize "$DMG"
log "Engrapando el ticket en el DMG"
staple "$DMG"

if [[ "$SKIP_NOTARIZE" != "1" ]]; then
    log "Verificando con Gatekeeper"
    spctl --assess --type execute --verbose=2 "$APP"
    if [[ "$DMG_SIGNED" == "1" ]]; then
        spctl --assess --type open --context context:primary-signature --verbose=2 "$DMG"
    fi
fi

rm -rf "${STAGING:?}" "$ZIP"

# Copia con la versión en el nombre (mismo contenido, ya engrapado) para archivarla.
cp -p "$DMG" "$DMG_VERSIONED"

log "Listo"
printf 'App: %s\n' "$APP"
printf 'DMG para el sitio: %s\n' "$DMG"
printf 'DMG con versión:   %s\n' "$DMG_VERSIONED"
printf '\nSubilo a public/gemelo/%s en el repo de balosky.com (se descarga desde\n' "$(basename "$DMG")"
printf 'https://balosky.com/gemelo/descargar) y probá el link en un Mac limpio.\n'
