# Hermetic Build Support

This directory contains files used by Konflux/cachi2 to enable hermetic builds
(no network access during container build). All dependencies—Python packages and
RPMs—are prefetched before the build starts.

## Directory Contents

| File | Purpose |
|------|---------|
| `rpms.in.yaml` | Declares which RPM packages to prefetch and which repos to use |
| `rpms.lock.yaml` | Lockfile with resolved RPM URLs and checksums (generated) |
| `hummingbird.repo` | Yum repo definitions for Hummingbird (referenced by `rpms.in.yaml`) |

## How It Works

The Tekton pipelines in `.tekton/` specify hermetic build parameters:

```yaml
hermetic: "true"
prefetch-input: '[{"type": "pip", "path": "."}, {"type": "rpm", "path": "hermetic"}]'
```

Before the container build, cachi2 prefetches:
1. **Python packages** from `pyproject.toml` at the repo root
2. **RPM packages** from `hermetic/rpms.lock.yaml`

During the build, network access is blocked. cachi2 injects a
`/cachi2/cachi2.env` file that redirects pip and dnf5 to use the prefetched
dependencies.

## Regenerating the RPM Lockfile

When you add/remove RPM packages in `rpms.in.yaml` or update `hummingbird.repo`, you
need to regenerate `rpms.lock.yaml`.

### 1. Build the lockfile generator container (one-time setup)

```bash
git clone https://github.com/konflux-ci/rpm-lockfile-prototype.git
cd rpm-lockfile-prototype
podman build -t localhost/rpm-lockfile-prototype .
```

### 2. Generate the lockfile

From the repo root:

```bash
podman run --rm \
  -v "$HOME/.config/containers/auth.json:/root/.docker/config.json:ro" \
  -v "$(pwd):/workdir:z" \
  -w /workdir \
  localhost/rpm-lockfile-prototype \
  --outfile hermetic/rpms.lock.yaml \
  hermetic/rpms.in.yaml
```

The auth.json mount is needed so skopeo can pull the base image metadata from
the container registry.

## librdkafka

librdkafka is installed from the Hummingbird `librdkafka-devel` RPM (listed in
`rpms.in.yaml`) in the builder stage so `confluent-kafka` builds against it.

The runtime image is distroless (no shell, no package manager), so the builder
installs `librdkafka`, `lz4-libs`, `cyrus-sasl-lib` and `libxcrypt` with
`dnf5 --installroot` into an `/overlay` directory that starts with only the
runtime image's rpmdb. dnf treats the base packages as already installed, so
`/overlay` ends up with just the new packages' files plus the updated rpmdb, and
is copied onto the runtime image as-is. That way the libraries are recorded in
the runtime rpmdb and image scanners see them.

`rpms.in.yaml` resolves against the runtime image (the Dockerfile's final
stage), so anything the runtime image lacks is in the lockfile. To pick up a
newer librdkafka, regenerate the lockfile.

Ensure the librdkafka version is compatible with the `confluent-kafka` Python
package version in `pyproject.toml` (librdkafka must be >= confluent-kafka
version).
