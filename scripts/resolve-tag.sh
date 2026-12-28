#!/usr/bin/env bash
# Resolve a compound release tag to its Convoy product Dockerfile and components.
#
# Usage: resolve-tag.sh <tag>
#
# Compound tag format:
#   <pg-major>-<postgis-minor>-<pgmq-and-optional-suffix>
# Examples:
#   18-3.7-pgmq1.13        -> version=18-3.7  dockerfile=dockerfiles/18-3.7.dockerfile
#   18-3.7-pgmq1.13-r1     -> version=18-3.7  dockerfile=dockerfiles/18-3.7.dockerfile
#   19-3.7-pgmq1.13-rc1    -> version=19-3.7  dockerfile=dockerfiles/19-3.7.dockerfile
#
# Outputs GITHUB_OUTPUT-compatible key=value lines on stdout:
#   tag=<tag>
#   version=<pg-major>-<postgis-minor>
#   dockerfile=dockerfiles/<pg-major>-<postgis-minor>.dockerfile
#   pg_major=<pg-major>
#   postgis_minor=<postgis-minor>
#
# Rejects floating tags (e.g. `latest`), branch names (e.g. `main`), plain
# upstream-style two-part tags (e.g. `18-3.7`), and tags whose matching
# product Dockerfile does not exist in `dockerfiles/`.

set -euo pipefail

tag=${1:-}
if [[ -z "$tag" ]]; then
	echo "resolve-tag: tag argument is required" >&2
	exit 2
fi

# Reject any variant of `latest` explicitly (defense in depth alongside
# publish.yml's post-metadata no-latest assertion).
if [[ "${tag,,}" == "latest" || "${tag,,}" == *:latest ]]; then
	echo "resolve-tag: refusing forbidden floating tag '${tag}'" >&2
	exit 1
fi

# Require compound tag shape: <pg-major>-<postgis-minor>-<suffix>
# Supported PG majors follow the workflow trigger (18, 19, or future 2-digit majors).
if [[ ! "$tag" =~ ^([0-9]+)-([0-9]+\.[0-9]+)-([a-zA-Z0-9][a-zA-Z0-9._-]*)$ ]]; then
	echo "resolve-tag: tag '${tag}' does not match compound scheme <pg-major>-<postgis-minor>-<pgmq>[<-suffix>] (e.g. 18-3.7-pgmq1.13 or 19-3.7-pgmq1.13-rc1)" >&2
	exit 1
fi

pg_major="${BASH_REMATCH[1]}"
postgis_minor="${BASH_REMATCH[2]}"
version="${pg_major}-${postgis_minor}"
dockerfile="dockerfiles/${version}.dockerfile"

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [[ ! -f "${root}/${dockerfile}" ]]; then
	echo "resolve-tag: no Convoy product Dockerfile found at '${dockerfile}' for tag '${tag}'" >&2
	exit 1
fi

printf 'tag=%s\n' "$tag"
printf 'version=%s\n' "$version"
printf 'dockerfile=%s\n' "$dockerfile"
printf 'pg_major=%s\n' "$pg_major"
printf 'postgis_minor=%s\n' "$postgis_minor"
