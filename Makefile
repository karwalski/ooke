# toke-ooke Makefile — toke-only build (story 56.8.2)
#
# All ooke source is now toke (.tk). Build pipeline:
#   1. Compile each module to .tki (interface) + .ll (LLVM IR)
#   2. Compile main.tk to .ll
#   3. Link all .ll + stdlib C + vendor C into the ooke binary

# ── Where toke lives (story 134.10) ───────────────────────────────────────
# These were absolute paths into one developer's home directory, so nobody
# else could build ooke and the floor could not be re-tested against an older
# toke (story 134.16).  They are now `?=`, so the environment or the command
# line wins:
#
#     make TOKE_ROOT=/path/to/toke
#     TOKE_ROOT=/path/to/toke make          # exported env also works
#
# The default assumes toke is checked out beside ooke, which is the layout
# README and docs/install.md describe.  TKC defaults to the compiler that
# TOKE_ROOT's own `make` produces, so pointing TOKE_ROOT at a different toke
# moves the compiler with it; override TKC alone to pin a compiler built
# elsewhere (e.g. a floor build) against that same tree.
TOKE_ROOT   ?= $(abspath $(CURDIR)/../toke)
TKC         ?= $(TOKE_ROOT)/toke
TOKE_STDLIB := $(TOKE_ROOT)/src/stdlib
TOKE_VENDOR := $(TOKE_ROOT)/stdlib/vendor

BIN := ooke-toke
SRC := src

# ── Stdlib C sources and link flags: asked of tkc (story 121.76) ────────
# There is no list of toke's C files here.  There used to be one, kept by hand,
# and toke owns that list, not ooke: when toke 121.70 moved os.write's wrapper
# into a new file (os_glue.c) ooke stopped linking against toke main
# (`Undefined symbols: _tk_os_write_w`) until someone added the file.  The
# authoritative list is toke's module manifest (src/stdlib_deps.c, toke
# 127.99), which `tkc --emit-deps <program>` prints; toke-website builds from
# it too (132.105).  scripts/emit_deps.sh runs it over every module linked
# into the binary -- DEPS_TK below -- and prints the union, which the link
# rule and print-build-vars split into STDLIB_SRCS, VENDOR_SRCS and LIBS.  A
# toke-side split, move or new file is picked up with no change here.
#
# The set is computed when it is used (the link recipe, print-build-vars),
# not when the Makefile is read, so `make clean` never runs the compiler and
# the generated sources (_handlers.tk, _floor.tk) are scanned once they exist.
#
# DEPS_EXTRA_TK (absolute paths) adds programs that link against ooke -- the
# tests (test/run_tests.sh) and an app's pages (scripts/gen_app_makefile.sh)
# -- so their std imports are linked too; DEPS_EXTRA_INC adds the tkc
# arguments they need to resolve their imports (-I DIR, --max-imports=N).
DEPS_EXTRA_TK  ?=
DEPS_EXTRA_INC ?=
EMIT_DEPS := sh $(CURDIR)/scripts/emit_deps.sh

# ── Compiler / linker flags ────────────────────────────────────────────────
UNAME := $(shell uname -s)
CFLAGS := -std=c99 -D_GNU_SOURCE -O1 -iquote $(TOKE_STDLIB) \
          -I$(TOKE_VENDOR)/cmark/src \
          -I$(TOKE_VENDOR)/tomlc99 \
          -Wno-pedantic -DTK_HAVE_OPENSSL
LDFLAGS :=
# LIBS is not set here: the link flags come from tkc --emit-deps with the
# sources (DERIVE_DEPS below).  `-framework X` arrives as a pair and is kept
# one; tkc emits frameworks only when it was built for Darwin, and they are
# dropped anywhere else as a second guard, so a Linux link never sees one.

ifeq ($(UNAME), Darwin)
  CFLAGS  += -I/opt/homebrew/include
  LDFLAGS += -L/opt/homebrew/lib
endif

# ── LLVM IR targets ────────────────────────────────────────────────────────
IFACE_DIR := $(SRC)/ooke

BASE_MODS    := config store router template validate repair run floor
DERIVED_MODS := build serve
API_MODS     := apihealth
GEN_MODS     := handlers
CLI_MODS     := cli
ALL_MODS     := $(BASE_MODS) $(DERIVED_MODS) $(API_MODS) $(GEN_MODS) $(CLI_MODS)

OOKE_LL  := $(addprefix $(IFACE_DIR)/,$(ALL_MODS))
OOKE_TKI := $(addprefix $(IFACE_DIR)/,$(addsuffix .tki,$(ALL_MODS)))
MAIN_LL  := $(SRC)/main.ll

# ── Rules ─────────────────────────────────────────────────────────────────
.PHONY: all dev clean interfaces check test test-check test-run test-cwd test-serve-cwd test-serve-logs test-compile-app test-many-pages test-serve-host test-static-mount test-install-compile test-compile-childfail test-run-cli test-deps test-cli-contract test-own-pages test-serve-tls-workers test-tplerr test-api-json test-tplcache-log test-tpldirective-log test-companions test-repair-exit test-version-source test-gen-scaffold test-dynamic-outdir test-asset-copy test-notfound-write test-support-check print-build-vars

all:
	@$(MAKE) --no-print-directory check-versions
	@$(MAKE) --no-print-directory $(BIN)

dev: $(BIN)
	@echo "Development server: http://localhost:3000"
	./$(BIN) serve

