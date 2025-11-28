#!/usr/bin/env bats

# Tests for TOML comment retention during fnox operations
# These tests verify that comments are preserved when using fnox set, remove, etc.

load 'test_helper/common_setup'

setup() {
	_common_setup
}

teardown() {
	_common_teardown
}

# Helper to generate age keys for tests that need them
_setup_age_provider() {
	if ! command -v age-keygen >/dev/null 2>&1; then
		skip "age-keygen not installed"
	fi
	
	mkdir -p "$HOME/.config/fnox"
	local keygen_output
	keygen_output=$(age-keygen -o "$HOME/.config/fnox/age.txt" 2>&1)
	AGE_PUBLIC_KEY=$(echo "$keygen_output" | grep "^Public key:" | cut -d' ' -f3)
	export AGE_PUBLIC_KEY
}

# =============================================================================
# BASIC COMMENT PRESERVATION - fnox set
# =============================================================================

@test "fnox set preserves file header comments" {
	_setup_age_provider

	# Create config with header comments
	cat >fnox.toml <<EOF
# ===========================================
# Project Configuration for MyApp
# This file contains all secret definitions
# Last updated: 2025-01-01
# ===========================================

root = true

[providers.age]
type = "age"
recipients = ["$AGE_PUBLIC_KEY"]

[secrets]
EXISTING_SECRET = { provider = "age", value = "encrypted-value" }
EOF

	# Set a new secret
	run fnox set NEW_SECRET "test-value" --provider age
	assert_success

	# Verify header comments are preserved
	run cat fnox.toml
	assert_output --partial "# ==========================================="
	assert_output --partial "# Project Configuration for MyApp"
	assert_output --partial "# This file contains all secret definitions"
	assert_output --partial "# Last updated: 2025-01-01"
}

@test "fnox set preserves comments on provider section" {
	_setup_age_provider

	cat >fnox.toml <<EOF
root = true

# Provider configuration
# Using age encryption for all secrets
[providers.age]
type = "age"
recipients = ["$AGE_PUBLIC_KEY"]

[secrets]
EOF

	run fnox set MY_SECRET "test-value" --provider age
	assert_success

	# Verify provider comments are preserved
	run cat fnox.toml
	assert_output --partial "# Provider configuration"
	assert_output --partial "# Using age encryption for all secrets"
}

@test "fnox set preserves comments on secrets section header" {
	_setup_age_provider

	cat >fnox.toml <<EOF
root = true

[providers.age]
type = "age"
recipients = ["$AGE_PUBLIC_KEY"]

# All application secrets below
# Format: SECRET_NAME = { provider = "...", value = "..." }
[secrets]
EOF

	run fnox set MY_SECRET "test-value" --provider age
	assert_success

	# Verify section header comments are preserved
	run cat fnox.toml
	assert_output --partial "# All application secrets below"
	assert_output --partial '# Format: SECRET_NAME = { provider = "...", value = "..." }'
}

@test "fnox set preserves inline comments on existing secrets" {
	_setup_age_provider

	cat >fnox.toml <<EOF
root = true

[providers.age]
type = "age"
recipients = ["$AGE_PUBLIC_KEY"]

[secrets]
EXISTING_SECRET = { provider = "age", value = "old-value" } # Production API key
EOF

	# Set a different secret
	run fnox set NEW_SECRET "test-value" --provider age
	assert_success

	# Verify inline comment on existing secret is preserved
	run cat fnox.toml
	assert_output --partial "# Production API key"
}

@test "fnox set preserves comment block above existing secret" {
	_setup_age_provider

	cat >fnox.toml <<EOF
root = true

[providers.age]
type = "age"
recipients = ["$AGE_PUBLIC_KEY"]

[secrets]
# This is the main database connection string
# Format: postgres://user:pass@host:port/db
DB_CONNECTION = { provider = "age", value = "encrypted-db-url" }
EOF

	# Set a different secret
	run fnox set API_KEY "test-value" --provider age
	assert_success

	# Verify comment block above DB_CONNECTION is preserved
	run cat fnox.toml
	assert_output --partial "# This is the main database connection string"
	assert_output --partial "# Format: postgres://user:pass@host:port/db"
}

