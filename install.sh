#!/usr/bin/env bash
set -e
ROOT="$(cd "$(dirname "$0")" && pwd)"

# ── 1. Compilar app Swift ─────────────────────────────────────────────────────
echo "🔨  Compilando ClipRecall…"
cd "$ROOT"
swift build -c release 2>&1
echo "✅  Compilado."

# ── 2. Gerar ícone ────────────────────────────────────────────────────────────
echo ""
echo "🎨  Gerando ícone…"
ICONSET="$ROOT/.build/AppIcon.iconset"
ICNS="$ROOT/.build/AppIcon.icns"
swift "$ROOT/scripts/make_icon.swift" "$ICONSET" 2>&1
iconutil -c icns "$ICONSET" -o "$ICNS"
echo "✅  Ícone gerado."

# ── 3. Instalar em ~/Applications ────────────────────────────────────────────
echo ""
echo "📦  Instalando em ~/Applications/ClipRecall.app…"
APP_BUNDLE="$HOME/Applications/ClipRecall.app"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources"

cp "$ROOT/.build/release/ClipRecall" "$APP_BUNDLE/Contents/MacOS/ClipRecall"
cp "$ICNS" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"

cat > "$APP_BUNDLE/Contents/Info.plist" << 'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>ClipRecall</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.local.cliprecall</string>
    <key>CFBundleName</key>
    <string>ClipRecall</string>
    <key>CFBundleVersion</key>
    <string>1.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

echo "✅  Instalado."

# ── 4. Assinar com certificado estável (evita TCC resetar a cada rebuild) ─────
CERT_CN="ClipRecall-Dev"
# Keychain dedicado — sem diálogos de permissão no import
SIGN_KC="$HOME/Library/Keychains/cliprecall-signing.keychain-db"
SIGN_KC_PASS="cliprecall-dev-local"

# Cria o keychain se não existir
if ! [ -f "$SIGN_KC" ]; then
    security create-keychain -p "$SIGN_KC_PASS" "$SIGN_KC"
    security set-keychain-settings "$SIGN_KC"   # sem timeout de lock
fi

# Garante que está desbloqueado
security unlock-keychain -p "$SIGN_KC_PASS" "$SIGN_KC" 2>/dev/null || true

# Adiciona à lista de search para o codesign encontrar
security list-keychains -d user -s "$SIGN_KC" \
    "$HOME/Library/Keychains/login.keychain-db" 2>/dev/null || true

# Cria o certificado se ainda não estiver no keychain
if ! security find-certificate -c "$CERT_CN" "$SIGN_KC" &>/dev/null 2>&1; then
    echo ""
    echo "🔏  Criando certificado de desenvolvimento (primeira vez)…"
    TMP=$(mktemp -d)

    cat > "$TMP/req.conf" << 'CONF'
[req]
default_bits       = 2048
prompt             = no
default_md         = sha256
distinguished_name = dn
x509_extensions    = ext

[dn]
CN = ClipRecall-Dev

[ext]
basicConstraints   = CA:FALSE
keyUsage           = critical, digitalSignature
extendedKeyUsage   = codeSigning
CONF

    openssl req -x509 -newkey rsa:2048 \
        -keyout "$TMP/key.pem" -out "$TMP/cert.pem" \
        -days 3650 -nodes -config "$TMP/req.conf" 2>/dev/null

    openssl pkcs12 -export \
        -out "$TMP/cert.p12" -inkey "$TMP/key.pem" -in "$TMP/cert.pem" \
        -passout pass:cliprecall-p12 -name "$CERT_CN" 2>/dev/null

    # Import no keychain dedicado — sem diálogo de GUI
    security import "$TMP/cert.p12" \
        -k "$SIGN_KC" -A -T /usr/bin/codesign -P "cliprecall-p12" 2>/dev/null

    # Pré-autoriza codesign sem precisar de diálogo de GUI na assinatura
    security set-key-partition-list \
        -S apple-tool:,apple:,codesign: \
        -s -k "$SIGN_KC_PASS" \
        "$SIGN_KC" &>/dev/null

    rm -rf "$TMP"
    echo "✅  Certificado criado."
fi

echo ""
echo "🔏  Assinando app…"
# Garante acesso sem diálogo antes de cada assinatura
security unlock-keychain -p "$SIGN_KC_PASS" "$SIGN_KC" 2>/dev/null || true
security set-key-partition-list \
    -S apple-tool:,apple:,codesign: \
    -s -k "$SIGN_KC_PASS" \
    "$SIGN_KC" &>/dev/null || true
codesign --force --deep --sign "$CERT_CN" --identifier com.local.cliprecall \
    --keychain "$SIGN_KC" \
    "$APP_BUNDLE" 2>/dev/null \
    && echo "✅  App assinado — permissões de tela serão mantidas entre atualizações."

# ── 5. Lançar ─────────────────────────────────────────────────────────────────
echo ""
kill $(pgrep -x ClipRecall) 2>/dev/null || true
# Espera o processo antigo sair — senão o `open` reativa a instância que está morrendo
for _ in $(seq 1 30); do pgrep -x ClipRecall >/dev/null || break; sleep 0.1; done
open "$APP_BUNDLE"

echo ""
echo "╔══════════════════════════════════════════╗"
echo "║  ClipRecall instalado e rodando!         ║"
echo "╠══════════════════════════════════════════╣"
echo "║  Atalho global: ⌘ + ⇧ + V              ║"
echo "║  Ou clique no ícone 📋 na barra         ║"
echo "╚══════════════════════════════════════════╝"
