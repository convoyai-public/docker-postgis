# Convoy-authored Dockerfile for the `convoy-postgres` product image (18-3.7).
#
# This is NOT the upstream-generated Dockerfile. Upstream's 18-3.7/Dockerfile is
# apt-package-based (PostGIS 3.7 via PGDG) and is left untouched; this file
# layers pgmq on top of the SAME PostGIS layer and is the image the runnable
# smoke, compat, multi-arch build, and publish targets consume (CONVOY-FORK.md).
#
# Build context MUST be the repo root (so 18-3.7/initdb-postgis.sh is in
# context):
#     docker buildx build -f dockerfiles/18-3.7.dockerfile .
#
# pgmq v1.13.2 is a PURE-SQL extension (plpgsql + sql functions, no C, no .so);
# `make install` installs only the control file and the SQL transition files
# into the PG18 extension datadir. There is therefore no shared-library COPY —
# only the datadir glob.

# --- Stage 1: build + install pgmq against the PG18 server headers -------------
FROM docker.io/postgres:18-trixie AS pgmq-builder

# Build deps are intentionally unpinned (throwaway builder stage; pinning
# volatile apt versions here would churn without benefit). --no-install-recommends
# keeps the layer minimal; list cleanup prevents apt cache leakage.
# hadolint ignore=DL3008
RUN apt-get update \
	&& apt-get upgrade -y --no-install-recommends \
	&& apt-get install -y --no-install-recommends \
		build-essential \
		postgresql-server-dev-18 \
		git \
		ca-certificates \
	&& rm -rf /var/lib/apt/lists/*

# Shallow-clone the pinned pgmq tag and PGXS-install it. PG_CONFIG points at the
# PG18 server (the postgres:18-trixie base ships /usr/lib/postgresql/18/bin/
# pg_config), so the build resolves PG18 headers and installs into the PG18
# extension dirs.
RUN git clone --depth 1 --branch v1.13.2 https://github.com/pgmq/pgmq /tmp/pgmq \
	&& make -C /tmp/pgmq/pgmq-extension \
		PG_CONFIG=/usr/lib/postgresql/18/bin/pg_config install

# --- Stage 2: final runtime image — PostGIS (apt) + pgmq (from builder) -------
FROM docker.io/postgres:18-trixie

LABEL org.opencontainers.image.description="PostGIS 3.7.1 + pgmq 1.13.2 on PostgreSQL 18 trixie (Convoy)" \
	org.opencontainers.image.source="https://github.com/convoyai-public/docker-postgis"

ENV POSTGIS_MAJOR=3
ENV POSTGIS_VERSION=3.7.1+dfsg-1.pgdg13+1

# PostGIS layer: mirrors upstream 18-3.7/Dockerfile with both postgis and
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
# into the matching PG18 extension datadir. No .so is produced (pure-SQL
# extension), so there is no shared-library COPY.
COPY --from=pgmq-builder /usr/share/postgresql/18/extension/pgmq* /usr/share/postgresql/18/extension/

# PostGIS initdb + update scripts, matching upstream 18-3.7/Dockerfile. Build
# context is the repo root, so the paths are under 18-3.7/. Explicit --chmod
# avoids host-umask (e.g. 0660/0640) breaking postgres-user sourcing at initdb.
RUN mkdir -p /docker-entrypoint-initdb.d
COPY --chmod=0644 18-3.7/initdb-postgis.sh /docker-entrypoint-initdb.d/10_postgis.sh
COPY --chmod=0755 18-3.7/update-postgis.sh /usr/local/bin/
