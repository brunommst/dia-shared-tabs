#!/bin/zsh
# Copy SharedTabs/ into the DiaTweaks local folder, build it, and check it built.
set -e
cd "$(dirname "$0")/.."
dest="$HOME/Library/Application Support/DiaPatches/local/SharedTabs/"
mkdir -p "$dest"
rsync -a --delete --exclude '.DS_Store' SharedTabs/ "$dest"
diatweaks local build
line=$(diatweaks local list | grep -E '^SharedTabs ' || true)
echo "$line"
if [[ "$line" != *ready* && "$line" != *loaded* ]]; then
    echo "SharedTabs did not build" >&2
    exit 1
fi
