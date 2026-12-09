#!/usr/bin/env bash
# Instala gstack (github.com/garrytan/gstack) al abrir una sesión de Claude Code
# en la nube. En el Mac de Manuel no hace nada: solo actúa si CLAUDE_CODE_REMOTE=true.
#
# Configuración fijada:
#   - segunda revisión con Codex/OpenAI apagada (codex_reviews disabled)
#   - telemetría apagada; sin comprobación de versiones ni autoactualización
#   - paquete release (/build-check, /land-and-deploy, ...) además del Core-10
#   - guardia de comandos destructivos activa (PreToolUse en .claude/settings.json)
#     y skill /guard
#   - sin navegador (--no-browser): no descarga Chromium
#
# Nunca bloquea la sesión: cualquier fallo queda en ~/.gstack-nube.log y sale con 0.
# Si la instalación falla dos veces en la misma máquina, deja de reintentarlo.

[ "${CLAUDE_CODE_REMOTE:-}" = "true" ] || exit 0

# Versión auditada de gstack (v1.109.2.0, rama stable del 8/12/2026). Para
# actualizar, cambiar el SHA y volver a pasar el auditor de seguridad.
REV=746976e1d44a2f2c7ed774b7753bb05a03fc55d0
G="$HOME/.claude/skills/gstack"
LOG="$HOME/.gstack-nube.log"
HECHO="$HOME/.gstack/.nube-ok"        # contiene el SHA instalado
FALLOS="$HOME/.gstack/.nube-fallos"   # intentos fallidos con este SHA

# Bun lo instala setup en ~/.local/bin; que lo vean este script y la sesión.
export PATH="$HOME/.local/bin:$HOME/.bun/bin:$PATH"
if [ -n "${CLAUDE_ENV_FILE:-}" ] && ! grep -qs 'gstack-nube' "$CLAUDE_ENV_FILE"; then
  echo 'export PATH="$HOME/.local/bin:$HOME/.bun/bin:$PATH" # gstack-nube' >> "$CLAUDE_ENV_FILE"
fi

if [ "$(cat "$HECHO" 2>/dev/null)" = "$REV" ] && [ "$(git -C "$G" rev-parse HEAD 2>/dev/null)" = "$REV" ]; then
  echo "gstack: ya instalado en esta máquina (registro en $LOG)."
  exit 0
fi
n=$(grep -cx "$REV" "$FALLOS" 2>/dev/null || true)
if [ "${n:-0}" -ge 2 ]; then
  echo "gstack: la instalación falló dos veces en esta máquina; no se reintenta (ver $LOG)."
  exit 0
fi

mkdir -p "$HOME/.gstack" "$HOME/.claude/skills"
rm -f "$HECHO"
echo "$REV" >> "$FALLOS"   # se quita al terminar bien

{
  echo "== gstack-nube $(date -u +%FT%TZ)"
  if [ "$(git -C "$G" rev-parse HEAD 2>/dev/null)" != "$REV" ]; then
    rm -rf "$G"; mkdir -p "$G"
    git init -q "$G" \
      && git -C "$G" fetch -q --depth 1 https://github.com/garrytan/gstack.git "$REV" \
      && git -C "$G" checkout -q FETCH_HEAD || { rm -rf "$G"; exit 0; }
  fi
  [ "$(git -C "$G" rev-parse HEAD)" = "$REV" ] || { echo "SHA distinto, no se ejecuta"; exit 0; }

  C="$G/bin/gstack-config"
  # Privacidad antes de que setup ejecute nada.
  "$C" set telemetry off
  "$C" set codex_reviews disabled
  "$C" set destructive_guard on
  "$C" set update_check false
  "$C" set auto_upgrade false

  cd "$G" || exit 0
  GSTACK_INSTALL_BUN=1 ./setup --host claude --pack release --include guard \
    --destructive-guard --no-browser --no-plan-tune-hooks --no-skill-routing \
    --no-harness-auto --yes </dev/null
  rc=$?

  # La guardia la lanza el PreToolUse de .claude/settings.json del repo, que
  # Claude Code lee al arrancar; se quita la copia global para no duplicarla.
  "$G/bin/gstack-settings-hook" remove-source --source gstack-destructive-guard || true

  # Comprobación final de la configuración pedida.
  t=$("$C" get telemetry); c=$("$C" get codex_reviews); d=$("$C" get destructive_guard)
  u=$("$C" get update_check); a=$("$C" get auto_upgrade)
  echo "setup=$rc telemetry=$t codex_reviews=$c destructive_guard=$d update_check=$u auto_upgrade=$a"
  if [ "$rc" -eq 0 ] && [ "$t" = off ] && [ "$c" = disabled ] && [ "$d" = on ] \
     && [ "$u" = false ] && [ "$a" = false ] \
     && [ -x "$G/hosts/claude/hooks/destructive-guard-hook" ] \
     && [ -e "$HOME/.claude/skills/build-check" ] && [ -e "$HOME/.claude/skills/land-and-deploy" ]; then
    echo "$REV" > "$HECHO"
    rm -f "$FALLOS"
  fi
} >>"$LOG" 2>&1

if [ "$(cat "$HECHO" 2>/dev/null)" = "$REV" ]; then
  echo "gstack: instalado (telemetría y Codex apagados, paquete release y guardia activos)."
else
  echo "gstack: la instalación no terminó; ver $LOG."
fi
exit 0
