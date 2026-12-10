#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

TAPFLOW_VERSION="0.33.0"
TAPFLOW_PREFIX="${TAPFLOW_PREFIX:-$HOME/.local/tapflow}"
TAPFLOW_DATA_DIR="${TAPFLOW_DATA_DIR:-$HOME/.tapflow}"
TAPFLOW_BIN="$TAPFLOW_PREFIX/node_modules/.bin/tapflow"
TAPFLOW_MCP_BIN="$TAPFLOW_PREFIX/node_modules/.bin/tapflow-mcp"
MCP_CONFIG_FILE="$REPO_ROOT/.mcp.json"
DEFAULT_RELAY_URL="ws://localhost:4000"

setup_mobile_env() {
  local sdk_dir="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
  if [[ -d "$sdk_dir" ]]; then
    export ANDROID_HOME="$sdk_dir"
    export ANDROID_SDK_ROOT="$sdk_dir"
    export PATH="$sdk_dir/platform-tools:$sdk_dir/emulator:$sdk_dir/cmdline-tools/latest/bin:$PATH"
  fi
  if [[ -z "${JAVA_HOME:-}" && -d "/Applications/Android Studio.app/Contents/jbr/Contents/Home" ]]; then
    export JAVA_HOME="/Applications/Android Studio.app/Contents/jbr/Contents/Home"
    export PATH="$JAVA_HOME/bin:$PATH"
  fi
  export PATH="$TAPFLOW_PREFIX/node_modules/.bin:$PATH"
}

require_installed() {
  if [[ ! -x "$TAPFLOW_BIN" ]]; then
    echo "Tapflow is not installed at $TAPFLOW_PREFIX. Run: $0 install" >&2
    exit 1
  fi
}

cmd_install() {
  setup_mobile_env
  mkdir -p "$TAPFLOW_PREFIX"
  echo "Installing tapflow@$TAPFLOW_VERSION and @tapflowio/mcp-server@$TAPFLOW_VERSION into $TAPFLOW_PREFIX..."
  npm install --prefix "$TAPFLOW_PREFIX" --no-save \
    "tapflow@$TAPFLOW_VERSION" \
    "@tapflowio/mcp-server@$TAPFLOW_VERSION"
  echo "Installed successfully."
}

cmd_doctor() {
  setup_mobile_env
  require_installed
  "$TAPFLOW_BIN" doctor "$@"
}

cmd_setup() {
  setup_mobile_env
  require_installed
  "$TAPFLOW_BIN" setup "$@"
}

cmd_start() {
  setup_mobile_env
  require_installed
  "$TAPFLOW_BIN" start "$@"
}

cmd_mcp_config() {
  local token="${1:-${TAPFLOW_TOKEN:-tflw_pat_YOUR_TOKEN_HERE}}"
  local relay_url="${TAPFLOW_RELAY_URL:-$DEFAULT_RELAY_URL}"
  local mcp_cmd="$TAPFLOW_MCP_BIN"

  if [[ ! -x "$mcp_cmd" ]]; then
    mcp_cmd="npx"
  fi

  if [[ "$mcp_cmd" == "npx" ]]; then
    cat >"$MCP_CONFIG_FILE" <<EOF
{
  "mcpServers": {
    "tapflow": {
      "command": "npx",
      "args": ["@tapflowio/mcp-server"],
      "env": {
        "TAPFLOW_RELAY_URL": "$relay_url",
        "TAPFLOW_TOKEN": "$token"
      }
    }
  }
}
EOF
  else
    cat >"$MCP_CONFIG_FILE" <<EOF
{
  "mcpServers": {
    "tapflow": {
      "command": "$mcp_cmd",
      "args": [],
      "env": {
        "TAPFLOW_RELAY_URL": "$relay_url",
        "TAPFLOW_TOKEN": "$token"
      }
    }
  }
}
EOF
  fi

  echo "Wrote $MCP_CONFIG_FILE"
  echo "Use the same 'tapflow' block in Antigravity MCP settings if configuring globally."
}

