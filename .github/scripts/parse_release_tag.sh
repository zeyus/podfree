#!/usr/bin/env bash
# Check that the repository agrees with a release tag (`v<version>`): the app's
# version, and a CHANGELOG section for it. Writes key=value lines to
# $GITHUB_OUTPUT (or stdout when unset).
#
#   .github/scripts/parse_release_tag.sh v0.5.0
set -euo pipefail

TAG="${1:?usage: $0 <tag>}"
OUT="${GITHUB_OUTPUT:-/dev/stdout}"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"

fail() { echo "::error::$*" >&2; exit 1; }

[[ "$TAG" =~ ^v([0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?)$ ]] ||
  fail "Tag '$TAG' is not of the form v<major>.<minor>.<patch>."
VERSION="${BASH_REMATCH[1]}"
PRERELEASE=false
[ -n "${BASH_REMATCH[2]}" ] && PRERELEASE=true

# The build number (+N) is not part of the tag.
PUBSPEC_VERSION="$(sed -nE 's/^version:[[:space:]]*([^[:space:]#]+).*/\1/p' "$ROOT/app/pubspec.yaml" | head -n1)"
[ "${PUBSPEC_VERSION%%+*}" = "$VERSION" ] ||
  fail "app/pubspec.yaml has version '$PUBSPEC_VERSION' but the tag is '$TAG'."

# A release without notes is almost always a forgotten CHANGELOG heading.
[ -n "$("$ROOT/.github/scripts/changelog_section.sh" "$ROOT/CHANGELOG.md" "$VERSION" | tr -d '[:space:]')" ] ||
  fail "CHANGELOG.md has no section for $VERSION (a '## $VERSION' heading)."

{
  echo "version=$VERSION"
  echo "prerelease=$PRERELEASE"
} >> "$OUT"
