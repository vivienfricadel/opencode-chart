# opencode-chart

A generic Helm chart for running an [OpenCode](https://opencode.ai) server in managed-service mode so `opencode pair` works behind an Ingress.

## What it deploys

- One `Deployment` running `opencode serve --service`.
- A `ClusterIP` `Service` on port `4000`.
- A dedicated `ServiceAccount` with service-account token automounting disabled.
- Three `PersistentVolumeClaim`s for config, data, and workspace state (or existing claims of your choosing).
- An optional `Ingress` with generic multi-host, multi-path, and TLS configuration.
- An optional `ConfigMap` with an `opencode-pair` helper when Ingress hosts are configured.

The chart is designed for a single OpenCode instance. It uses hardened non-root security contexts, read-only root filesystems, and `Recreate` rollouts because the default PVCs are `ReadWriteOnce`.

## Requirements

- Kubernetes cluster with `ReadWriteOnce` storage support.
- Helm 3.
- An Ingress controller if `ingress.enabled` is `true` (the chart is tested with Traefik).
- A Secret containing the server password. Additional keys in the same Secret are loaded into the container via `envFrom`, which is useful for model provider API keys.

## Install

Create the namespace and the password secret first. The Secret name and password key are configurable through `existingSecret`.

```sh
kubectl create namespace opencode

kubectl -n opencode create secret generic opencode-api-keys \
  --from-literal=password='change-me' \
  --from-literal=ANTHROPIC_API_KEY='<optional-provider-key>'
```

Example `my-values.yaml`:

```yaml
existingSecret:
  name: opencode-api-keys
  passwordKey: password

ingress:
  enabled: true
  className: traefik
  annotations:
    traefik.ingress.kubernetes.io/router.entrypoints: websecure
    traefik.ingress.kubernetes.io/router.tls: "true"
  hosts:
    - host: opencode.example.com
      paths:
        - path: /
          pathType: Prefix
  tls:
    - secretName: opencode-tls
      hosts:
        - opencode.example.com
```

Install or upgrade the release:

```sh
helm upgrade --install opencode . \
  --namespace opencode \
  -f my-values.yaml
```

The chart can also be used directly as an Argo CD Application source from the repository root (`path: .`).

## Pairing

When `ingress.enabled` is `true` and `ingress.hosts` is non-empty, the chart derives `OPENCODE_PAIR_URLS` from the configured hosts as `https://<host>` values and installs an `opencode-pair` helper at `/opt/opencode/bin`:

```sh
kubectl -n opencode exec deploy/opencode -- opencode-pair
```

The helper is non-interactive. It prints and runs `opencode pair --url <url>` for every configured host, so each host gets its own one-time pairing link/QR code:

```text
opencode pair --url https://opencode.example.com
...
```

Passing `--url` or `--remote` to `opencode-pair` bypasses the host loop and forwards the arguments directly to `opencode pair`. The helper is only rendered and mounted when pairing URLs are configured. Changes to the generated helper ConfigMap trigger a Deployment rollout through a Pod template checksum annotation.

## Values

Values are validated against [`values.schema.json`](values.schema.json) during `helm lint`, `helm template`, and install/upgrade. Unknown properties, invalid types, malformed Kubernetes quantities/hostnames, invalid Ingress path types, and enabling Ingress without hosts are rejected.

| Value | Default | Description |
| --- | --- | --- |
| `image.repository` | `ghcr.io/anomalyco/opencode` | OpenCode container image repository. |
| `image.tag` | `""` | Image tag. Defaults to `Chart.appVersion` (`2.6.7`). |
| `image.pullPolicy` | `IfNotPresent` | Image pull policy. |
| `imagePullSecrets` | `[]` | Optional list of image pull secrets. |
| `existingSecret.name` | `opencode-api-keys` | Secret referenced for `OPENCODE_SERVER_PASSWORD` and loaded with `envFrom`. |
| `existingSecret.passwordKey` | `password` | Key in `existingSecret.name` holding the server password. |
| `fileWatcher.enabled` | `false` | Disable the file watcher by setting `OPENCODE_FILEWATCHER_DISABLE=true`, avoiding an OpenCode 2.6.7 watcher deadlock. |
| `persistence.config.existingClaim` | `""` | Use an existing config PVC; otherwise the chart creates `<release>-config`. |
| `persistence.config.size` | `1Gi` | Requested size for the config PVC. |
| `persistence.config.storageClass` | `""` | Optional storage class for the config PVC. |
| `persistence.data.existingClaim` | `""` | Use an existing data PVC; otherwise the chart creates `<release>-data`. |
| `persistence.data.size` | `10Gi` | Requested size for the data PVC. |
| `persistence.data.storageClass` | `""` | Optional storage class for the data PVC. |
| `persistence.workspace.existingClaim` | `""` | Use an existing workspace PVC; otherwise the chart creates `<release>-workspace`. |
| `persistence.workspace.size` | `10Gi` | Requested size for the workspace PVC. |
| `persistence.workspace.storageClass` | `""` | Optional storage class for the workspace PVC. |
| `resources.requests.cpu` | `500m` | CPU request. |
| `resources.requests.memory` | `1Gi` | Memory request. |
| `resources.limits.cpu` | `"2"` | CPU limit. |
| `resources.limits.memory` | `4Gi` | Memory limit. |
| `ingress.enabled` | `false` | Enable the Ingress and pairing helper. |
| `ingress.className` | `""` | Optional Ingress class name. |
| `ingress.annotations` | `{}` | Annotations added to the Ingress (for example Traefik or cert-manager annotations). |
| `ingress.hosts` | `[]` | List of `{host, paths: [{path, pathType}]}` entries. Required when Ingress is enabled. |
| `ingress.tls` | `[]` | Generic Ingress TLS list, for example `[{secretName, hosts}]`. |

## Storage and lifecycle

The Deployment is fixed to `replicas: 1` with a `Recreate` strategy and `revisionHistoryLimit: 1`. OpenCode keeps local state and uses `ReadWriteOnce` PVCs, so it must not run multiple replicas sharing state.

Persistence layout:

- Config PVC: `/home/opencode/.config/opencode`
- Data PVC: `/home/opencode/.local/share/opencode`
- Workspace PVC: `/workspace`
- `emptyDir` volumes: `/home/opencode` and `/tmp`

An init container runs `opencode service set hostname 0.0.0.0`, port `4000`, and sets the service password before the main container starts.

## Security

The official image defaults to root. This chart runs both the init container and OpenCode as UID/GID `1000` with `fsGroup: 1000`, `runAsNonRoot: true`, `allowPrivilegeEscalation: false`, a read-only root filesystem, all capabilities dropped, and the `RuntimeDefault` seccomp profile. The ServiceAccount does not automount an API token.

## Ingress and TLS

The chart creates only the `Ingress` resource; it does not manage `Issuer`, `ClusterIssuer`, or `Certificate` resources. Use annotations and the generic `ingress.tls` list to integrate with your ingress controller and certificate management.

Health probes check `http://127.0.0.1:4000/api/info` with basic authentication derived from `OPENCODE_SERVER_PASSWORD`.

## Validation

```sh
helm lint .
helm template opencode .
```

The chart uses `values.schema.json` (JSON Schema draft-07), so invalid values fail before templates are rendered. For Ingress and pairing behavior, render with a values file that enables `ingress.hosts` and verify `OPENCODE_PAIR_URLS`, the `<release>-cli` ConfigMap, and the Deployment checksum annotation.

## License

Apache-2.0. See [LICENSE](LICENSE).
