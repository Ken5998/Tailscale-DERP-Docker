#!/bin/sh
set -eu

project_dir=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$project_dir"

docker compose pull tailscale-derp
docker compose up -d --remove-orphans tailscale-derp
