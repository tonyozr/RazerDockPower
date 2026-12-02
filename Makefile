# RazerDockPower build targets. All logic lives in scripts/build.swift.
SWIFT          ?= swift
BUILD          := $(SWIFT) scripts/build.swift
NOTARY_PROFILE ?= razer-notary

.DEFAULT_GOAL := help
.PHONY: help signing build install share release status bump clean

# Optional overrides for the signing configuration: make build TEAM_ID=XXXXXXXXXX BUNDLE_PREFIX=com.you
export TEAM_ID BUNDLE_PREFIX

help: ## Show targets
	@grep -E '^[a-z]+:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  make %-10s %s\n", $$1, $$2}'

signing: ## Show the Team ID and bundle prefix detected from Xcode (used at build time, never saved)
	@$(BUILD) signing

build: ## Debug build, development-signed (registered Macs only)
	@$(BUILD) build

install: ## Build, copy to /Applications and open (then: Install driver, replug the dock)
	@$(BUILD) install

share: ## Clean build + dist/RazerDockPower-<version>.zip with INSTALL.md
	@$(BUILD) share

release: ## Developer ID + notarization (NOTARY_PROFILE=razer-notary; needs Apple-approved DriverKit entitlements)
	@$(BUILD) release $(NOTARY_PROFILE)

status: ## Driver state, hub power limits, devices refused power, drutil
	@$(BUILD) status

bump: ## Increment the build number so macOS replaces an installed driver
	@$(BUILD) bump

clean: ## Remove build/ and dist/
	@$(BUILD) clean
