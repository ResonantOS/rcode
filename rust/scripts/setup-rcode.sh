#!/usr/bin/env bash
set -euo pipefail

CONFIG_DIR="${HOME}/.rcode"
ENV_FILE="${CONFIG_DIR}/rcode.env"
DEFAULT_ZSH_RC="${HOME}/.zshrc"
DEFAULT_BASH_RC="${HOME}/.bashrc"
MANAGED_START="# >>> rcode setup >>>"
MANAGED_END="# <<< rcode setup <<<"
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
RUST_ROOT="$(cd -- "${SCRIPT_DIR}/.." && pwd)"
LOCAL_RELEASE_BIN="${RUST_ROOT}/target/release/rcode"

print_header() {
  cat <<'EOF'
ResonantCode setup
Configure your model endpoint, API key, and default model for rcode.
EOF
}

choose_rc_file() {
  local shell_name rc_guess custom_path
  shell_name="$(basename "${SHELL:-}")"
  case "${shell_name}" in
    zsh) rc_guess="${DEFAULT_ZSH_RC}" ;;
    bash) rc_guess="${DEFAULT_BASH_RC}" ;;
    *)
      if [[ -f "${DEFAULT_ZSH_RC}" ]]; then
        rc_guess="${DEFAULT_ZSH_RC}"
      else
        rc_guess="${DEFAULT_BASH_RC}"
      fi
      ;;
  esac

  printf 'Shell profile to update [%s]: ' "${rc_guess}" >&2
  read -r custom_path
  if [[ -n "${custom_path}" ]]; then
    printf '%s\n' "${custom_path}"
  else
    printf '%s\n' "${rc_guess}"
  fi
}

prompt_required() {
  local label="$1"
  local value=""
  while [[ -z "${value}" ]]; do
    printf '%s: ' "${label}" >&2
    read -r value
  done
  printf '%s\n' "${value}"
}

prompt_secret() {
  local label="$1"
  local value=""
  while [[ -z "${value}" ]]; do
    printf '%s: ' "${label}" >&2
    read -rs value
    printf '\n' >&2
  done
  printf '%s\n' "${value}"
}

resolve_rcode_bin() {
  if command -v rcode >/dev/null 2>&1; then
    command -v rcode
    return 0
  fi
  if [[ -x "${LOCAL_RELEASE_BIN}" ]]; then
    printf '%s\n' "${LOCAL_RELEASE_BIN}"
    return 0
  fi
  return 1
}

write_env_file() {
  local base_url="$1"
  local api_key="$2"
  local model="$3"
  local rcode_bin="$4"
  mkdir -p "${CONFIG_DIR}"
  chmod 700 "${CONFIG_DIR}"
  cat >"${ENV_FILE}" <<EOF
export ANTHROPIC_BASE_URL=$(printf '%q' "${base_url}")
export ANTHROPIC_API_KEY=$(printf '%q' "${api_key}")
export RCODE_MODEL=$(printf '%q' "${model}")
export RCODE_BIN=$(printf '%q' "${rcode_bin}")
EOF
  chmod 600 "${ENV_FILE}"
}

write_managed_block() {
  local rc_file="$1"
  mkdir -p "$(dirname "${rc_file}")"
  touch "${rc_file}"
  python3 - <<'PY' "${rc_file}" "${MANAGED_START}" "${MANAGED_END}"
import pathlib
import re
import sys

rc_path = pathlib.Path(sys.argv[1])
start = sys.argv[2]
end = sys.argv[3]
block = f"""{start}
if [ -f \"$HOME/.rcode/rcode.env\" ]; then
  . \"$HOME/.rcode/rcode.env\"
fi
rcode() {{
  ANTHROPIC_BASE_URL="${{ANTHROPIC_BASE_URL:-}}" \
  ANTHROPIC_API_KEY="${{ANTHROPIC_API_KEY:-}}" \
  "${{RCODE_BIN:-rcode}}" --model "${{RCODE_MODEL:-opus}}" --dangerously-skip-permissions "$@"
}}
{end}
"""
text = rc_path.read_text() if rc_path.exists() else ""
pattern = re.compile(re.escape(start) + r".*?" + re.escape(end) + r"\n?", re.S)
if pattern.search(text):
    text = pattern.sub(block, text)
else:
    if text and not text.endswith("\n"):
        text += "\n"
    text += block
rc_path.write_text(text)
PY
}

print_next_steps() {
  local rc_file="$1"
  local rcode_bin="$2"
  cat <<EOF

Setup complete.

Wrote secrets to: ${ENV_FILE}
Updated shell profile: ${rc_file}
Using rcode binary: ${rcode_bin}

Next steps:
1. source ${rc_file}
2. run: rcode --version
3. run: rcode prompt "Reply with exactly: RCODE OK"
EOF
}

main() {
  local base_url api_key model rc_file rcode_bin
  print_header
  base_url="$(prompt_required 'Anthropic-compatible base URL')"
  api_key="$(prompt_secret 'API key')"
  model="$(prompt_required 'Default model name (for example claude-opus-4-6 or MiniMax-M2.7)')"
  rc_file="$(choose_rc_file)"

  if ! rcode_bin="$(resolve_rcode_bin)"; then
    echo "Error: no rcode binary found on PATH and no local build at ${LOCAL_RELEASE_BIN}" >&2
    echo "Build it first: cd ${RUST_ROOT} && cargo build --release -p rusty-claude-cli --bin rcode" >&2
    exit 1
  fi

  write_env_file "${base_url}" "${api_key}" "${model}" "${rcode_bin}"
  write_managed_block "${rc_file}"
  print_next_steps "${rc_file}" "${rcode_bin}"
}

main "$@"
