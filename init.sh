#!/bin/sh
set -eu

: "${TAILSCALE_DERP_HOSTNAME:?TAILSCALE_DERP_HOSTNAME is required}"
: "${TAILSCALE_DERP_VERIFY_CLIENTS:=true}"
: "${TAILSCALE_DERP_CERTMODE:=letsencrypt}"

state_dir=/var/lib/tailscale
socket=/var/run/tailscale/tailscaled.sock
cert_dir="/root/derper/${TAILSCALE_DERP_HOSTNAME}"

mkdir -p "$state_dir" "$(dirname "$socket")" "$cert_dir"

tailscaled \
  --state="$state_dir/tailscaled.state" \
  --socket="$socket" &
tailscaled_pid=$!

cleanup() {
  if [ -n "${derper_pid:-}" ]; then
    kill "$derper_pid" 2>/dev/null || true
    wait "$derper_pid" 2>/dev/null || true
  fi
  kill "$tailscaled_pid" 2>/dev/null || true
  wait "$tailscaled_pid" 2>/dev/null || true
}
trap cleanup EXIT INT TERM

# Avoid racing `tailscale up` against creation of the local daemon socket.
attempt=0
until [ -S "$socket" ]; do
  if ! kill -0 "$tailscaled_pid" 2>/dev/null; then
    echo "tailscaled exited before creating its socket" >&2
    wait "$tailscaled_pid"
    exit 1
  fi
  attempt=$((attempt + 1))
  if [ "$attempt" -ge 30 ]; then
    echo "tailscaled did not become ready within 30 seconds" >&2
    exit 1
  fi
  sleep 1
done

if tailscale --socket="$socket" status --json \
  | grep -q '"BackendState"[[:space:]]*:[[:space:]]*"Running"'; then
  echo "Using the existing Tailscale identity from $state_dir"
elif [ -n "${TAILSCALE_AUTH_KEY:-}" ]; then
  tailscale --socket="$socket" up \
    --accept-routes=true \
    --accept-dns=true \
    --auth-key="$TAILSCALE_AUTH_KEY"
else
  echo "TAILSCALE_AUTH_KEY is required until this node has authenticated" >&2
  exit 1
fi

# Do not pass --bootstrap-dns-names: since Tailscale 1.106 derper refuses to
# start unless every entry is one of Tailscale's own hostnames, and clients
# never ask a custom relay for its own name. Keep these flags in sync with the
# smoke test in .github/workflows/docker-publish.yml.
derper \
  --hostname="$TAILSCALE_DERP_HOSTNAME" \
  --certmode="$TAILSCALE_DERP_CERTMODE" \
  --certdir="$cert_dir" \
  --stun \
  --verify-clients="$TAILSCALE_DERP_VERIFY_CLIENTS" &
derper_pid=$!

# Keep the shell as PID 1 so both long-running processes receive a clean stop.
wait "$derper_pid"