$(IFACE_DIR):
	mkdir -p $(IFACE_DIR)

# ── Base modules ─────────────────────────────────────────────────────────
$(IFACE_DIR)/config.tki $(IFACE_DIR)/config: $(SRC)/config.tk | $(IFACE_DIR)
	cd $(SRC) && $(TKC) --emit-interface --emit-llvm --out ooke/config config.tk

$(IFACE_DIR)/store.tki $(IFACE_DIR)/store: $(SRC)/store.tk | $(IFACE_DIR)
	cd $(SRC) && $(TKC) --emit-interface --emit-llvm --out ooke/store store.tk

$(IFACE_DIR)/router.tki $(IFACE_DIR)/router: $(SRC)/router.tk | $(IFACE_DIR)
	cd $(SRC) && $(TKC) --emit-interface --emit-llvm --out ooke/router router.tk

$(IFACE_DIR)/template.tki $(IFACE_DIR)/template: $(SRC)/template.tk | $(IFACE_DIR)
	cd $(SRC) && $(TKC) --emit-interface --emit-llvm --out ooke/template template.tk

$(IFACE_DIR)/validate.tki $(IFACE_DIR)/validate: $(SRC)/validate.tk | $(IFACE_DIR)
	cd $(SRC) && $(TKC) --emit-interface --emit-llvm --out ooke/validate validate.tk

$(IFACE_DIR)/repair.tki $(IFACE_DIR)/repair: $(SRC)/repair.tk $(IFACE_DIR)/run.tki | $(IFACE_DIR)
	cd $(SRC) && $(TKC) --emit-interface --emit-llvm --out ooke/repair repair.tk

$(IFACE_DIR)/run.tki $(IFACE_DIR)/run: $(SRC)/run.tk $(IFACE_DIR)/config.tki | $(IFACE_DIR)
	cd $(SRC) && $(TKC) --emit-interface --emit-llvm --out ooke/run run.tk

# ── Generated toke floor (story 134.35) ──────────────────────────────────
# `ooke new` writes a [requires] block into every project it scaffolds.  It
# used to carry its own literal copy in cli.tk, which stayed at the 134.7
# compile floor (b66bd8e, 2026-07-06) after ooke.toml moved to 6cc9061, so new
# projects declared a floor ooke itself does not build on.  The block is now
# generated from ooke.toml [requires] -- the same three keys check-toke-version
# and the release workflow read -- so there is one source.  Build OUTPUT, like
# _handlers.tk: not tracked, regenerated whenever ooke.toml changes.
# Story 121.66 (i): it also carries ooke's own version, ookeversion(), read
# from VERSION, which `ooke --version` prints -- so VERSION is the one place a
# version is written.
# Regenerated on every make (FORCE) but only rewritten when its content changes,
# so a same-second edit of ooke.toml cannot leave a stale floor behind and an
# unchanged floor does not trigger a relink.
.PHONY: FORCE
FORCE:
$(SRC)/_floor.tk: FORCE
	@test -n "$(MIN_TOKE_VERSION)" -a -n "$(MIN_TOKE_DATE)" -a -n "$(MIN_TOKE_COMMIT)" || \
	  { echo "ERROR: ooke.toml [requires] must set mintoke, mintokedate and mintokecommit" >&2; exit 1; }
	@$(MAKE) --no-print-directory check-ooke-version-format
	@printf '%s\n' \
	  '(* GENERATED from ooke.toml [requires] and VERSION by the Makefile (stories 134.35, 121.66). Do not edit. *)' \
	  'm=ooke.floor;' \
	  'f=floortoml():$$str{' \
	  '  <"[requires]\nmintoke = \"$(MIN_TOKE_VERSION)\"\nmintokedate = \"$(MIN_TOKE_DATE)\"\nmintokecommit = \"$(MIN_TOKE_COMMIT)\"\n"' \
	  '};' \
	  'f=ookeversion():$$str{' \
	  '  <"$(OOKE_VERSION)"' \
	  '};' > $@.tmp
	@if cmp -s $@.tmp $@; then rm -f $@.tmp; else mv $@.tmp $@; \
	  echo "Generated: $@ (toke floor $(MIN_TOKE_VERSION) / $(MIN_TOKE_COMMIT) / $(MIN_TOKE_DATE))"; fi

$(IFACE_DIR)/floor.tki $(IFACE_DIR)/floor: $(SRC)/_floor.tk | $(IFACE_DIR)
	cd $(SRC) && $(TKC) --emit-interface --emit-llvm --out ooke/floor _floor.tk

# ── Derived modules ──────────────────────────────────────────────────────
$(IFACE_DIR)/build.tki $(IFACE_DIR)/build: \
    $(SRC)/build.tk \
    $(IFACE_DIR)/config.tki $(IFACE_DIR)/router.tki \
    $(IFACE_DIR)/template.tki $(IFACE_DIR)/store.tki \
    $(IFACE_DIR)/validate.tki | $(IFACE_DIR)
	cd $(SRC) && $(TKC) --emit-interface --emit-llvm --out ooke/build build.tk

$(IFACE_DIR)/serve.tki $(IFACE_DIR)/serve: \
    $(SRC)/serve.tk \
    $(IFACE_DIR)/config.tki $(IFACE_DIR)/router.tki \
    $(IFACE_DIR)/template.tki $(IFACE_DIR)/store.tki \
    $(IFACE_DIR)/build.tki | $(IFACE_DIR)
	cd $(SRC) && $(TKC) --emit-interface --emit-llvm --out ooke/serve serve.tk

