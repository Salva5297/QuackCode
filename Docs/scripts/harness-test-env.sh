#!/usr/bin/env bash
#
# Installs every CLI harness QuackCode drives (Claude Code, Codex,
# Antigravity and OpenCode) into an isolated directory and runs the live
# harness tests against those binaries.
#
# Usage:
#   Docs/scripts/harness-test-env.sh [options] [command] [-- swift test args]
#
# Commands:
#   all       Install missing harnesses and run the live tests (default)
#   install   Install missing harnesses and show their versions
#   test      Install missing harnesses and run the tests
#   clean     Remove the isolated environment
#
# Options:
#   --force   Reinstall every harness even if it is already present
#   -h, --help
#
# Environment:
#   QUACKCODE_HARNESS_ENV   Where the harnesses are installed
#                           (default: $HOME/.cache/quackcode-harness-env)

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
ENV_DIR="${QUACKCODE_HARNESS_ENV:-$HOME/.cache/quackcode-harness-env}"
BIN_DIR="$ENV_DIR/bin"
HOME_DIR="$ENV_DIR/home"
TMP_DIR="$ENV_DIR/tmp"

MODE="all"
FORCE=0
SWIFT_TEST_ARGS=()

usage() {
    sed -n '2,22p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

log() {
    printf '==> %s\n' "$*" >&2
}

fail() {
    printf 'error: %s\n' "$*" >&2
    exit 1
}

require_tools() {
    for tool in curl tar uname mkdir ln rm sed; do
        command -v "$tool" >/dev/null 2>&1 || fail "required tool not found: $tool"
    done
}

detect_platform() {
    case "$(uname -s)" in
        Darwin) OS_NAME="darwin" ;;
        Linux) OS_NAME="linux" ;;
        *) fail "unsupported operating system: $(uname -s)" ;;
    esac
    case "$(uname -m)" in
        arm64|aarch64) ARCH_NAME="arm64" ;;
        x86_64|amd64) ARCH_NAME="x64" ;;
        *) fail "unsupported architecture: $(uname -m)" ;;
    esac
}

prepare_dirs() {
    mkdir -p \
        "$BIN_DIR" \
        "$HOME_DIR/.claude" \
        "$HOME_DIR/.codex" \
        "$HOME_DIR/.config" \
        "$HOME_DIR/.local/share" \
        "$HOME_DIR/.cache" \
        "$HOME_DIR/.gemini/antigravity-cli" \
        "$TMP_DIR"
}

harness_version() {
    local command="$1"
    HOME="$HOME_DIR" \
    CODEX_HOME="$HOME_DIR/.codex" \
    CLAUDE_CONFIG_DIR="$HOME_DIR/.claude" \
    XDG_CONFIG_HOME="$HOME_DIR/.config" \
    XDG_DATA_HOME="$HOME_DIR/.local/share" \
    XDG_CACHE_HOME="$HOME_DIR/.cache" \
    PATH="$BIN_DIR:$PATH" \
    "$BIN_DIR/$command" --version 2>/dev/null | head -n 1 || true
}

install_claude() {
    if [ "$FORCE" -eq 1 ]; then
        rm -f "$BIN_DIR/claude" "$HOME_DIR/.local/bin/claude"
    fi
    if [ -x "$BIN_DIR/claude" ]; then
        log "Claude Code already installed at $BIN_DIR/claude"
        return 0
    fi
    log "Installing Claude Code..."
    mkdir -p "$HOME_DIR"
    local install_log="$TMP_DIR/claude-install.log"
    if ! curl -fsSL https://claude.ai/install.sh | HOME="$HOME_DIR" bash -s -- stable >"$install_log" 2>&1; then
        cat "$install_log" >&2
        fail "Claude Code installation failed"
    fi
    if [ -x "$HOME_DIR/.local/bin/claude" ]; then
        ln -sfn "$HOME_DIR/.local/bin/claude" "$BIN_DIR/claude"
    elif [ -x "$HOME_DIR/.claude/local/claude" ]; then
        ln -sfn "$HOME_DIR/.claude/local/claude" "$BIN_DIR/claude"
    else
        fail "Claude Code installer did not place a claude binary under $HOME_DIR"
    fi
    log "Claude Code installed: $(harness_version claude)"
}

