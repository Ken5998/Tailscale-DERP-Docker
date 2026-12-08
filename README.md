# Tailscale DERP Docker

A small container for running a private Tailscale DERP relay with client
verification. It runs `tailscale`, `tailscaled`, and `derper`, built from the
same stable Tailscale release with explicitly patched security dependencies.

> [!IMPORTANT]
> Running a custom DERP server is an advanced Tailscale deployment. Read the
> [official DERP documentation](https://tailscale.com/docs/reference/derp-servers/)
> and keep the image updated.

## Images and update policy

Images are published to:

```text
ghcr.io/ken5998/tailscale-derp-docker
```

The GitHub Actions workflow runs on every change and every Monday. It:

- resolves the current release from Tailscale's stable package channel;
- builds and scans an `amd64` candidate with Trivy;
- refuses to publish when fixable high or critical vulnerabilities are found;
- publishes `linux/amd64` and `linux/arm64` images;
- attaches SBOM and provenance attestations and signs the image with Cosign;
- publishes `latest`, the Tailscale version (for example `1.106.4`), and a
  commit-specific `sha-...` tag.

The Dockerfile defaults to Tailscale `1.106.4` for local builds.
CI passes the current stable version explicitly. The Go builder automatically
downloads a newer toolchain if required by that release. Security dependency
build arguments set minimum versions without downgrading newer upstream
dependencies. Every image must pass the vulnerability gate.

## Requirements

- A Linux host with Docker Engine and Docker Compose
- `/dev/net/tun`
- TCP ports 80 and 443, and UDP port 3478, open to the internet
- A public DNS record for the DERP hostname pointing at the host
- A Tailscale auth key for initial enrollment

## Configure

```bash
cp .env.example .env
```

Edit `.env`:

```dotenv
TAILSCALE_DERP_HOSTNAME=derp.example.com
TAILSCALE_DERP_VERIFY_CLIENTS=true
TAILSCALE_DERP_CERTMODE=letsencrypt
TAILSCALE_AUTH_KEY=tskey-auth-REPLACE_ME
```

`TAILSCALE_AUTH_KEY` is required **only for the first start**, when the container
registers itself as a machine in your tailnet. Once the machine appears in the
Tailscale admin console and `./config/tailscaled.state` has been created, remove
the key from `.env` or leave it empty:

```dotenv
TAILSCALE_AUTH_KEY=
```

Future container restarts and image updates reuse the identity stored in the
`config` volume and do not need another auth key. Expiration of the original
auth key does not deauthorize a machine that has already enrolled; device key
expiry is managed separately in the Tailscale admin console.

Never commit `.env`; it is already ignored by Git.

If a restart creates another machine in the Tailscale admin console, verify that
`./config/tailscaled.state` exists on the VM and that the same repository
directory is used for every `docker compose` invocation. Do not delete the
`config` directory during updates.

## Start or update a VM

```bash
docker compose pull
docker compose up -d --remove-orphans
docker compose logs -f tailscale-derp
```

To deploy an immutable version instead of the moving `latest` tag, change the
Compose image to a version produced by the workflow:

```yaml
image: ghcr.io/ken5998/tailscale-derp-docker:1.106.4
```

Apply the same pull-and-recreate sequence to each VM. Update one VM first,
confirm it is healthy with `tailscale netcheck`, then update the second one.

## Automatic weekly updates

The repository includes `scripts/update-container.sh`. It pulls the current
image and asks Compose to reconcile the service; Compose leaves the container
alone when the image has not changed.

On each VM, install a weekly root cron entry from the repository directory:

```bash
sudo crontab -e
```

For a checkout stored in `/opt/Tailscale-DERP-Docker`, add:

```cron
17 6 * * 1 /opt/Tailscale-DERP-Docker/scripts/update-container.sh >> /var/log/tailscale-derp-update.log 2>&1
```

The GitHub workflow checks and publishes the current stable Tailscale release
on Monday at 03:17 UTC. Change the path and time to match your deployment and
timezone; 06:17 provides margin for both CET and CEST hosts.

## Build locally

```bash
docker build --build-arg TAILSCALE_VERSION=1.106.4 \
  -t tailscale-derp-docker:1.106.4 .
```

## Tailnet DERP map

Add a region for each relay to the DERP map in your tailnet policy. Region IDs
must be unique. A minimal single-node example is:

```json
"derpMap": {
  "Regions": {
    "900": {
      "RegionID": 900,
      "RegionCode": "my-derp",
      "RegionName": "My DERP",
      "Nodes": [
        {
          "Name": "1",
          "RegionID": 900,
          "HostName": "derp.example.com",
          "DERPPort": 443,
          "STUNPort": 3478
        }
      ]
    }
  }
}
```

Avoid setting `OmitDefaultRegions` until both custom relays have been tested;
keeping Tailscale's regions provides a fallback during maintenance or failure.

Check the active map and latency from a client with:

```bash
tailscale netcheck
```