# ── API modules ─────────────────────────────────────────────────────────
$(IFACE_DIR)/apihealth.tki $(IFACE_DIR)/apihealth: $(SRC)/apihealth.tk | $(IFACE_DIR)
	cd $(SRC) && $(TKC) --emit-interface --emit-llvm --out ooke/apihealth apihealth.tk

# ── Generated handler registry (auto-scans pages/ for get/post handlers) ──
# Story 134.37: this used `$(wildcard pages/**/*.tk) $(wildcard pages/*.tk)`.
# make's wildcard has no recursive `**` -- it is a plain `*`, one directory --
# so pages/a/b/c.tk was never a prerequisite and editing it did not regenerate
# the registry, although gen_handlers.sh itself scans recursively with find.
# Use the same find here, so the prerequisites are exactly what the generator
# reads.
PAGES_TK := $(shell find pages -name '*.tk' -type f 2>/dev/null)

$(SRC)/_handlers.tk: scripts/gen_handlers.sh $(PAGES_TK) | $(IFACE_DIR)
	./scripts/gen_handlers.sh pages $(SRC)/_handlers.tk

# ── Handler pages the registry imports (story 134.47) ────────────────────
# gen_handlers.sh imports EVERY page with f=get( / f=post( into _handlers.tk,
# but this Makefile compiled none of them: the one handler page ooke ships,
# pages/api/health.tk, is `m=ooke.apihealth`, which API_MODS already builds
# from src/apihealth.tk.  Any other handler page added here failed the
# registry with E2030 (unresolved import).  Each such page is now compiled to
# $(PAGE_OUT)/<name> (name as gen_handlers.sh forms it), its .tki lands beside
# it (tkc writes a .tki beside its source), the registry and `check` search
# its directory, and the binary links it.  A page whose module is one of
# ooke's own (m=ooke.<one of ALL_MODS>) is skipped: that module is built from
# src/ already, and compiling it twice would define its symbols twice.  This
# is what scripts/gen_app_makefile.sh does for an application's pages.
PAGE_OUT := build/pages
OWN_PAGE_MODS := $(addprefix ooke.,$(ALL_MODS))
# One word per handler page: file|name|module (scripts/handler_pages.sh)
# (An installed tree -- scripts/stage_install.sh -- has neither pages/ nor the
# script, and needs neither: an app's build replaces the registry.)
PAGE_ROWS := $(shell [ -d pages ] && [ -f scripts/handler_pages.sh ] && sh scripts/handler_pages.sh pages)
page_field = $(word $(2),$(subst |, ,$(1)))
EXTRA_PAGE_ROWS := $(foreach r,$(PAGE_ROWS),$(if $(filter $(OWN_PAGE_MODS),$(call page_field,$(r),3)),,$(r)))
PAGE_LL  := $(foreach r,$(EXTRA_PAGE_ROWS),$(PAGE_OUT)/$(call page_field,$(r),2))
# -I for each page's directory, relative to $(SRC) (the rules below cd there)
PAGE_DIRS := $(sort $(foreach r,$(EXTRA_PAGE_ROWS),$(patsubst %/,%,$(dir $(call page_field,$(r),1)))))
PAGE_INC := $(foreach d,$(PAGE_DIRS),-I ../$(d))
PAGE_TKI := $(foreach r,$(EXTRA_PAGE_ROWS),$(patsubst %.tk,%.tki,$(call page_field,$(r),1)))
# What a page may import from ooke: every module except the registry and the
# CLI, which import the pages themselves.
PAGE_DEPS := $(addprefix $(IFACE_DIR)/,$(addsuffix .tki,$(BASE_MODS) $(DERIVED_MODS) $(API_MODS)))

define page_rule
$(PAGE_OUT)/$(2): $(1) $(PAGE_DEPS)
	@mkdir -p $(PAGE_OUT)
	cd $(SRC) && $$(TKC) --emit-interface --emit-llvm --out ../$(PAGE_OUT)/$(2) ../$(1)
endef
$(foreach r,$(EXTRA_PAGE_ROWS),$(eval $(call page_rule,$(call page_field,$(r),1),$(call page_field,$(r),2))))

$(IFACE_DIR)/handlers.tki $(IFACE_DIR)/handlers: $(SRC)/_handlers.tk $(IFACE_DIR)/apihealth.tki $(PAGE_LL) | $(IFACE_DIR)
	cd $(SRC) && $(TKC) --emit-interface --emit-llvm $(PAGE_INC) --out ooke/handlers _handlers.tk

# ── CLI logic module (no f=main; the testable command library) ───────────
$(IFACE_DIR)/cli.tki $(IFACE_DIR)/cli: \
    $(SRC)/cli.tk \
    $(IFACE_DIR)/config.tki $(IFACE_DIR)/serve.tki \
    $(IFACE_DIR)/build.tki $(IFACE_DIR)/handlers.tki \
    $(IFACE_DIR)/floor.tki | $(IFACE_DIR)
	cd $(SRC) && $(TKC) --emit-interface --emit-llvm --out ooke/cli cli.tk

# ── main.ll ──────────────────────────────────────────────────────────────
$(MAIN_LL): $(SRC)/main.tk $(OOKE_TKI) | $(IFACE_DIR)
	cd $(SRC) && $(TKC) --emit-llvm --out main.ll main.tk

