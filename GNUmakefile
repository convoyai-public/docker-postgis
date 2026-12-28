# Convoy fork of postgis/docker-postgis — GNU Make entry point.
#
# GNU Make prefers GNUmakefile over Makefile, so this becomes the front door
# WITHOUT editing upstream's Makefile (keeping vendor merges clean). It
# -include's the upstream Makefile so upstream's build/test/push targets remain
# available; it then layers the Convoy targets below. See CONVOY-FORK.md.
#
# Policy: convoy-deploy specs/TOOLSPEC.md. Requires GNU Make 4.3+. On macOS use
# Homebrew `gmake` (`brew install make`); the BSD system `/usr/bin/make` is
# unsupported.

# --- Make version guard (TOOLSPEC: fail fast on < 4.3 / non-GNU) ---------------
ifeq ($(filter 4.%,$(MAKE_VERSION)),)
$(error GNU Make 4.3+ required (found MAKE_VERSION='$(MAKE_VERSION)'). \
On macOS install Homebrew make (`brew install make`) and invoke as `gmake`; \
the BSD system `/usr/bin/make` is unsupported. See CONVOY-FORK.md.)
endif
# Compare MAKE_VERSION (e.g. 4.3) against 4.3 using version sort.
_make_min_ok := $(shell \
	printf '%s\n' '4.3' '$(MAKE_VERSION)' | sort -V | head -1 | grep -q '^4\.3$$' && echo yes)
ifneq ($(_make_min_ok),yes)
$(error GNU Make 4.3+ required (found $(MAKE_VERSION)). \
On macOS use Homebrew `gmake`, not the BSD system `make`. See CONVOY-FORK.md.)
endif

.DEFAULT_GOAL := help

# Recipes use Bash 5 constructs ([[ ]], command -v); force Bash (TOOLSPEC).
SHELL := bash
.SHELLFLAGS := -o pipefail -c

# Reuse upstream targets (build/test/push/all/update) untouched.
-include Makefile

ROOT        := $(CURDIR)
HOST        := $(shell scripts/host.sh)
TOOLS_CACHE := $(ROOT)/.tools/cache/$(HOST)
DOCKER      ?= docker

# Active Convoy product versions (each has dockerfiles/<ver>.dockerfile).
PRODUCT_VERSIONS := 18-3.7 19-3.7

# Pinned binary tools managed by tools/tools.yaml. markdownlint-cli2 is OCI-based.
BINARY_TOOLS := actionlint hadolint shellcheck shfmt gitleaks zizmor syft grype cosign
OCI_TOOLS    := markdownlint-cli2

