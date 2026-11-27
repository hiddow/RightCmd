#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage:
  ./scripts/release.sh <version> [--dry-run]

Examples:
  ./scripts/release.sh v1.2.0
  ./scripts/release.sh 1.2.0
  ./scripts/release.sh v1.2.0-rc.1 --dry-run

Steps performed:
  1. Validate version tag, clean git working tree, and GitHub CLI auth
  2. Run Swift unit tests
  3. Update default VERSION/BUILD_NUMBER in scripts/build_app.sh, commit, tag, and push
  4. Build release .app bundle, archive arm64 zip + SHA-256 checksum, and clean duplicate .app
  5. Publish GitHub Release with auto-generated notes
EOF
}

if [[ $# -lt 1 || "$1" == "-h" || "$1" == "--help" ]]; then
  usage
  exit 0
fi

RAW_VERSION="$1"
DRY_RUN="false"
shift
while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run)
      DRY_RUN="true"
      ;;
    *)
      echo "ERROR: Unknown option '$1'" >&2
      usage
      exit 1
      ;;
  esac
  shift
done

VERSION="${RAW_VERSION#v}"
if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-.][0-9A-Za-z.]+)?$ ]]; then
  echo "ERROR: Invalid version '$RAW_VERSION'. Expected semantic version like v1.2.0 or 1.2.0-rc.1." >&2
  exit 1
fi
TAG="v${VERSION}"
IS_PRERELEASE="false"
if [[ "$VERSION" == *-* ]]; then
  IS_PRERELEASE="true"
fi

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

for cmd in git swift ditto shasum; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "ERROR: Required command '$cmd' not found in PATH." >&2
    exit 1
  fi
done

if [[ "$DRY_RUN" == "false" ]]; then
  if ! command -v gh >/dev/null 2>&1; then
    echo "ERROR: GitHub CLI ('gh') is required. Install with: brew install gh" >&2
    exit 1
  fi
  gh auth status >/dev/null

  if [[ -n "$(git status --porcelain)" ]]; then
    echo "ERROR: Working tree is not clean. Commit or stash changes before releasing." >&2
    git status -s >&2
    exit 1
  fi

  if git rev-parse -q --verify "refs/tags/${TAG}" >/dev/null 2>&1; then
    echo "ERROR: Tag '${TAG}' already exists locally." >&2
    exit 1
  fi

  if git ls-remote --exit-code --tags origin "refs/tags/${TAG}" >/dev/null 2>&1; then
    echo "ERROR: Tag '${TAG}' already exists on origin." >&2
    exit 1
  fi
fi

echo "==> Running unit tests..."
CLT_TESTING_PLUGIN="/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib"
if [[ -f "$CLT_TESTING_PLUGIN" ]] && ! xcode-select -p 2>/dev/null | grep -q "Xcode.app"; then
  swift test -Xswiftc -load-plugin-library -Xswiftc "$CLT_TESTING_PLUGIN"
else
  swift test
fi

CURRENT_COMMIT_COUNT="$(git rev-list --count HEAD)"
BUILD_NUMBER="$((CURRENT_COMMIT_COUNT + 1))"

if [[ "$DRY_RUN" == "false" ]]; then
  echo "==> Updating default VERSION=${VERSION}, BUILD_NUMBER=${BUILD_NUMBER} in scripts/build_app.sh..."
  python3 - "$ROOT_DIR/scripts/build_app.sh" "$VERSION" "$BUILD_NUMBER" <<'PY'
import pathlib, re, sys
path = pathlib.Path(sys.argv[1])
version, build_number = sys.argv[2], sys.argv[3]
text = path.read_text(encoding="utf-8")
text, n1 = re.subn(r'^VERSION="\$\{VERSION:-[^"]+\}"$', f'VERSION="${{VERSION:-{version}}}"', text, count=1, flags=re.M)
text, n2 = re.subn(r'^BUILD_NUMBER="\$\{BUILD_NUMBER:-[^"]+\}"$', f'BUILD_NUMBER="${{BUILD_NUMBER:-{build_number}}}"', text, count=1, flags=re.M)
if n1 != 1 or n2 != 1:
    sys.exit("ERROR: Failed to locate VERSION/BUILD_NUMBER defaults in scripts/build_app.sh")
path.write_text(text, encoding="utf-8")
PY

  if [[ -n "$(git status --porcelain scripts/build_app.sh)" ]]; then
    git add scripts/build_app.sh
    git commit -m "Bump version to ${VERSION}"
  fi

  BRANCH="$(git rev-parse --abbrev-ref HEAD)"
  echo "==> Tagging ${TAG} and pushing ${BRANCH} + ${TAG} to origin..."
  git tag "$TAG"
  git push origin "$BRANCH" "$TAG"
else
  echo "==> [dry-run] Skipping git version bump, tag, and push for ${TAG} (build ${BUILD_NUMBER})"
fi

echo "==> Building RightCmd ${VERSION} (build ${BUILD_NUMBER})..."
VERSION="$VERSION" BUILD_NUMBER="$BUILD_NUMBER" ./scripts/build_app.sh

ARCHIVE_NAME="RightCmd-${VERSION}-arm64.zip"
ZIP_PATH="$ROOT_DIR/build/${ARCHIVE_NAME}"
SHA_PATH="${ZIP_PATH}.sha256"

echo "==> Archiving ${ARCHIVE_NAME}..."
rm -f "$ZIP_PATH" "$SHA_PATH"
ditto -c -k --sequesterRsrc --keepParent "$ROOT_DIR/build/RightCmd.app" "$ZIP_PATH"
(
  cd "$ROOT_DIR/build"
  shasum -a 256 "$ARCHIVE_NAME" > "${ARCHIVE_NAME}.sha256"
  cat "${ARCHIVE_NAME}.sha256"
)

# Remove temporary .app bundle so Spotlight/LaunchServices only see /Applications/RightCmd.app.
rm -rf "$ROOT_DIR/build/RightCmd.app"

if [[ "$DRY_RUN" == "true" ]]; then
  echo "==> [dry-run] Complete. Archive created at: ${ZIP_PATH}"
  exit 0
fi

echo "==> Publishing GitHub Release ${TAG}..."
EXTRA_ARGS=(--latest)
if [[ "$IS_PRERELEASE" == "true" ]]; then
  EXTRA_ARGS=(--prerelease)
fi

gh release create "$TAG" "$ZIP_PATH" "$SHA_PATH" \
  --title "RightCmd ${TAG}" \
  --generate-notes \
  "${EXTRA_ARGS[@]}"

echo "==> Release ${TAG} published successfully."