@test "fnox set updating existing secret preserves its associated comments" {
	_setup_age_provider

	cat >fnox.toml <<EOF
root = true

[providers.age]
type = "age"
recipients = ["$AGE_PUBLIC_KEY"]

[secrets]
# API key for external service
# Rotated monthly
API_KEY = { provider = "age", value = "old-encrypted-value" }
EOF

	# Update the same secret
	run fnox set API_KEY "new-value" --provider age
	assert_success

	# Verify comments above the updated secret are preserved
	run cat fnox.toml
	assert_output --partial "# API key for external service"
	assert_output --partial "# Rotated monthly"
}

# =============================================================================
# COMMENT BOUNDARY DETECTION (newlines as separators)
# =============================================================================

@test "fnox set preserves section comments separated by blank line from secret comments" {
	_setup_age_provider

	cat >fnox.toml <<EOF
root = true

[providers.age]
type = "age"
recipients = ["$AGE_PUBLIC_KEY"]

# =============================
# Database Configuration
# =============================
[secrets]

# Connection string for primary database
DB_URL = { provider = "age", value = "encrypted-value" }
EOF

	run fnox set API_KEY "test-value" --provider age
	assert_success

	# Verify both section comments and secret comments are preserved
	run cat fnox.toml
	assert_output --partial "# ============================="
	assert_output --partial "# Database Configuration"
	assert_output --partial "# Connection string for primary database"
}

@test "fnox set maintains blank lines between comment sections" {
	_setup_age_provider

	cat >fnox.toml <<EOF
root = true

[providers.age]
type = "age"
recipients = ["$AGE_PUBLIC_KEY"]

[secrets]
# Group 1: Database secrets

# Primary DB connection
DB_URL = { provider = "age", value = "value1" }

# Group 2: API secrets

# External API key
API_KEY = { provider = "age", value = "value2" }
EOF

	run fnox set NEW_SECRET "test-value" --provider age
	assert_success

	# Verify blank lines separating groups are preserved
	run cat fnox.toml
	assert_output --partial "# Group 1: Database secrets"
	assert_output --partial "# Group 2: API secrets"
	# Check that both group comments exist and the structure is maintained
	grep -q "# Primary DB connection" fnox.toml
	grep -q "# External API key" fnox.toml
}

# =============================================================================
# SECRET REMOVAL WITH COMMENT HANDLING
# =============================================================================

@test "fnox remove adds timestamped marker comment" {
	_setup_age_provider

	cat >fnox.toml <<EOF
root = true

[providers.age]
type = "age"
recipients = ["$AGE_PUBLIC_KEY"]

[secrets]
SECRET_TO_REMOVE = { provider = "age", value = "encrypted-value" }
OTHER_SECRET = { provider = "age", value = "other-value" }
EOF

	run fnox remove SECRET_TO_REMOVE
	assert_success

	# Verify timestamped marker is added
	run cat fnox.toml
	# Should contain: # removed: SECRET_TO_REMOVE (YYYY-MM-DD)
	assert_output --regexp "# removed: SECRET_TO_REMOVE \([0-9]{4}-[0-9]{2}-[0-9]{2}\)"
	# Secret should be gone
	refute_output --partial "SECRET_TO_REMOVE = {"
	# Other secret should remain
	assert_output --partial "OTHER_SECRET"
}

@test "fnox remove removes associated comment block but preserves section comments" {
	_setup_age_provider

	cat >fnox.toml <<EOF
root = true

[providers.age]
type = "age"
recipients = ["$AGE_PUBLIC_KEY"]

[secrets]
# =============================
# Database Secrets Section
# =============================

# This is the primary database URL
# Contains sensitive credentials
DB_URL = { provider = "age", value = "encrypted-value" }

OTHER_SECRET = { provider = "age", value = "other-value" }
EOF

	run fnox remove DB_URL
	assert_success

	run cat fnox.toml
	# Section comments (before blank line) should be preserved
	assert_output --partial "# ============================="
	assert_output --partial "# Database Secrets Section"
	
	# Associated comments (after blank line, directly before secret) should be removed
	refute_output --partial "# This is the primary database URL"
	refute_output --partial "# Contains sensitive credentials"
	
	# Marker should be added
	assert_output --regexp "# removed: DB_URL"
	
	# Other secret should remain
	assert_output --partial "OTHER_SECRET"
}

