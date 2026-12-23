# AGENTS.md

## Repository layout

- This repository contains a single Helm chart at the repository root: `Chart.yaml`, `values.yaml`, `values.schema.json`, and `templates/`.
- `README.md` is the user-facing documentation. Keep its behavior descriptions and values table in sync with chart changes.
- `values.schema.json` validates values with JSON Schema draft-07 during Helm lint/template/install.
- The chart is consumed by the `lefistonchevreuil/gitops` repository, where the Argo CD `opencode` Application points at `https://github.com/vivienfricadel/opencode-chart`, `path: .`, `targetRevision: master`.
- There are no subcharts, application sources, or automated CI workflows currently. Validation is manual with Helm (tested with Helm v3.17).

## Chart contract

- Deploy OpenCode `ghcr.io/anomalyco/opencode` (currently `2.6.7`, `appVersion` in `Chart.yaml`) in managed-service mode with `opencode serve --service`.
- The init container runs `opencode service set hostname "0.0.0.0"`, `port "4000"`, and `password "$OPENCODE_SERVER_PASSWORD"` against the config PVC before the main container starts.
- The Service is always `ClusterIP` on port `4000`; containers listen on port `4000`.
- The Deployment is deliberately fixed at `replicas: 1`, `strategy.type: Recreate`, and `revisionHistoryLimit: 1`. OpenCode stores local state in `ReadWriteOnce` PVCs; do not add HPA/multi-replica support without reworking persistence and state.
- Persistence keys are `config`, `data`, and `workspace`, each with `existingClaim`, `size`, and `storageClass`. When `existingClaim` is empty, PVCs are named `<release>-<key>`. Mount paths are `/home/opencode/.config/opencode`, `/home/opencode/.local/share/opencode`, and `/workspace`; `/home/opencode` and `/tmp` are `emptyDir`.
- `existingSecret.name` (default `opencode-api-keys`) and `existingSecret.passwordKey` (default `password`) provide `OPENCODE_SERVER_PASSWORD` via `secretKeyRef`; the same Secret is loaded with `envFrom` so provider API keys in it become environment variables.
- Keep the OpenCode 2.6.7 file-watcher workaround: with `fileWatcher.enabled: false` (default), render `OPENCODE_FILEWATCHER_DISABLE=true` to avoid a watcher deadlock. Do not enable watching by default.
- Keep the security hardening: non-root UID/GID/fsGroup `1000`, `runAsNonRoot: true`, `allowPrivilegeEscalation: false`, read-only root filesystem, all capabilities dropped, `seccompProfile.type: RuntimeDefault`, and `automountServiceAccountToken: false` on the dedicated ServiceAccount. The official image defaults to root; do not remove these settings.
- Resource names use `.Release.Name` (ServiceAccount, Service, Deployment, ConfigMap, Ingress, default PVCs). Labels use `opencode.selectorLabels` and `opencode.labels` with literal `app.kubernetes.io/name: opencode`. Avoid `fullnameOverride`-style helpers unless the whole chart is updated consistently.
- Probes run the `opencode.healthcheck` helper: basic auth with `OPENCODE_SERVER_PASSWORD` against `http://127.0.0.1:4000/api/info`. Preserve the startup/readiness/liveness probe settings unless changing health behavior intentionally.

## Ingress and pairing

- `ingress` is generic and has no cluster-specific defaults: `enabled`, `className`, `annotations`, `hosts` (`host` plus `paths` with `path`/`pathType`), and `tls`. The template must fail when Ingress is enabled without `hosts`.
- The chart does not create `Issuer`, `ClusterIssuer`, or `Certificate` resources. TLS is consumed via generic `ingress.tls` and optional annotations; do not bake in a cluster issuer or hostname.
- `opencode.pairUrls` derives space-separated `https://<host>` values from `ingress.hosts` when `ingress.enabled` is true. `OPENCODE_PAIR_URLS` is only set when that result is non-empty.
- When pairing URLs exist, render the `<release>-cli` ConfigMap with key `opencode-pair`, mount it at `/opt/opencode/bin` read-only (`defaultMode: 0755`), and prepend `/opt/opencode/bin` to `PATH` on the main container only.
- `opencode-pair` must remain non-interactive: loop over all URLs in `OPENCODE_PAIR_URLS`, print `opencode pair --url <url>`, and run the real `/usr/local/bin/opencode pair "$@" --url "<url>"` for each. Explicit `--url`, `--url=*`, `--remote`, and `--remote=*` arguments must bypass the loop and `exec` the real binary with the original arguments.
- Keep the `checksum/opencode-cli` Pod template annotation that hashes `templates/cli-configmap.yaml`; it ensures ConfigMap changes roll the Deployment. The ConfigMap is only rendered when `opencode.pairUrls` is non-empty.

## Editing rules

- Update `README.md` whenever values, defaults, resource names, pairing behavior, or security settings change.
- Update `values.schema.json` whenever `values.yaml` or template value contracts change. It is intentionally strict: all top-level keys are required, unknown properties are rejected at every level, nested objects have required keys, Kubernetes quantities/hostnames/path types are validated, and `ingress.enabled: true` requires at least one host. Keep defaults and schema constraints aligned.
- Bump `Chart.yaml` `version` for chart changes and keep `appVersion` aligned with the intended OpenCode release. Leave `image.tag` empty unless a consumer overrides it; empty tag uses `Chart.appVersion`.
- Keep the Ingress contract generic. Cluster-specific hosts, domains, issuers, and TLS secret names belong in the consuming GitOps values, not in chart defaults or templates.
- Preserve the `existingSecret`, `persistence.*`, `fileWatcher`, and `ingress` value shapes unless a breaking change is intended; document breaking changes clearly and bump the chart version accordingly.
- The pairing helper is POSIX `/bin/sh`; keep it compatible with the image (no bashisms) and preserve the explicit `--url`/`--remote` pass-through behavior.

## Validation

Run from the repository root:

```sh
helm lint .
helm template opencode .
```

The chart uses `values.schema.json` (JSON Schema draft-07), so invalid values fail before templates are rendered. Validate both valid and invalid cases when changing it:

```sh
helm lint .
helm template opencode .
helm template opencode . -f /tmp/opencode/readme-values.yaml   # valid Ingress example
helm template opencode . --set image.pullPolicy=Sometimes        # must fail schema validation
```

Also render an Ingress-enabled values file and check:

- `OPENCODE_PAIR_URLS` contains `https://<host>` for every host.
- The `<release>-cli` ConfigMap exists and the Deployment has the `checksum/opencode-cli` annotation, cli volume, and PATH entry.
- If Ingress is enabled without hosts, rendering fails as expected.

To test the shell wrapper without OpenCode, render the ConfigMap, replace `/usr/local/bin/opencode` in `data.opencode-pair` with a stub that prints its arguments, then run it with `OPENCODE_PAIR_URLS="https://a.example https://b.example"` and verify: no args prints/runs each URL, `--url https://example.test` runs once, and `--remote` runs once.
