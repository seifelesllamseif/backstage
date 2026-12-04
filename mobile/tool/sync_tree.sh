#!/bin/sh
# The tree renderer lives in the website (public/tree/). The app bundles a
# copy so it works offline and loads instantly; re-run after changing it.
set -e
cd "$(dirname "$0")/.."
cp ../public/tree/three.min.js ../public/tree/OrbitControls.js ../public/tree/tree.js ../public/tree/embed.html assets/tree/
echo "synced tree renderer into assets/tree"