# ── What tkc --emit-deps is asked about (story 121.76) ──────────────────
# Every toke source linked into $(BIN): main.tk, each module in ALL_MODS and
# the handler pages built above, plus DEPS_EXTRA_TK.  Two are generated:
# _floor.tk (imports nothing) is scanned once it exists -- $(wildcard) drops it
# on a fresh clone -- and _handlers.tk is not scanned at all.  Its imports are
# std.http, which serve.tk imports too, and the pages, which are scanned
# directly; asking about it would need every page's interface built first, so
# print-build-vars could not answer before a build.  The -I list is the one
# the build rules use, made absolute: src/ holds the tracked ooke.<mod>.tki
# interfaces, so every module resolves before anything is compiled.
mod_src  = $(SRC)/$(if $(filter floor,$(1)),_$(1),$(1)).tk
DEPS_TK  = $(abspath $(wildcard $(SRC)/main.tk \
             $(foreach m,$(filter-out handlers,$(ALL_MODS)),$(call mod_src,$(m))) \
             $(foreach r,$(EXTRA_PAGE_ROWS),$(call page_field,$(r),1)))) $(DEPS_EXTRA_TK)
DEPS_INC = -I $(CURDIR)/$(SRC) $(foreach d,$(PAGE_DIRS),-I $(abspath $(d))) $(DEPS_EXTRA_INC)

# One shell fragment that sets $srcs, $vendor and $libs (space-separated) or
# fails the recipe, naming the source tkc could not resolve.
DERIVE_DEPS = deps=$$($(EMIT_DEPS) "$(TKC)" "$(abspath $(TOKE_STDLIB))" $(DEPS_INC) -- $(DEPS_TK)) || exit 1; \
	srcs=$$(printf '%s\n' $$deps | sed -n 's/^src://p' | tr '\n' ' '); \
	vendor=$$(printf '%s\n' $$deps | sed -n 's/^vendor://p' | tr '\n' ' '); \
	libs=$$(printf '%s\n' $$deps | sed -n 's/^lib://p' \
	  $(if $(filter Darwin,$(UNAME)),,| grep -v '^-framework@') | tr '@\n' '  '); \
	[ -n "$$srcs" ] || { echo "ERROR: tkc --emit-deps listed no stdlib C sources" >&2; exit 1; }

# ── Final binary ─────────────────────────────────────────────────────────
$(BIN): $(MAIN_LL) $(OOKE_LL) $(PAGE_LL)
	@$(DERIVE_DEPS); \
	echo "clang ... $(MAIN_LL) $(OOKE_LL) $(PAGE_LL) + $$(echo $$srcs | wc -w | tr -d ' ') stdlib + $$(echo $$vendor | wc -w | tr -d ' ') vendor C sources from tkc --emit-deps -o $@ $$libs"; \
	clang $(CFLAGS) $(LDFLAGS) -x ir $(MAIN_LL) $(OOKE_LL) $(PAGE_LL) \
	  -x c $$srcs $$vendor \
	  -o $@ $$libs

interfaces: $(OOKE_TKI)

# ── Test-only assertion helper (story 134.17) ────────────────────────────
# ookeassert is not part of the product, so it is not in ALL_MODS and is not
# linked into $(BIN). It is built here rather than in test/run_tests.sh so
# that `check` and `test-check` can resolve `i=chk:ookeassert;` as well.
# tkc writes the .tki beside the SOURCE, hence test/support/ookeassert.tki and
# the -I test/support on every rule that type-checks a test.
ASSERT_SRC := test/support/ookeassert.tk
ASSERT_TKI := test/support/ookeassert.tki
ASSERT_LL  := build/ookeassert
ASSERT_INC := test/support

# ── Story 134.21: test-support preflight ─────────────────────────
# $(ASSERT_SRC) is TRACKED (see .gitignore).  It had never been added, so
# test/support/ was absent from every fresh clone and the suite died on
# `make: *** No rule to make target 'test/support/ookeassert.tk'` before a
# single test ran — a message that names the file but not the cause or the
# cure.  Stop here instead, by name.  Cheap enough to run every time.
TEST_SUPPORT_FILES := $(ASSERT_SRC) test/support/freeport.sh test/support/compilelog.sh

test-support-check:
	@missing=""; \
	for f in $(TEST_SUPPORT_FILES); do \
	  [ -f "$$f" ] || missing="$$missing $$f"; \
	done; \
	if [ -n "$$missing" ]; then \
	  echo "" >&2; \
	  echo "ERROR: ooke's test-support sources are missing from this checkout." >&2; \
	  echo "" >&2; \
	  for f in $$missing; do echo "  missing: $$f" >&2; done; \
	  echo "" >&2; \
	  echo "  test/support holds the assertion helpers every test under" >&2; \
	  echo "  test/*/test_*.tk imports as 'i=chk:ookeassert;'.  Without them" >&2; \
	  echo "  'make check', 'make test-check' and test/run_tests.sh all abort" >&2; \
	  echo "  before a single test runs." >&2; \
	  echo "" >&2; \
	  echo "  These files are TRACKED in this repository - they are not a" >&2; \
	  echo "  submodule, not generated and there is no fetch step.  If they are" >&2; \
	  echo "  missing, the checkout is incomplete or they were deleted locally." >&2; \
	  echo "  Restore them with:" >&2; \
	  echo "      git checkout -- test/support" >&2; \
	  echo "" >&2; \
	  echo "  (test/support/ookeassert.tki is NOT tracked and is not the problem:" >&2; \
	  echo "   this Makefile regenerates it from ookeassert.tk.  See .gitignore.)" >&2; \
	  echo "" >&2; \
	  exit 1; \
	fi