install_codex() {
    if [ "$FORCE" -eq 1 ]; then
        rm -f "$BIN_DIR/codex"
        rm -rf "$ENV_DIR/codex"
    fi
    if [ -x "$BIN_DIR/codex" ]; then
        log "Codex already installed at $BIN_DIR/codex"
        return 0
    fi
    log "Installing Codex..."
    local metadata version package_dir archive stage binary
    metadata="$(curl -fsSL https://registry.npmjs.org/@openai%2fcodex/latest)"
    version="$(printf '%s' "$metadata" | tr -d '\n\r\t' | sed -n 's/.*"version":"\([^"]*\)".*/\1/p')"
    [ -n "$version" ] || fail "could not read the latest Codex version from the npm registry"
    package_dir="$ENV_DIR/codex"
    archive="$TMP_DIR/codex-$version-$OS_NAME-$ARCH_NAME.tgz"
    stage="$TMP_DIR/codex-stage"
    rm -rf "$package_dir" "$stage" "$archive"
    mkdir -p "$package_dir" "$stage"
    if ! curl -fsSL "https://registry.npmjs.org/@openai/codex/-/codex-$version-$OS_NAME-$ARCH_NAME.tgz" -o "$archive" \
        || ! tar -xzf "$archive" -C "$stage"; then
        rm -rf "$package_dir" "$stage" "$archive"
        fail "could not download or unpack Codex $version-$OS_NAME-$ARCH_NAME"
    fi
    binary="$(find "$stage" -type f -name codex 2>/dev/null | head -n 1 || true)"
    [ -n "$binary" ] || fail "the Codex package did not contain a codex binary"
    cp "$binary" "$package_dir/codex"
    chmod 755 "$package_dir/codex"
    ln -sfn "$package_dir/codex" "$BIN_DIR/codex"
    rm -rf "$archive" "$stage"
    log "Codex installed: $(harness_version codex)"
}

install_antigravity() {
    if [ "$FORCE" -eq 1 ]; then
        rm -f "$BIN_DIR/agy" "$HOME_DIR/.local/bin/agy"
    fi
    if [ -x "$BIN_DIR/agy" ]; then
        log "Antigravity CLI already installed at $BIN_DIR/agy"
        return 0
    fi
    log "Installing Antigravity CLI..."
    mkdir -p "$HOME_DIR"
    local install_log="$TMP_DIR/antigravity-install.log"
    if ! curl -fsSL https://antigravity.google/cli/install.sh \
        | HOME="$HOME_DIR" bash -s -- --dir "$BIN_DIR" >"$install_log" 2>&1; then
        cat "$install_log" >&2
        fail "Antigravity CLI installation failed"
    fi
    if [ ! -x "$BIN_DIR/agy" ] && [ -x "$HOME_DIR/.local/bin/agy" ]; then
        ln -sfn "$HOME_DIR/.local/bin/agy" "$BIN_DIR/agy"
    fi
    [ -x "$BIN_DIR/agy" ] || fail "Antigravity CLI installer did not place agy in $BIN_DIR"
    log "Antigravity CLI installed: $(harness_version agy)"
}

install_opencode() {
    if [ "$FORCE" -eq 1 ]; then
        rm -f "$BIN_DIR/opencode" "$HOME_DIR/.opencode/bin/opencode"
    fi
    if [ -x "$BIN_DIR/opencode" ]; then
        log "OpenCode already installed at $BIN_DIR/opencode"
        return 0
    fi
    log "Installing OpenCode..."
    mkdir -p "$HOME_DIR"
    local install_log="$TMP_DIR/opencode-install.log"
    if ! curl -fsSL https://opencode.ai/install \
        | HOME="$HOME_DIR" bash -s -- --no-modify-path >"$install_log" 2>&1; then
        cat "$install_log" >&2
        fail "OpenCode installation failed"
    fi
    if [ -x "$HOME_DIR/.opencode/bin/opencode" ]; then
        ln -sfn "$HOME_DIR/.opencode/bin/opencode" "$BIN_DIR/opencode"
    else
        fail "OpenCode installer did not place opencode under $HOME_DIR"
    fi
    log "OpenCode installed: $(harness_version opencode)"
}

verify_installation() {
    local missing=0 command version
    for command in claude codex agy opencode; do
        if [ ! -x "$BIN_DIR/$command" ]; then
            printf 'missing: %s\n' "$command" >&2
            missing=1
            continue
        fi
        version="$(harness_version "$command")"
        printf '%-8s %s\n' "$command" "${version:-installed}"
    done
    [ "$missing" -eq 0 ] || fail "one or more harnesses could not be installed"
}

install_all() {
    require_tools
    detect_platform
    prepare_dirs
    install_claude
    install_codex
    install_antigravity
    install_opencode
    verify_installation
}

run_tests() {
    install_all
    log "Running Swift tests with live harnesses from $BIN_DIR"
    if [ "${#SWIFT_TEST_ARGS[@]}" -gt 0 ]; then
        (
            cd "$REPO_ROOT"
            PATH="$BIN_DIR:$PATH" \
            QUACKCODE_LIVE_HARNESSES=1 \
            QUACKCODE_HARNESS_ENV="$ENV_DIR" \
            swift test "${SWIFT_TEST_ARGS[@]}"
        )
    else
        (
            cd "$REPO_ROOT"
            PATH="$BIN_DIR:$PATH" \
            QUACKCODE_LIVE_HARNESSES=1 \
            QUACKCODE_HARNESS_ENV="$ENV_DIR" \
            swift test
        )
    fi
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        all|install|test|clean)
            MODE="$1"
            shift
            ;;
        --force)
            FORCE=1
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        --)
            shift
            while [ "$#" -gt 0 ]; do
                SWIFT_TEST_ARGS+=("$1")
                shift
            done
            ;;
        *)
            printf 'unknown argument: %s\n\n' "$1" >&2
            usage >&2
            exit 2
            ;;
    esac
done

case "$MODE" in
    install)
        install_all
        ;;
    test)
        run_tests
        ;;
    all)
        run_tests
        ;;
    clean)
        rm -rf "$ENV_DIR"
        log "Removed $ENV_DIR"
        ;;
esac
