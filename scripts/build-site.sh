#!/bin/bash
# Copies the widget into the website (docs/), so the landing page's live pack is the same code as the app's.
# Run after changing anything in web/, then commit docs/. GitHub Pages serves docs/ from the main branch.
set -euo pipefail
cd "$(dirname "$0")/.."
rm -rf docs/pack docs/fonts
mkdir -p docs
cp -R web docs/pack
cp -R web/fonts docs/fonts
touch docs/.nojekyll
echo "Site ready in docs/ (open docs/index.html via: python3 -m http.server -d docs)"