# A missing $(ASSERT_SRC) runs the named check above rather than make's own
# "No rule to make target".  127.590: the check is no longer a prerequisite of
# the helper: a phony prerequisite rebuilt build/ookeassert and its .tki on
# every make, so under make -j each test/run_tests.sh sub-make rewrote them
# while another run was compiling or linking against them.  An existing
# source has no prerequisites, so this recipe never runs for it.
$(ASSERT_SRC):
	@$(MAKE) -s --no-print-directory test-support-check

$(ASSERT_TKI) $(ASSERT_LL): $(ASSERT_SRC)
	@mkdir -p build
	cd $(SRC) && $(TKC) --emit-interface --emit-llvm --out ../$(ASSERT_LL) ../$(ASSERT_SRC)

# check — type-check EVERY .tk file in the repo, standalone, from the repo root.
#
# Story 134.2. The old rule covered 12 of 30 files, piped through `head -5` and
# ended in `|| true`, so it could not fail (defect D7). This one covers all of
# them and exits non-zero on the first error.
#
# The invocation that makes a repo-root check work is `-I $(SRC)`: ooke's .tki
# interfaces live in src/, and tkc resolves .tki relative to the working
# directory. The build rules hide this by doing `cd $(SRC)` first; anything run
# from the repo root — a human, a linter, CI — needs the flag (defect D10).
# The environment equivalent is TKC_INTERFACE_PATH=src.
# src/_handlers.tk is generated build output (story 134.22), so a fresh clone
# does not have it until the build runs.  Name it explicitly and make `check`
# generate it, so it is type-checked whether or not `make` ran first.
TK_SOURCES := $(sort $(shell find . -name '*.tk' -not -path './.git/*') ./$(SRC)/_handlers.tk ./$(SRC)/_floor.tk)

check: test-support-check $(ASSERT_TKI) $(SRC)/_handlers.tk $(SRC)/_floor.tk $(PAGE_LL)
	@echo "=== tkc --check -I $(SRC) over $(words $(TK_SOURCES)) file(s) ==="
	@pass=0; fail=0; \
	for f in $(TK_SOURCES); do \
	  if out=$$($(TKC) --check --diag-text -I $(SRC) $(addprefix -I ,$(PAGE_DIRS)) -I $(ASSERT_INC) "$$f" 2>&1); then \
	    pass=$$((pass+1)); \
	  else \
	    fail=$$((fail+1)); echo "  FAIL $$f"; echo "$$out" | sed 's/^/        /'; \
	  fi; \
	done; \
	echo "  $$pass passed, $$fail failed"; \
	[ "$$fail" = "0" ]

# Test targets
test: check-versions check $(BIN) test-check test-run test-cwd test-serve-cwd test-serve-logs test-compile-app test-many-pages test-serve-host test-static-mount test-install-compile test-compile-childfail test-run-cli test-deps test-cli-contract test-own-pages test-serve-tls-workers test-tplerr test-api-json test-tplcache-log test-tpldirective-log test-companions test-repair-exit test-version-source test-gen-scaffold test-dynamic-outdir test-asset-copy test-notfound-write

# test-cwd — story 134.25: `ooke build <path>` from a parent, a sibling and an
# unrelated directory must write the same site, into the project, as a build
# run from the project root, and must write nothing where it was run.
test-cwd: $(BIN)
	@test/build/build_from_parent.sh ./$(BIN)

# test-serve-cwd — story 134.37: `ooke serve <path>` from a parent and from /
# must render the project's templates exactly as a serve from the project root.
test-serve-cwd: $(BIN)
	@test/serve/serve_from_parent.sh ./$(BIN)

# test-serve-logs — story 134.40: serve writes the [log] access/error logs it
# is configured with, and serves HTTPS with a [tls] cert/key (a self-signed
# pair made locally with openssl; nothing leaves the machine).
test-serve-logs: $(BIN)
	@test/serve/serve_logs_tls.sh ./$(BIN)

# test-compile-app — story 134.44: `ooke compile` on a copy of testproj builds
# a per-app binary that serves the app's own handlers and [log]; and `ooke
# serve` (and that binary) exit non-zero on a port they cannot bind. TOKE_ROOT
# and TKC are passed through because `ooke compile` generates a Makefile that
# builds against them.
test-compile-app: $(BIN)
	@TOKE_ROOT=$(TOKE_ROOT) TKC=$(TKC) test/serve/compile_app.sh ./$(BIN)

# test-many-pages — story 138.7 (O-2): an app with 40 pages -- more than
# toke's default 32-import cap on the one generated registry module --
# compiles with `ooke compile` and serves its first, middle and last page.
test-many-pages: $(BIN)
	@TOKE_ROOT=$(TOKE_ROOT) TKC=$(TKC) test/serve/many_pages.sh ./$(BIN) 40

# test-own-pages — story 134.47: a handler page added to ooke's own pages/
# builds (the Makefile compiles the pages the registry imports) and serves.
test-own-pages: $(BIN)
	@TOKE_ROOT=$(TOKE_ROOT) TKC=$(TKC) sh test/build/own_pages.sh

# test-serve-tls-workers — story 134.47: [server].workers is honoured under
# [tls] (http.servetlsworkerson), counted as worker processes.
test-serve-tls-workers: $(BIN)
	@sh test/serve/serve_tls_workers.sh ./$(BIN)

