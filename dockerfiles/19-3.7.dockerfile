# Convoy-authored Dockerfile for the `convoy-postgres` product image (19-3.7).
#
# This is NOT the upstream-generated Dockerfile. Upstream's 19-3.7/Dockerfile is
# apt-package-based (PostGIS 3.7 via PGDG) and is left untouched; this file
# layers pgmq on top of the SAME PostGIS layer and is the image the runnable
# smoke, compat, multi-arch build, and publish targets consume (CONVOY-FORK.md).
#
# Build context MUST be the repo root (so 19-3.7/initdb-postgis.sh is in
# context):
#     docker buildx build -f dockerfiles/19-3.7.dockerfile .
#
# pgmq v1.13.2 is a PURE-SQL extension (plpgsql + sql functions, no C, no .so);
# `make install` installs only the control file and the SQL transition files
# into the PG19 extension datadir. There is therefore no shared-library COPY —
# only the datadir glob. PG19 support is proven by the runnable smoke
# (CREATE EXTENSION pgmq + queue round-trip).

# --- Stage 1: build + install pgmq against the PG19 server headers -------------
FROM docker.io/postgres:19-trixie AS pgmq-builder

# Build deps are intentionally unpinned (throwaway builder stage; pinning
# volatile apt versions here would churn without benefit). --no-install-recommends
# keeps the layer minimal; list cleanup prevents apt cache leakage.
# hadolint ignore=DL3008
RUN apt-get update \
	&& apt-get upgrade -y --no-install-recommends \
	&& apt-get install -y --no-install-recommends \
		build-essential \
		postgresql-server-dev-19 \
		git \
		ca-certificates \
	&& rm -rf /var/lib/apt/lists/*

# Shallow-clone the pinned pgmq tag and PGXS-install it. PG_CONFIG points at the
# PG19 server (the postgres:19-trixie base ships /usr/lib/postgresql/19/bin/
# pg_config), so the build resolves PG19 headers and installs into the PG19
# extension dirs.
RUN git clone --depth 1 --branch v1.13.2 https://github.com/pgmq/pgmq /tmp/pgmq \
	&& make -C /tmp/pgmq/pgmq-extension \
		PG_CONFIG=/usr/lib/postgresql/19/bin/pg_config install

# --- Stage 2: final runtime image — PostGIS (apt) + pgmq (from builder) -------
FROM docker.io/postgres:19-trixie

LABEL org.opencontainers.image.description="PostGIS 3.7.1 + pgmq 1.13.2 on PostgreSQL 19 trixie (Convoy)" \
	org.opencontainers.image.source="https://github.com/convoyai-public/docker-postgis"

ENV POSTGIS_MAJOR=3
ENV POSTGIS_VERSION=3.7.1+dfsg-1.pgdg13+1

# PostGIS layer: mirrors upstream 19-3.7/Dockerfile with both postgis and
# -scripts pinned to the same PGDG version (preventing library/script version
# drift when PGDG ships a newer patch release), plus an unconditional apt-get
# upgrade to absorb Debian Trixie security fixes on rebuild.
# hadolint ignore=DL3008
RUN apt-get update \
	&& apt-get upgrade -y --no-install-recommends \
	&& apt-cache showpkg "postgresql-${PG_MAJOR}-postgis-${POSTGIS_MAJOR}" \
	&& apt-get install -y --no-install-recommends \
		ca-certificates \
		"postgresql-${PG_MAJOR}-postgis-${POSTGIS_MAJOR}=${POSTGIS_VERSION}" \
		"postgresql-${PG_MAJOR}-postgis-${POSTGIS_MAJOR}-scripts=${POSTGIS_VERSION}" \
	&& rm -rf /var/lib/apt/lists/*

# pgmq layer: copy the extension control + SQL files installed in the builder
# into the matching PG19 extension datadir. No .so is produced (pure-SQL
# extension), so there is no shared-library COPY.
COPY --from=pgmq-builder /usr/share/postgresql/19/extension/pgmq* /usr/share/postgresql/19/extension/

# PostGIS initdb + update scripts, matching upstream 19-3.7/Dockerfile. Build
# context is the repo root, so the paths are under 19-3.7/. Explicit --chmod
# avoids host-umask (e.g. 0660/0640) breaking postgres-user sourcing at initdb.
RUN mkdir -p /docker-entrypoint-initdb.d
COPY --chmod=0644 19-3.7/initdb-postgis.sh /docker-entrypoint-initdb.d/10_postgis.sh
COPY --chmod=0755 19-3.7/update-postgis.sh /usr/local/bin/
