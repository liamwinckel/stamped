#!/bin/bash
# Copies the latest Stamped web app into the Xcode project.
# Usage: ./update-web.sh [path-to-your-stamped-repo-clone]
# With no path, it downloads index.html from the live GitHub Pages site.
set -euo pipefail
cd "$(dirname "$0")"
SRC="${1:-..}"
if [ -n "$SRC" ] && [ -f "$SRC/index.html" ]; then
  cp "$SRC/index.html" Stamped/Web/index.html
else
  curl -fsSL "https://liamwinckel.github.io/stamped/index.html" -o Stamped/Web/index.html
fi
echo "Stamped/Web/index.html updated. Rebuild in Xcode."