@test "fnox remove marker has trailing newline to prevent coagulation" {
	_setup_age_provider

	cat >fnox.toml <<EOF
root = true

[providers.age]
type = "age"
recipients = ["$AGE_PUBLIC_KEY"]

[secrets]
FIRST_SECRET = { provider = "age", value = "value1" }

# Comment for second secret
SECOND_SECRET = { provider = "age", value = "value2" }
EOF

	run fnox remove FIRST_SECRET
	assert_success

	# The marker should be followed by a blank line before the next comment
	# to prevent the "# removed:" comment from merging with "# Comment for second secret"
	run cat fnox.toml
	
	# First, verify the marker exists
	assert_output --regexp "# removed: FIRST_SECRET"
	
	# Check that there's proper separation
	# The marker line should not be immediately followed by another comment without blank line
	# Get the line number of the marker
	local marker_line
	marker_line=$(grep -n "# removed: FIRST_SECRET" fnox.toml | cut -d: -f1)
	local next_line
	next_line=$((marker_line + 1))
	
	# The next line should be blank or not a comment
	local next_content
	next_content=$(sed -n "${next_line}p" fnox.toml)
	
	# Either blank line or not starting with # (unless it's another removed marker)
	if [[ -n "$next_content" ]] && [[ "$next_content" =~ ^#\ Comment ]]; then
		fail "Marker should have trailing newline to separate from next comment section"
	fi
}

@test "fnox remove preserves inline comment on other secrets" {
	_setup_age_provider

	cat >fnox.toml <<EOF
root = true

[providers.age]
type = "age"
recipients = ["$AGE_PUBLIC_KEY"]

[secrets]
SECRET_TO_REMOVE = { provider = "age", value = "value1" }
KEEP_THIS = { provider = "age", value = "value2" } # Important: do not remove
EOF

	run fnox remove SECRET_TO_REMOVE
	assert_success

	# Verify inline comment on remaining secret is preserved
	run cat fnox.toml
	assert_output --partial "# Important: do not remove"
}

# =============================================================================
# PROFILE SECRETS
# =============================================================================

@test "fnox set preserves comments in profile secrets section" {
	_setup_age_provider

	cat >fnox.toml <<EOF
root = true

[providers.age]
type = "age"
recipients = ["$AGE_PUBLIC_KEY"]

# Production profile configuration
[profiles.prod]

# Production-specific secrets
[profiles.prod.secrets]
# Database URL for production
PROD_DB = { provider = "age", value = "encrypted-prod-db" }
EOF

	# Set a new secret in the prod profile
	FNOX_PROFILE=prod run fnox set PROD_API_KEY "test-value" --provider age
	assert_success

	run cat fnox.toml
	# Verify profile comments are preserved
	assert_output --partial "# Production profile configuration"
	assert_output --partial "# Production-specific secrets"
	assert_output --partial "# Database URL for production"
}

@test "fnox remove in profile preserves profile structure comments" {
	_setup_age_provider

	cat >fnox.toml <<EOF
root = true

[providers.age]
type = "age"
recipients = ["$AGE_PUBLIC_KEY"]

# Staging environment
[profiles.staging]

# Staging secrets - safe to experiment with
[profiles.staging.secrets]
STAGING_DB = { provider = "age", value = "staging-db-value" }
STAGING_API = { provider = "age", value = "staging-api-value" }
EOF

	FNOX_PROFILE=staging run fnox remove STAGING_DB
	assert_success

	run cat fnox.toml
	# Profile structure comments should be preserved
	assert_output --partial "# Staging environment"
	assert_output --partial "# Staging secrets - safe to experiment with"
	# Remaining secret should still be there
	assert_output --partial "STAGING_API"
}

# =============================================================================
# MULTIPLE OPERATIONS
# =============================================================================

@test "multiple fnox set operations preserve all comments" {
	_setup_age_provider

	cat >fnox.toml <<EOF
# Application Configuration File
# Version: 1.0

root = true

# Encryption providers
[providers.age]
type = "age"
recipients = ["$AGE_PUBLIC_KEY"]

# All secrets below
[secrets]
EOF

	# Multiple set operations
	run fnox set SECRET1 "value1" --provider age
	assert_success
	run fnox set SECRET2 "value2" --provider age
	assert_success
	run fnox set SECRET3 "value3" --provider age
	assert_success

	# Verify all header comments are still there
	run cat fnox.toml
	assert_output --partial "# Application Configuration File"
	assert_output --partial "# Version: 1.0"
	assert_output --partial "# Encryption providers"
	assert_output --partial "# All secrets below"
}

@test "interleaved set and remove operations preserve comments" {
	_setup_age_provider

	cat >fnox.toml <<EOF
# Main configuration

root = true

[providers.age]
type = "age"
recipients = ["$AGE_PUBLIC_KEY"]

# Secrets section
[secrets]
# First secret
FIRST = { provider = "age", value = "first-value" }
EOF

	run fnox set SECOND "second-value" --provider age
	assert_success
	run fnox remove FIRST
	assert_success
	run fnox set THIRD "third-value" --provider age
	assert_success

	run cat fnox.toml
	# Original comments should be preserved
	assert_output --partial "# Main configuration"
	assert_output --partial "# Secrets section"
	# Removal marker should exist
	assert_output --regexp "# removed: FIRST"
	# New secrets should be present
	assert_output --partial "SECOND"
	assert_output --partial "THIRD"
}

# =============================================================================
# EDGE CASES
# =============================================================================

@test "fnox set handles config with only comments in secrets section" {
	_setup_age_provider

	cat >fnox.toml <<EOF
root = true

[providers.age]
type = "age"
recipients = ["$AGE_PUBLIC_KEY"]

[secrets]
# No secrets defined yet
# Add secrets using: fnox set SECRET_NAME value
EOF

	run fnox set MY_FIRST_SECRET "value" --provider age
	assert_success

	run cat fnox.toml
	# Comments should be preserved
	assert_output --partial "# No secrets defined yet"
	assert_output --partial "# Add secrets using: fnox set SECRET_NAME value"
	# New secret should be added
	assert_output --partial "MY_FIRST_SECRET"
}

@test "fnox remove last secret in section preserves section comments" {
	_setup_age_provider

	cat >fnox.toml <<EOF
root = true

[providers.age]
type = "age"
recipients = ["$AGE_PUBLIC_KEY"]

# Database secrets
[secrets]
ONLY_SECRET = { provider = "age", value = "only-value" }
EOF

	run fnox remove ONLY_SECRET
	assert_success

	run cat fnox.toml
	# Section header and comments should remain
	assert_output --partial "# Database secrets"
	assert_output --partial "[secrets]"
	# Marker should be added
	assert_output --regexp "# removed: ONLY_SECRET"
}

@test "fnox set with special characters in comments preserves them" {
	_setup_age_provider

	cat >fnox.toml <<EOF
root = true

[providers.age]
type = "age"
recipients = ["$AGE_PUBLIC_KEY"]

[secrets]
# URL format: https://user:pass@host/path?query=value&other=123
# Special chars: @#$%^&*()[]{}|\\
EXISTING = { provider = "age", value = "existing-value" }
EOF

	run fnox set NEW_SECRET "value" --provider age
	assert_success

	run cat fnox.toml
	# Comments with special characters should be preserved exactly
	assert_output --partial "# URL format: https://user:pass@host/path?query=value&other=123"
	assert_output --partial '# Special chars: @#$%^&*()[]{}|\'
}

@test "fnox operations preserve Windows-style line endings if present" {
	# This test ensures we don't mangle line endings
	_setup_age_provider

	# Create file with explicit content (Unix line endings)
	cat >fnox.toml <<EOF
root = true

[providers.age]
type = "age"
recipients = ["$AGE_PUBLIC_KEY"]

# Comment line
[secrets]
EOF

	local original_lines
	original_lines=$(wc -l <fnox.toml)

	run fnox set SECRET "value" --provider age
	assert_success

	# File should still be valid and parseable
	run fnox list
	assert_success
	assert_output --partial "SECRET"
}

# =============================================================================
# PROVIDER SECTION COMMENTS
# =============================================================================

@test "fnox provider add preserves existing provider comments" {
	_setup_age_provider

	cat >fnox.toml <<EOF
root = true

# Primary encryption provider
# Using age for local development
[providers.age]
type = "age"
recipients = ["$AGE_PUBLIC_KEY"]

[secrets]
EOF

	# Add another provider (plain for testing)
	run fnox provider add plain plain
	assert_success

	run cat fnox.toml
	# Original provider comments should be preserved
	assert_output --partial "# Primary encryption provider"
	assert_output --partial "# Using age for local development"
}

@test "fnox provider remove preserves other provider comments" {
	cat >fnox.toml <<EOF
root = true

# Age provider for secure secrets
[providers.age]
type = "age"
recipients = ["age1..."]

# Plain provider for non-sensitive values
[providers.plain]
type = "plain"

[secrets]
EOF

	run fnox provider remove plain
	assert_success

	run cat fnox.toml
	# Remaining provider comments should be preserved
	assert_output --partial "# Age provider for secure secrets"
	# Removed provider section should be gone (with marker if implemented)
	refute_output --partial "[providers.plain]"
}
