#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

GAME_BIN="$SCRIPT_DIR/ocugamejam2026.x86_64"
VENV_DIR="$SCRIPT_DIR/.venv"
VENV_PY="$VENV_DIR/bin/python3"
REQ_FILE="$SCRIPT_DIR/scraper/requirements.txt"

pick_python() {
	if [[ -x "$VENV_PY" ]]; then
		echo "$VENV_PY"
		return
	fi
	if command -v python3 >/dev/null 2>&1; then
		echo "python3"
		return
	fi
	if command -v python >/dev/null 2>&1; then
		echo "python"
		return
	fi
}

install_python() {
	if command -v apt-get >/dev/null 2>&1; then
		sudo apt-get update && sudo apt-get install -y python3 python3-venv
		return
	fi
	if command -v dnf >/dev/null 2>&1; then
		sudo dnf install -y python3 python3-pip
		return
	fi
	if command -v pacman >/dev/null 2>&1; then
		sudo pacman -Sy --noconfirm python
		return
	fi
	if command -v zypper >/dev/null 2>&1; then
		sudo zypper --non-interactive install python3 python3-pip
		return
	fi
	return 1
}

if [[ ! -f "$GAME_BIN" ]]; then
	echo "Could not find game binary: $GAME_BIN"
	exit 1
fi

chmod +x "$GAME_BIN"

PYTHON_CMD="$(pick_python || true)"
if [[ -z "$PYTHON_CMD" ]]; then
	echo "Python not found. Attempting to install..."
	install_python || true
	PYTHON_CMD="$(pick_python || true)"
fi

if [[ -z "$PYTHON_CMD" ]]; then
	echo "Python 3 could not be found or installed automatically."
	echo "Please install Python 3 and run this script again."
	exit 1
fi

if [[ ! -x "$VENV_PY" ]]; then
	echo "Creating local Python virtual environment..."
	"$PYTHON_CMD" -m venv "$VENV_DIR"
fi

echo "Installing required Python packages..."
"$VENV_PY" -m pip install --upgrade pip >/dev/null
if [[ -f "$REQ_FILE" ]]; then
	"$VENV_PY" -m pip install -r "$REQ_FILE"
else
	"$VENV_PY" -m pip install requests beautifulsoup4
fi

# shellcheck disable=SC1091
source "$VENV_DIR/bin/activate"

echo "Starting game..."
exec "$GAME_BIN"
