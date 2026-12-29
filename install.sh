#!/usr/bin/env bash
# Installs claudent to /usr/local/bin.
set -euo pipefail

source_dir=$(cd "$(dirname "$0")" && pwd)
sudo mkdir -p /usr/local/bin
sudo install -m 755 "$source_dir/claudent" /usr/local/bin/claudent
echo "Installed. Run 'claudent help' to get started."