# test-serve-host — story 138.7 (O-3): `ooke serve` binds [server] host;
# absent, 127.0.0.1. Reads the listening socket with lsof.
test-serve-host: $(BIN)
	@test/serve/serve_host.sh ./$(BIN)

# test-tplerr — story 121.59: a template that fails to render answers 500
# (generic body, detail only in the log) under serve, fails the build naming
# the template, and a missing partial is an error rather than nothing.
test-tplerr: $(BIN)
	@test/serve/template_errors.sh ./$(BIN)

# test-api-json — story 121.63: the fallback body of an API page with no
# handler is valid JSON whatever the page is called (a name holding a quote or
# a backslash made it invalid); a plain page's body is unchanged.
test-api-json: $(BIN)
	@test/serve/api_fallback_json.sh ./$(BIN)

# test-tplcache-log — story 121.63: tplrenderfilecached and tplcacheget log a
# missing or unreadable template as tplrenderfile does. Builds and runs
# test_template with the symlink fixtures its unreadable cases need, and reads
# its stderr.
# 127.590: it builds and runs its own copy of test_template (OOKE_TEST_BIN_DIR,
# OOKE_TEST_TMP), so under make -j it shares no file with test-run or
# test-tpldirective-log; $(BIN) and $(ASSERT_TKI) are prerequisites so the
# module IR and the assertion helper are built once, here, and not raced by
# the sub-make in test/run_tests.sh.
test-tplcache-log: test-support-check $(BIN) $(ASSERT_TKI)
	@test/template/cached_log.sh

# test-tpldirective-log — story 138.29 (loke O-4): an unknown directive, a
# stray `end` and a block open at the end of a template are each a $tplerr,
# logged at error level where raised; the known directives log none of it.
# Prerequisites as test-tplcache-log (127.590).
test-tpldirective-log: test-support-check $(BIN) $(ASSERT_TKI)
	@test/template/directive_log.sh

# test-repair-exit — story 121.66 (g): `ooke repair` exits by tkc's verdict,
# not by a count of stderr lines (256 diagnostics exited 0). Spawns tkc, so
# TOKE_ROOT is passed through.
test-repair-exit: $(BIN)
	@TOKE_ROOT=$(TOKE_ROOT) test/repair/repair_exit.sh ./$(BIN)

# test-version-source — story 121.66 (i): VERSION is the one place ooke's
# version is written. A copy of the tree with VERSION alone bumped builds a
# binary whose --version prints it, and passes check-ooke-version.
test-version-source: $(BIN)
	@TOKE_ROOT=$(TOKE_ROOT) TKC=$(TKC) sh test/cli/version_source.sh

# test-gen-scaffold — story 121.66 (j, k): `ooke gen --help` lists every
# type gen makes, and gen/new do not report "Created" for what they could not
# write.
test-gen-scaffold: $(BIN)
	@sh test/cli/gen_scaffold.sh ./$(BIN)

# test-dynamic-outdir — story 121.66 (l): the content-backed pass of `ooke
# build` names the output directory it could not create, as the static pass
# does, instead of reporting a failed write.
test-dynamic-outdir: $(BIN)
	@sh test/build/dynamic_outdir.sh ./$(BIN)

# test-asset-copy — story 121.67 (1): `ooke build` fails, naming the file,
# when a static asset cannot be copied, and still copies the rest.
test-asset-copy: $(BIN)
	@sh test/build/asset_copy.sh ./$(BIN)

# test-notfound-write — story 121.67 (2): `ooke build` fails, naming it, when
# 404.html cannot be written, and writes it on a site with no other page.
test-notfound-write: $(BIN)
	@sh test/build/notfound_write.sh ./$(BIN)

# test-companions — story 121.63: every src/*.tkc.md's source_hash matches the
# source it documents (companions of generated src/_*.tk are skipped). Fails
# listing the stale ones. Needs no compiler.
test-companions:
	@scripts/check_companions.sh

# test-static-mount — story 121.25 (audit OOK-01): /static/* serves static/
# and nothing else of the project -- not ooke.toml, not pages/, not via "..".
test-static-mount: $(BIN)
	@test/serve/static_mount.sh ./$(BIN)

# test-install-compile — story 134.46: `ooke compile` from an INSTALLATION
# (scripts/stage_install.sh under libexec/, behind the Homebrew-style wrapper),
# run from a directory holding no checkout; the binary-only layout is the control.
test-install-compile: $(BIN)
	@TOKE_ROOT=$(TOKE_ROOT) TKC=$(TKC) sh test/serve/install_compile.sh ./$(BIN)

# test-compile-childfail — story 127.593: when make (or the toolchain under
# it, or the Makefile generator) fails, `ooke compile` logs the child's stderr
# at error and names its exit status or terminating signal; fakes on PATH fail
# each way (status, silent, SIGKILL, SIGTERM, generator, a failed link).
test-compile-childfail: $(BIN)
	@TOKE_ROOT=$(TOKE_ROOT) TKC=$(TKC) sh test/serve/compile_childfail.sh ./$(BIN)

# test-run-cli — story 134.45: `ooke run` exits 0 for a program that exits 0,
# with the program's own status when it fails, and non-zero on a compile
# error; `ooke build --cli` writes the binary; the program's stdout is
# ooke run's stdout (121.67). ooke run spawns tkc, so TOKE_ROOT is passed
# through.
test-run-cli: $(BIN)
	@TOKE_ROOT=$(TOKE_ROOT) test/run/run_cli.sh ./$(BIN)