cmd_status() {
  setup_mobile_env
  echo "TAPFLOW_PREFIX: $TAPFLOW_PREFIX ($( [[ -d "$TAPFLOW_PREFIX" ]] && echo 'present' || echo 'absent' ))"
  echo "tapflow bin:    $( [[ -x "$TAPFLOW_BIN" ]] && "$TAPFLOW_BIN" --version 2>/dev/null || echo 'absent' )"
  echo "tapflow-mcp:    $( [[ -x "$TAPFLOW_MCP_BIN" ]] && echo 'present' || echo 'absent' )"
  echo "TAPFLOW_DATA:   $TAPFLOW_DATA_DIR ($( [[ -d "$TAPFLOW_DATA_DIR" ]] && echo 'present' || echo 'absent' ))"
  echo "Project .mcp:   $MCP_CONFIG_FILE ($( [[ -f "$MCP_CONFIG_FILE" ]] && echo 'present' || echo 'absent' ))"
  echo "adb:            $(command -v adb || echo 'missing')"
  echo "emulator:       $(command -v emulator || echo 'missing')"
  echo "xcrun:          $(command -v xcrun || echo 'missing')"
}

cmd_uninstall() {
  echo "Stopping any running tapflow processes..."
  pkill -f "$TAPFLOW_PREFIX" 2>/dev/null || true
  pkill -f "tapflow-agent" 2>/dev/null || true
  pkill -f "tapflow-mcp" 2>/dev/null || true

  if [[ -d "$TAPFLOW_PREFIX" ]]; then
    rm -rf "$TAPFLOW_PREFIX"
    echo "Removed $TAPFLOW_PREFIX"
  fi

  if [[ -d "$TAPFLOW_DATA_DIR" ]]; then
    rm -rf "$TAPFLOW_DATA_DIR"
    echo "Removed $TAPFLOW_DATA_DIR"
  fi

  if [[ -d "$HOME/.config/tapflow" ]]; then
    rm -rf "$HOME/.config/tapflow"
    echo "Removed $HOME/.config/tapflow"
  fi

  if [[ -f "$MCP_CONFIG_FILE" ]]; then
    rm -f "$MCP_CONFIG_FILE"
    echo "Removed $MCP_CONFIG_FILE"
  fi

  local global_mcp="$HOME/.gemini/config/mcp_config.json"
  if [[ -f "$global_mcp" ]] && command -v python3 >/dev/null 2>&1; then
    python3 -c '
import json, pathlib
p = pathlib.Path("'"$global_mcp"'")
d = json.loads(p.read_text())
if "tapflow" in d.get("mcpServers", {}):
    del d["mcpServers"]["tapflow"]
    p.write_text(json.dumps(d, indent=2) + "\n")
    print("Removed tapflow from " + str(p))
'
  fi

  echo "Clean uninstall complete."
}

usage() {
  cat <<EOF
Usage: $0 <command> [args]

Commands:
  install             Install tapflow and @tapflowio/mcp-server into $TAPFLOW_PREFIX
  doctor              Run tapflow doctor with Android SDK PATH configured
  setup               Run tapflow setup
  start               Start local tapflow relay and Mac agent
  mcp-config [token]  Write .mcp.json for this project (gitignored)
  status              Show installation and toolchain status
  uninstall           Stop tapflow processes and remove all installed files and data
EOF
}

case "${1:-}" in
  install) shift; cmd_install "$@" ;;
  doctor) shift; cmd_doctor "$@" ;;
  setup) shift; cmd_setup "$@" ;;
  start) shift; cmd_start "$@" ;;
  mcp-config) shift; cmd_mcp_config "$@" ;;
  status) shift; cmd_status "$@" ;;
  uninstall) shift; cmd_uninstall "$@" ;;
  *) usage; exit 1 ;;
esac