# Convoy-owned validation inputs (upstream-owned files are excluded; see CONVOY-FORK.md).
SHELL_SCRIPTS      := $(wildcard scripts/*.sh)
WORKFLOWS          := $(wildcard .github/workflows/*.yml)
CONVOY_DOCKERFILES := $(wildcard dockerfiles/*.dockerfile)
MARKDOWN_FILES     := CONVOY-FORK.md

# Resolve a tool: pinned cache first, then PATH (tools-resolve.sh warns on fallback).
resolve = $(shell scripts/tools-resolve.sh $(1))

.PHONY: help tools tools-audit oci-tools \
        validate format format-apply lint lint-shellcheck lint-dockerfile \
        lint-actionlint lint-zizmor lint-gitleaks lint-markdownlint \
        generated-check smoke smoke-arm64 smoke-amd64 smoke-multiarch \
        smoke-native smoke-native-all build-multiarch vendor-audit presubmit \
        scan sbom sign parity \
        compat compat-all compat-build compat-glitchtip compat-umami compat-prefect

help: ## Show this help
	@echo "Convoy fork of postgis/docker-postgis — targets"
	@echo "  (upstream targets build/test/push/all/update are also available via -include Makefile)"
	@echo ""
	@echo "Local entry point: 'gmake' on macOS (GNU Make 4.3+), 'make' on Linux."
	@echo "Pinned tools cache: make tools   (resolves .tools/cache/<host> from tools/tools.yaml)"
	@echo "Active product versions: $(PRODUCT_VERSIONS)  (override single-version targets with SMOKE_VERSION= / COMPAT_VERSION=)"
	@echo ""
	@grep -hE '^[a-zA-Z0-9_-]+:.*?## ' $(MAKEFILE_LIST) | awk 'BEGIN{FS=":.*?## "}{printf "  %-20s %s\n",$$1,$$2}'
	@echo ""
	@echo "Static gates scope to Convoy-owned files (CONVOY-FORK.md \"Validation scoping\")."

tools: $(foreach t,$(BINARY_TOOLS),tools-$(t)) oci-tools ## Populate the pinned tool cache for all tools

oci-tools: $(foreach t,$(OCI_TOOLS),tools-$(t)) ## Preload pinned OCI tool images

.PHONY: $(foreach t,$(BINARY_TOOLS) $(OCI_TOOLS),tools-$(t))
$(foreach t,$(BINARY_TOOLS) $(OCI_TOOLS),tools-$(t)): tools-%: scripts/tools-sync.sh tools/tools.yaml
	@scripts/tools-sync.sh $*

tools-audit: ## Report tool-cache state vs the manifest
	@echo "host: $(HOST)"
	@echo "cache: $(TOOLS_CACHE)"
	@for t in $(BINARY_TOOLS); do \
		if [[ -x "$(TOOLS_CACHE)/$$t" ]]; then echo "  [cached] $$t"; \
		elif command -v "$$t" >/dev/null 2>&1; then echo "  [PATH]   $$t ($$(command -v $$t)) — run 'make tools' to pin"; \
		else echo "  [MISSING] $$t"; fi; \
	done
	@for t in $(OCI_TOOLS); do \
		img=$$(scripts/manifest-get.sh $$t image); \
		if docker image inspect "$$img" >/dev/null 2>&1; then echo "  [oci]    $$t ($$img)"; \
		else echo "  [oci?]   $$t ($$img) — not present; run 'make tools'"; fi; \
	done

validate: format lint-actionlint lint-zizmor lint-shellcheck lint-dockerfile lint-gitleaks lint-markdownlint generated-check ## Run the full static-validation suite over Convoy-owned inputs (shfmt + lints + generated-check)

format: ## Check shell formatting (shfmt -d) on Convoy scripts
	@echo "format: shfmt -d over scripts/*.sh"
	@if [[ -z "$(SHELL_SCRIPTS)" ]]; then echo "  (no Convoy shell scripts)"; else \
		$(call resolve,shfmt) -d $(SHELL_SCRIPTS); fi

format-apply: ## Apply shell formatting (shfmt -w) to Convoy scripts
	@if [[ -n "$(SHELL_SCRIPTS)" ]]; then $(call resolve,shfmt) -w $(SHELL_SCRIPTS); fi

lint: lint-shellcheck lint-dockerfile ## Lint (shellcheck + hadolint) over Convoy-owned inputs

lint-shellcheck:
	@echo "lint: shellcheck over scripts/*.sh"
	@if [[ -z "$(SHELL_SCRIPTS)" ]]; then echo "  (no Convoy shell scripts)"; else \
		$(call resolve,shellcheck) $(SHELL_SCRIPTS); fi

lint-dockerfile:
	@echo "lint: hadolint over Convoy-authored Dockerfiles"
	@files=$$(ls dockerfiles/*.dockerfile 2>/dev/null); \
	if [[ -z "$$files" ]]; then \
		echo "  (no Convoy-authored Dockerfiles found; upstream Dockerfiles are excluded)"; \
	else $(call resolve,hadolint) $$files; fi

lint-actionlint:
	@echo "lint: actionlint over .github/workflows/*.yml"
	@$(call resolve,actionlint) -color

lint-zizmor:
	@echo "lint: zizmor over .github/workflows"
	@$(call resolve,zizmor) --collect=workflows .github/workflows

lint-gitleaks:
	@echo "lint: gitleaks over the repository tree"
	@$(call resolve,gitleaks) detect --source . --no-banner

lint-markdownlint:
	@echo "lint: markdownlint-cli2 (OCI) over $(MARKDOWN_FILES)"
	@docker run --rm -u "$$(id -u):$$(id -g)" -v "$(ROOT):/workdir" -w /workdir \
		$$(scripts/manifest-get.sh markdownlint-cli2 image) $(MARKDOWN_FILES)

# Committed generated outputs to drift-check. Register paths here as they are added.
GENERATED :=
generated-check: ## Reject drift in committed generated output (none registered)
	@echo "generated-check: $(if $(GENERATED),checking $(GENERATED),no committed generated outputs registered)"

# Build the UNMODIFIED upstream image for one representative version, natively,
# to prove the pre-patch baseline builds. Native arch only.
SMOKE_VERSION ?= 18-3.7
SMOKE_REPO    ?= postgis
SMOKE_IMAGE   ?= postgis
smoke: ## Build the unmodified upstream $(SMOKE_VERSION) image natively (baseline; build-only)
	@echo "smoke: building unmodified upstream $(SMOKE_REPO)/$(SMOKE_IMAGE):$(SMOKE_VERSION) (native arch)..."
	@$(DOCKER) build --pull -t $(SMOKE_REPO)/$(SMOKE_IMAGE):$(SMOKE_VERSION) $(SMOKE_VERSION)
	@echo "smoke: built $(SMOKE_REPO)/$(SMOKE_IMAGE):$(SMOKE_VERSION)"

# --- WU2/WU3/ENG-1799: ARM + multi-version runnable smokes --------------------
# Per-arch RUNNABLE smokes (buildx --load + run + PostGIS + pgmq round-trip).
# Defaults to SMOKE_VERSION=18-3.7; override with SMOKE_VERSION=19-3.7 to test
# Postgres 19 individually, or run `smoke-native-all` (used by `presubmit`) to
# test every active version in PRODUCT_VERSIONS.
SMOKE_DOCKERFILE = dockerfiles/$(SMOKE_VERSION).dockerfile
SMOKE_CTX_ROOT   := .

smoke-arm64: ## Runnable smoke: build + run $(SMOKE_VERSION) product image on linux/arm64
	@scripts/smoke-run.sh arm64 $(SMOKE_CTX_ROOT) $(SMOKE_DOCKERFILE) $(SMOKE_VERSION)

smoke-amd64: ## Runnable smoke: build + run $(SMOKE_VERSION) product image on linux/amd64
	@scripts/smoke-run.sh amd64 $(SMOKE_CTX_ROOT) $(SMOKE_DOCKERFILE) $(SMOKE_VERSION)

smoke-multiarch: smoke-arm64 smoke-amd64 ## Runnable smoke on BOTH arches for $(SMOKE_VERSION)

# Runnable smoke for the Docker daemon's native arch (fast everywhere; no
# emulation). Detected from `docker info` so it is correct on Apple Silicon
# (arm64) and on x86 Linux/CI (amd64).
smoke-native: ## Runnable smoke for $(SMOKE_VERSION) on the daemon-native arch
	@arch=$$(docker info --format '{{.Architecture}}' \
		| sed -e 's/aarch64/arm64/' -e 's/x86_64/amd64/'); \
	echo "smoke-native: version=$(SMOKE_VERSION) daemon arch=$$arch"; \
	scripts/smoke-run.sh "$$arch" $(SMOKE_CTX_ROOT) $(SMOKE_DOCKERFILE) $(SMOKE_VERSION)

smoke-native-all: ## Runnable native-arch smoke for all active product versions ($(PRODUCT_VERSIONS))
	@arch=$$(docker info --format '{{.Architecture}}' \
		| sed -e 's/aarch64/arm64/' -e 's/x86_64/amd64/'); \
	for v in $(PRODUCT_VERSIONS); do \
		echo "smoke-native-all: version=$$v daemon arch=$$arch"; \
		scripts/smoke-run.sh "$$arch" $(SMOKE_CTX_ROOT) "dockerfiles/$$v.dockerfile" "$$v"; \
	done

# Assemble a local multi-arch manifest (linux/amd64,linux/arm64) to an OCI
# layout tarball WITHOUT publishing. Proves both arches build into one manifest.
# --load cannot carry multiple platforms, so multi-arch uses --output type=oci.
MULTIARCH_TARBALL = build/$(SMOKE_REPO)-$(SMOKE_VERSION)-multiarch.oci.tar
build-multiarch: ## Assemble a local multi-arch manifest (amd64+arm64) for $(SMOKE_VERSION) without publishing
	@mkdir -p $(dir $(MULTIARCH_TARBALL))
	@echo "build-multiarch: assembling linux/amd64,linux/arm64 manifest ($(SMOKE_VERSION)) -> $(MULTIARCH_TARBALL)"
	@$(DOCKER) buildx build --platform linux/amd64,linux/arm64 \
		-f $(SMOKE_DOCKERFILE) \
		--output type=oci,dest=$(MULTIARCH_TARBALL) $(SMOKE_CTX_ROOT)
	@echo "build-multiarch: manifest assembled at $(MULTIARCH_TARBALL)"
	@idx=$$(tar -xOf $(MULTIARCH_TARBALL) index.json); \
	digest=$$(printf '%s\n' "$$idx" | sed -n 's/.*"digest":"sha256:\([0-9a-f]\{64\}\)".*/\1/p' | head -n1); \
	manifest=$$(tar -xOf $(MULTIARCH_TARBALL) "blobs/sha256/$$digest"); \
	for arch in amd64 arm64; do \
		printf '%s\n' "$$manifest" | grep -Eq "\"architecture\":[[:space:]]*\"$$arch\"" || { \
			echo "build-multiarch: assembled manifest missing architecture $$arch" >&2; \
			echo "---- manifest-list blob (blobs/sha256/$$digest) ----" >&2; \
			printf '%s\n' "$$manifest" >&2; \
			exit 1; \
		}; \
	done; \
	echo "[build-multiarch] manifest carries linux/amd64 + linux/arm64 ($(SMOKE_VERSION))"

vendor-audit: ## Report upstream commits not yet on convoy-vendor
	@scripts/vendor-audit.sh

# Local equivalent of the fast PR tier. validate already includes format (shfmt),
# the lint-* suite, and generated-check; smoke-native-all builds AND RUNS every
# active Convoy product image (18-3.7 and 19-3.7) on the daemon-native arch.
presubmit: validate smoke-native-all ## validate + native runnable smoke on all active product versions
	@echo "presubmit: all Convoy gates green."

# --- WU4: publish gates (scan / sbom / sign / parity) ---------------------------
# The tag-triggered publish pipeline (`.github/workflows/publish.yml`) pushes the
# multi-arch (amd64+arm64) manifest to GAR + Docker Hub + GHCR via
# build-push-action, then invokes these gates. Each gate fails the publish job
# on a scan-policy / signing / parity regression.
#
# Inputs (set on the make command line, as the publish workflow does):
#   IMAGE   digest-pinned single ref to scan / build an SBOM for   (scan, sbom)
#   OUTPUT  SBOM output path                                       (sbom)
#   REF     digest-pinned ref to sign + attest                     (sign)
#   SBOM    SBOM path to attest                                    (sign)
#   TAG     the compound tag                                       (parity)
#   REF_GAR / REF_DH / REF_GHCR  the three registry tag-form refs  (parity)
GRYPE_POLICY := .grype/policy.yaml

scan: ## Grype vulnerability scan with checked-in policy gate (publish gate)
	@GRYPE="$(call resolve,grype)" scripts/publish-scan.sh "$(IMAGE)" "$(GRYPE_POLICY)"

sbom: ## Generate a Syft CycloneDX SBOM for the published image (publish gate)
	@SYFT="$(call resolve,syft)" scripts/publish-sbom.sh "$(IMAGE)" "$(OUTPUT)"

sign: ## Cosign keyless sign + CycloneDX SBOM attest of one published ref (publish gate)
	@COSIGN="$(call resolve,cosign)" scripts/publish-sign.sh "$(REF)" "$(SBOM)"

parity: ## Assert the published manifest is byte-identical across GAR + Docker Hub + GHCR (publish gate)
	@scripts/publish-parity.sh "$(TAG)" "$(REF_GAR)" "$(REF_DH)" "$(REF_GHCR)"

# --- WU6: extension-compatibility scenarios -----------------------------------
# Repeatable container scenarios that confirm a convoy-postgres product image
# satisfies GlitchTip, Umami, and Prefect's Postgres expectations at the
# MIGRATION level — isolating whether each add-on's ORM/migration engine
# (Django/Prisma/Alembic) accepts the target PG major. Override with
# COMPAT_VERSION=19-3.7 or run `make compat-all` to test all PRODUCT_VERSIONS.
COMPAT_VERSION    ?= 18-3.7
COMPAT_DOCKERFILE  = dockerfiles/$(COMPAT_VERSION).dockerfile
COMPAT_TAG         = convoy-postgres:$(COMPAT_VERSION)-compat
COMPAT_RESULTS    ?= build/compat-results-$(COMPAT_VERSION).json

# Build the product image once (daemon-native arch, loadable) tagged for compat.
compat-build:
	@arch=$$(docker info --format '{{.Architecture}}' \
		| sed -e 's/aarch64/arm64/' -e 's/x86_64/amd64/'); \
	echo "[compat] BUILD product image ($(COMPAT_VERSION), linux/$$arch) -> $(COMPAT_TAG)"; \
	$(DOCKER) buildx build --platform "linux/$$arch" --load \
		-f $(COMPAT_DOCKERFILE) -t $(COMPAT_TAG) $(SMOKE_CTX_ROOT)

compat-glitchtip: compat-build ## Compat scenario: GlitchTip (Django) migrate vs convoy-postgres ($(COMPAT_VERSION))
	@scripts/compat-run.sh glitchtip "$(COMPAT_RESULTS)" "$(COMPAT_VERSION)"

compat-umami: compat-build ## Compat scenario: Umami (Prisma) migrate vs convoy-postgres ($(COMPAT_VERSION))
	@scripts/compat-run.sh umami "$(COMPAT_RESULTS)" "$(COMPAT_VERSION)"

compat-prefect: compat-build ## Compat scenario: Prefect (Alembic) migrate vs convoy-postgres ($(COMPAT_VERSION))
	@scripts/compat-run.sh prefect "$(COMPAT_RESULTS)" "$(COMPAT_VERSION)"

compat: compat-build ## Run all three compat scenarios for $(COMPAT_VERSION); prints the JSON matrix
	@rm -f "$(COMPAT_RESULTS)"
	@scripts/compat-run.sh glitchtip "$(COMPAT_RESULTS)" "$(COMPAT_VERSION)" \
		|| echo "[compat] glitchtip ($(COMPAT_VERSION)) failed — continuing (honest matrix)"
	@scripts/compat-run.sh umami "$(COMPAT_RESULTS)" "$(COMPAT_VERSION)" \
		|| echo "[compat] umami ($(COMPAT_VERSION)) failed — continuing (honest matrix)"
	@scripts/compat-run.sh prefect "$(COMPAT_RESULTS)" "$(COMPAT_VERSION)" \
		|| echo "[compat] prefect ($(COMPAT_VERSION)) failed — continuing (honest matrix)"
	@echo "[compat] RESULTS ($(COMPAT_VERSION)) -> $(COMPAT_RESULTS)"
	@jq . "$(COMPAT_RESULTS)" 2>/dev/null || cat "$(COMPAT_RESULTS)"

compat-all: ## Run compat scenarios for all active product versions ($(PRODUCT_VERSIONS))
	@for v in $(PRODUCT_VERSIONS); do \
		$(MAKE) compat COMPAT_VERSION="$$v"; \
	done