# test-cli-contract — stories 134.42 and 134.43: `--version` on stdout exactly,
# and a malformed ooke.toml fails `build` and `serve` instead of falling back
# to defaults.
test-cli-contract: $(BIN)
	@test/cli/cli_contract.sh ./$(BIN)

# test-deps — story 134.37: a page at any depth under pages/ is a prerequisite
# of src/_handlers.tk. Needs no compiler.
test-deps:
	@test/build/handlers_deps.sh

# test-check — type-check the test programs.
#
# Story 134.2. The old rule counted only diagnostics that were simultaneously
# severity=error AND stage=parse AND not E2030 — i.e. it filtered out the very
# errors that were breaking the repo, and ignored every name-resolution, type
# and codegen error (defect D8). It is now just `check` restricted to test/,
# with no filtering: tkc's own exit status decides.
test-check: test-support-check $(ASSERT_TKI) $(SRC)/_floor.tk
	@echo "=== Type check all test files ==="
	@pass=0; fail=0; for f in test/*/test_*.tk; do \
	  if out=$$($(TKC) --check --diag-text -I $(SRC) -I $(ASSERT_INC) "$$f" 2>&1); then \
	    pass=$$((pass+1)); \
	  else \
	    fail=$$((fail+1)); echo "  FAIL: $$f"; echo "$$out" | sed 's/^/        /'; \
	  fi; \
	done; \
	echo "  $$pass passed, $$fail failed"; \
	[ "$$fail" = "0" ]

# 3.0.0: the suite runs with the toke under test first on PATH, as
# test/repair/repair_exit.sh does: repair.tk and run.tk spawn `tkc` by name,
# so test_repair passed only where some tkc happened to be on PATH (a
# developer's machine) and failed on every CI runner, which has none.
test-run: test-support-check $(BIN) $(ASSERT_TKI)
	@echo "=== Run test suite ==="
	@[ -x "$(TOKE_ROOT)/tkc" ] || { echo "error: no tkc in $(TOKE_ROOT) (set TOKE_ROOT)" >&2; exit 2; }
	@PATH="$(TOKE_ROOT):$$PATH" test/run_tests.sh

# print-build-vars — the single source of truth for anything that has to link
# against ooke (story 134.5). test/run_tests.sh consumes this rather than
# keeping its own copy of the stdlib list, which is how the suite drifted out
# of linkability and went unnoticed (defects D6, D24).
# Story 121.76: STDLIB_SRCS, VENDOR_SRCS and LIBS are now derived by
# DERIVE_DEPS (tkc --emit-deps), exactly as the link rule derives them; pass
# DEPS_EXTRA_TK / DEPS_EXTRA_INC to include a program that links against ooke.
print-build-vars:
	@$(DERIVE_DEPS); \
	echo 'TKC="$(TKC)"'; \
	echo 'TOKE_STDLIB="$(TOKE_STDLIB)"'; \
	echo "STDLIB_SRCS=\"$$srcs\""; \
	echo "VENDOR_SRCS=\"$$vendor\""; \
	echo 'OOKE_LL="$(OOKE_LL)"'; \
	echo 'CFLAGS="$(CFLAGS)"'; \
	echo 'LDFLAGS="$(LDFLAGS)"'; \
	echo "LIBS=\"$$libs\""

# check-toke-candidate — story 121.76: build ooke, link and run its unit tests
# and build an `ooke compile` app against a candidate toke tree (a toke branch
# about to merge), in a temporary worktree of HEAD.  Not part of `make test`:
# it needs a second toke.  See docs/RELEASING.md.
#     make check-toke-candidate TOKE_CANDIDATE=/path/to/toke
.PHONY: check-toke-candidate
check-toke-candidate:
	@test -n "$(TOKE_CANDIDATE)" || { echo "usage: make check-toke-candidate TOKE_CANDIDATE=/path/to/toke" >&2; exit 2; }
	@sh scripts/check_toke_candidate.sh "$(TOKE_CANDIDATE)"

# $(SRC)/_handlers.tk is generated from pages/ and is NOT tracked (story
# 134.22, see .gitignore), so removing it here is correct: `make` regenerates it.
clean:
	rm -f $(BIN) $(MAIN_LL) $(OOKE_LL) $(OOKE_TKI) $(SRC)/_handlers.tk $(SRC)/_floor.tk \
	      $(ASSERT_TKI) $(ASSERT_LL) $(PAGE_LL) $(PAGE_TKI)
	rmdir $(IFACE_DIR) 2>/dev/null || true

# ── Version and dependency gate (story 134.7) ────────────────────────────
# Single source of truth: ooke.toml [requires]. Never restate the floor here.
MIN_TOKE_VERSION := $(shell sed -n 's/^mintoke *= *"\(.*\)"/\1/p' ooke.toml)
MIN_TOKE_DATE    := $(shell sed -n 's/^mintokedate *= *"\(.*\)"/\1/p' ooke.toml)
MIN_TOKE_COMMIT  := $(shell sed -n 's/^mintokecommit *= *"\(.*\)"/\1/p' ooke.toml)
OOKE_VERSION     := $(shell cat VERSION)

.PHONY: check-versions check-toke-version check-ooke-version

check-versions: check-toke-version check-ooke-version

# Why three checks and not one semver: toke/VERSION has read 2.8.0 since
# 2026-06-21, and the v0.4 syntax break (Epic 116) plus the ADR-0010 capability
# model (Epic 124) both shipped under that same string. A semver compare alone
# therefore cannot express ooke's real floor. See docs/versioning.md.
# Its ERROR line splices $(OOKE_VERSION), so the VERSION format gate runs first
# (134.48): a VERSION holding `"` otherwise failed here as a bare shell syntax
# error, before check-ooke-version-format could name it.
check-toke-version: check-ooke-version-format
	@set -e; \
	if [ ! -f $(TOKE_ROOT)/VERSION ]; then \
		echo "ERROR: no toke checkout at $(TOKE_ROOT) (no VERSION file)"; exit 1; \
	fi; \
	TOKE_VER=$$(cat $(TOKE_ROOT)/VERSION); \
	LOWEST=$$(printf '%s\n%s\n' "$$TOKE_VER" "$(MIN_TOKE_VERSION)" | sort -V | head -1); \
	if [ "$$LOWEST" != "$(MIN_TOKE_VERSION)" ] && [ "$$TOKE_VER" != "$(MIN_TOKE_VERSION)" ]; then \
		echo "ERROR: ooke $(OOKE_VERSION) requires toke >= $(MIN_TOKE_VERSION), found $$TOKE_VER"; exit 1; \
	fi; \
	if [ ! -f $(TOKE_STDLIB)/capabilities.c ]; then \
		echo "ERROR: $(TOKE_STDLIB)/capabilities.c is missing — that toke predates ADR-0010 (2026-07-06)."; \
		echo "       ooke links capabilities.c and compiles with src/tkc.toml [capabilities];"; \
		echo "       toke >= $(MIN_TOKE_COMMIT) ($(MIN_TOKE_DATE)) is required. See docs/versioning.md."; exit 1; \
	fi; \
	if git -C $(TOKE_ROOT) rev-parse --git-dir >/dev/null 2>&1; then \
		HEAD_SHA=$$(git -C $(TOKE_ROOT) rev-parse --short HEAD); \
		HEAD_DATE=$$(git -C $(TOKE_ROOT) log -1 --format=%cs HEAD); \
		if git -C $(TOKE_ROOT) cat-file -e $(MIN_TOKE_COMMIT)^{commit} 2>/dev/null; then \
			if ! git -C $(TOKE_ROOT) merge-base --is-ancestor $(MIN_TOKE_COMMIT) HEAD; then \
				echo "ERROR: toke $$HEAD_SHA ($$HEAD_DATE) does not contain $(MIN_TOKE_COMMIT) — ooke's floor. See docs/versioning.md."; exit 1; \
			fi; \
		elif [ "$$HEAD_DATE" \< "$(MIN_TOKE_DATE)" ]; then \
			echo "ERROR: toke $$HEAD_SHA is dated $$HEAD_DATE, before ooke's floor $(MIN_TOKE_DATE). See docs/versioning.md."; exit 1; \
		fi; \
		echo "toke $$TOKE_VER @ $$HEAD_SHA ($$HEAD_DATE) >= floor $(MIN_TOKE_VERSION) / $(MIN_TOKE_COMMIT) ($(MIN_TOKE_DATE)) OK"; \
	else \
		echo "toke $$TOKE_VER (not a git checkout; capabilities.c present) >= floor $(MIN_TOKE_VERSION) OK"; \
	fi

# The version ooke prints must match the version it declares; src/cli.tk said
# "ooke 2.0.0" for three months while VERSION moved, so this is a real gate.
# Story 121.66 (i): VERSION is now the only place the version is written. The
# Makefile generates it into src/_floor.tk (ookeversion()) and cli.tk prints
# that, so this checks that cli.tk prints floor.ookeversion() and hard-codes
# no version of its own, and that VERSION can be spliced into a toke string.
check-ooke-version: check-ooke-version-format
	@set -e; \
	if grep -n '"ooke [0-9]' src/cli.tk; then \
		echo "ERROR: src/cli.tk hard-codes a version (above); print floor.ookeversion(), which is generated from VERSION"; exit 1; \
	fi; \
	if ! grep -q 'floor.ookeversion()' src/cli.tk; then \
		echo "ERROR: src/cli.tk does not print floor.ookeversion() (generated from VERSION $(OOKE_VERSION))"; exit 1; \
	fi; \
	echo "ooke $(OOKE_VERSION) declared once (VERSION -> src/_floor.tk ookeversion() -> ooke --version) OK"

# Story 134.48: this gate exists to reject a VERSION that is unsafe to splice,
# so it must not splice VERSION itself. It reads the value from an exported
# variable, so a `"` (or `'`, `$`, `(`...) cannot break the recipe's shell
# quoting. Splicing $(OOKE_VERSION) here turned a VERSION holding `"` into a
# shell syntax error (exit 2) before this ERROR was printed -- on every shell.
# macOS's bash echoes the broken source line, which contains "VERSION is", so
# test-version-source passed there; Linux's dash does not, so CI failed.
.PHONY: check-ooke-version-format
check-ooke-version-format: export OOKE_VERSION_UNCHECKED := $(OOKE_VERSION)
check-ooke-version-format:
	@if ! printf '%s' "$$OOKE_VERSION_UNCHECKED" | grep -Eq '^[0-9][0-9A-Za-z.+-]*$$'; then \
		printf "ERROR: VERSION is '%s': want one line of [0-9][0-9A-Za-z.+-]* (it is spliced into a toke string in src/_floor.tk)\n" "$$OOKE_VERSION_UNCHECKED" >&2; exit 1; \
	fi
