# ReviewOps — Unified macOS Build, Verification & Release Makefile
# Automatically selects CommandLineTools when Xcode license has not been accepted.

SHELL := /bin/zsh
.DEFAULT_GOAL := help

DEV_DIR := $(shell if xcode-select -p >/dev/null 2>&1 && [ -d /Library/Developer/CommandLineTools ]; then echo /Library/Developer/CommandLineTools; else xcode-select -p 2>/dev/null || echo /Library/Developer/CommandLineTools; fi)
export DEVELOPER_DIR ?= $(DEV_DIR)
export SDKROOT ?= $(shell if [ -d /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk ]; then echo /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk; fi)

APP_NAME        := ReviewOps
VERSION         := 1.0.0
ARCH            := arm64
SWIFT           := swift
SWIFT_FLAGS     ?= --disable-sandbox
BUILD_DIR       := build
UNSIGNED_APP    := $(BUILD_DIR)/unsigned/$(APP_NAME).app
SIGNED_APP      := $(BUILD_DIR)/signed/$(APP_NAME).app
DEV_APP         := $(BUILD_DIR)/dev/$(APP_NAME)-Dev.app
DIST_DIR        := $(BUILD_DIR)/dist
DMG_PATH        := $(DIST_DIR)/$(APP_NAME)-$(VERSION)-$(ARCH).dmg
SYMBOLS_DIR     := $(BUILD_DIR)/symbols

.PHONY: doctor bootstrap build run dev test test-integration lint format demo install release sign notarize dmg verify clean help

help: ## Show all available Makefile targets
	@echo "ReviewOps Build System (DEVELOPER_DIR=$(DEVELOPER_DIR))"
	@echo ""
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  %-18s %s\n", $$1, $$2}'

doctor: ## Validate macOS development tools (never silently installs dependencies)
	@echo "==> Checking macOS toolchain..."
	@echo "    OS:            $$(sw_vers -productName) $$(sw_vers -productVersion)"
	@echo "    Architecture:  $$(uname -m)"
	@echo "    DEVELOPER_DIR: $(DEVELOPER_DIR)"
	@command -v $(SWIFT) >/dev/null || { echo "ERROR: swift not found."; exit 1; }
	@echo "    Swift:         $$($(SWIFT) --version | head -n 1)"
	@command -v git >/dev/null || { echo "ERROR: git not found."; exit 1; }
	@echo "    Git:           $$(git --version)"
	@command -v codesign >/dev/null || { echo "ERROR: codesign not found."; exit 1; }
	@command -v hdiutil >/dev/null || { echo "ERROR: hdiutil not found."; exit 1; }
	@command -v plutil >/dev/null || { echo "ERROR: plutil not found."; exit 1; }
	@command -v iconutil >/dev/null || { echo "ERROR: iconutil not found."; exit 1; }
	@command -v sqlite3 >/dev/null || { echo "ERROR: sqlite3 not found."; exit 1; }
	@echo "    All required build & packaging tools are ready."

bootstrap: doctor ## Prepare local build directories and resolve SwiftPM graph
	@mkdir -p $(BUILD_DIR)/unsigned $(BUILD_DIR)/signed $(BUILD_DIR)/dev $(DIST_DIR) $(SYMBOLS_DIR)
	@$(SWIFT) package $(SWIFT_FLAGS) resolve --disable-automatic-resolution || true
	@echo "==> Bootstrap complete (zero remote dependencies required)."

build: ## Build debug binaries and assemble ReviewOps-Dev.app (ad-hoc signed, no creds required)
	@echo "==> Building ReviewOps (debug, $(ARCH))..."
	@$(SWIFT) build $(SWIFT_FLAGS) --arch $(ARCH) -c debug
	@./scripts/package_app.sh debug $(DEV_APP) com.reviewops.app.dev "$(VERSION)"

run: build ## Launch the built ReviewOps-Dev.app
	@open "$(CURDIR)/$(DEV_APP)"

dev: build ## Launch ReviewOps-Dev.app with isolated ReviewOps-Dev state directory
	@REVIEWOPS_HOME="$$HOME/Library/Application Support/ReviewOps-Dev" open -n "$(CURDIR)/$(DEV_APP)" --args --dev

demo: build ## Launch ReviewOps-Dev.app in isolated offline Demo Mode + Guided Tour
	@open -n "$(CURDIR)/$(DEV_APP)" --args --demo

test: ## Run ReviewOpsCore unit tests
	@$(SWIFT) run $(SWIFT_FLAGS) --arch $(ARCH) reviewops-tests unit

test-integration: ## Run end-to-end integration & adversarial security tests
	@$(SWIFT) run $(SWIFT_FLAGS) --arch $(ARCH) reviewops-tests integration

lint: ## Run swift-format lint check (non-destructive)
	@if $(SWIFT) format --version >/dev/null 2>&1; then \
		$(SWIFT) format lint --recursive Sources Tests || true; \
		echo "==> Lint pass completed."; \
	else \
		echo "swift-format not available; skipping lint."; \
	fi

format: ## Format Swift sources with swift-format
	@$(SWIFT) format --in-place --recursive Sources Tests

install: build ## Safely install ReviewOps-Dev.app to /Applications (never overwrites signed prod app)
	@echo "==> Installing $(APP_NAME)-Dev.app to /Applications/$(APP_NAME)-Dev.app..."
	@rm -rf "/Applications/$(APP_NAME)-Dev.app"
	@cp -R "$(DEV_APP)" "/Applications/$(APP_NAME)-Dev.app"
	@echo "==> Installed /Applications/$(APP_NAME)-Dev.app"

release: ## Build optimized release binaries and assemble unsigned ReviewOps.app bundle
	@echo "==> Building ReviewOps (release, $(ARCH))..."
	@$(SWIFT) build $(SWIFT_FLAGS) --arch $(ARCH) -c release
	@./scripts/package_app.sh release $(UNSIGNED_APP) com.reviewops.app "$(VERSION)"
	@./scripts/release_pipeline.sh sbom "$(UNSIGNED_APP)" "$(DIST_DIR)"

sign: release ## Inside-out Developer ID + Hardened Runtime signing (requires REVIEWOPS_SIGNING_IDENTITY)
	@./scripts/release_pipeline.sh sign "$(UNSIGNED_APP)" "$(SIGNED_APP)"

notarize: sign ## Two-pass Apple notarization & stapling (requires REVIEWOPS_NOTARY_PROFILE)
	@./scripts/release_pipeline.sh notarize "$(SIGNED_APP)" "$(DIST_DIR)"

dmg: ## Package DMG image + SHA-256 checksum (uses signed app if present, else release app)
	@TARGET_APP="$(SIGNED_APP)"; \
	if [ ! -d "$$TARGET_APP" ]; then \
		$(MAKE) release; \
		TARGET_APP="$(UNSIGNED_APP)"; \
	fi; \
	./scripts/release_pipeline.sh dmg "$$TARGET_APP" "$(DMG_PATH)"

verify: ## Verify bundle structure, codesign, arch, linked dylibs, and plist integrity
	@TARGET_APP="$(SIGNED_APP)"; \
	if [ ! -d "$$TARGET_APP" ]; then TARGET_APP="$(UNSIGNED_APP)"; fi; \
	if [ ! -d "$$TARGET_APP" ]; then TARGET_APP="$(DEV_APP)"; fi; \
	./scripts/release_pipeline.sh verify "$$TARGET_APP"

clean: ## Remove generated build artifacts
	@rm -rf $(BUILD_DIR) .build
	@echo "==> Cleaned build artifacts."
