#!/bin/bash
# Release flow: update Go -> build/test -> (only if OK) tag -> goreleaser release
# Usage: ./release.sh [version] [tag message]
#   e.g. ./release.sh v0.0.12 "bug fixes"
set -euo pipefail

VERSION="${1:-v0.0.12}"
TAG_MESSAGE="${2:-bug fixes}"

cd "$(dirname "$0")"

# The minimum permissions the GITHUB_TOKEN should have to run this are write:packages
# export GITHUB_TOKEN="YOUR_GH_TOKEN"
# export GPG_FINGERPRINT="YOUR_GPG_FINGERPRINT"
# export GPG_FINGERPRINT="160A 79E7 0A3B 6CA2 9E52  BD09 66EC 348A 14A3 676B"

# Fail early if the tag already exists (locally or on GitHub)
if git rev-parse -q --verify "refs/tags/${VERSION}" >/dev/null \
   || git ls-remote --exit-code --tags origin "refs/tags/${VERSION}" >/dev/null 2>&1; then
    echo "ERROR: tag ${VERSION} already exists" >&2
    exit 1
fi

# ---------------------------------------------------------------------------
# 1. Update Go: set go.mod to the installed Go version and refresh dependencies
# ---------------------------------------------------------------------------
GO_VERSION="$(go env GOVERSION | sed 's/^go//')"
echo "==> Updating go.mod to Go ${GO_VERSION}"
go mod edit -go="${GO_VERSION}"
go mod tidy
go mod verify

# ---------------------------------------------------------------------------
# 2. Build & test (script stops here on any failure because of `set -e`)
# ---------------------------------------------------------------------------
echo "==> Building and testing"
go vet ./...
go test ./...

# verify your .goreleaser.yaml is valid and every tool needed is available:
goreleaser check
goreleaser healthcheck

# Build-only mode for all targets (no tag required):
goreleaser build --snapshot --clean

# ---------------------------------------------------------------------------
# 3. Build succeeded -> tag and release
# ---------------------------------------------------------------------------
# goreleaser release requires a clean working tree.
# Step 1 may have changed go.mod/go.sum: build & test passed, so commit them here.
if [[ -n "$(git status --porcelain -- go.mod go.sum)" ]]; then
    echo "==> Committing go.mod/go.sum (Go ${GO_VERSION})"
    git add -- go.mod go.sum
    git commit -m "go: update to Go ${GO_VERSION}" -- go.mod go.sum
fi

# Anything else uncommitted is a manual change: refuse to release it untracked.
if [[ -n "$(git status --porcelain)" ]]; then
    echo "ERROR: working tree is not clean (commit or stash these changes first):" >&2
    git status --short >&2
    exit 1
fi

echo "==> Tagging ${VERSION}"
git tag -a "${VERSION}" -m "${TAG_MESSAGE}"
git push origin HEAD "${VERSION}"

echo "==> Releasing ${VERSION}"
goreleaser release --clean

echo "==> Release ${VERSION} done"
