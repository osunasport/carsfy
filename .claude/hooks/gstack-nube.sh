#!/usr/bin/env bash
# Instala gstack (github.com/garrytan/gstack) al abrir una sesión de Claude Code
# en la nube. En el Mac de Manuel no hace nada: solo actúa si CLAUDE_CODE_REMOTE=true.

# Configuración fijada:
#   - segunda revisión con Codex/OpenAI apagada (codex_reviews disabled)
#   - telemetría apagada (telemetry off)
#   - paquete release (/build-check, /land-and-deploy, ...) además del Core-10
#   - guardia de comandos destructivos activa (PreToolUse en .claude/settings.json) y skill /guard
#   - sin comprobación de versiones ni autoactualización (commit fijado abajo)

# Nunca bloquea la sesión: cualquier fallo queda en ~/.gstack-nube.log y sale con 0.

[ "${CLAUDE_CODE_REMOTE:-}" = "true" ] || [ "${GSTACK_NUBE_FORZAR:-}" = "1" ] || exit 0

# Versión auditada de gstack (v1.109.2.0, rama stable del 8/12/2026). Para
# actualizar, cambiar el SHA y volver a pasar el auditor de seguridad.
REV=746976e1d44a2f2c7ed774b7753bb05a03fc55d0
G="$HOME/.claude/skills/gstack"
# Bun lo instala setup en ~/.local/bin; que lo vean este script y la sesión.
export PATH="$HOME/.local/bin:$HOME/.bun/bin:$PATH"
if [ -n "${CLAUDE_ENV_FILE:-}" ] && ! grep -qs 'gstack-nube' "$CLAUDE_ENV_FILE"; then
  echo 'export PATH="$HOME/.local/bin:$HOME/.bun/bin:$PATH" # gstack-nube' >> "$CLAUDE_ENV_FILE"
fi
LOG="$HOME/.gstack-nube.log"
HECHO="$HOME/.gstack/.nube-ok"

if [ -f "$HECHO" ] && [ "$(git -C "$G" rev-parse HEAD 2>/dev/null)" = "$REV" ]; then
  echo "gstack: ya instalado en esta máquina (registro en $LOG)."
  exit 0
fi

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
  # Sin consultas de versión ni autoactualización: se queda en el SHA auditado.
  "$C" set update_check false
  "$C" set auto_upgrade false

  cd "$G" || exit 0
  GSTACK_INSTALL_BUN=1 ./setup --host claude --pack release --include guard \
    --destructive-guard --no-plan-tune-hooks --no-skill-routing \
    --no-harness-auto --yes </dev/null

  # La guardia la lanza el PreToolUse de .claude/settings.json del repo, que
  # Claude Code lee al arrancar; se quita la copia global para no duplicarla.
  "$G/bin/gstack-settings-hook" remove-source --source gstack-destructive-guard || true

  # Comprobación final de los cuatro ajustes.
  t=$("$C" get telemetry); c=$("$C" get codex_reviews); d=$("$C" get destructive_guard)
  u=$("$C" get update_check)
  echo "telemetry=$t codex_reviews=$c destructive_guard=$d update_check=$u"
  if [ "$t" = "off" ] && [ "$c" = "disabled" ] && [ -e "$HOME/.claude/skills/build-check" ] \
     && [ -e "$HOME/.claude/skills/land-and-deploy" ]; then
    mkdir -p "$(dirname "$HECHO")" && date -u +%FT%TZ > "$HECHO"
  fi
} >>"$LOG" 2>&1

if [ -f "$HECHO" ]; then
  echo "gstack: instalado (telemetría y Codex apagados, paquete release y guardia activos)."
else
  echo "gstack: la instalación no terminó; ver $LOG."
fi
exit 0
