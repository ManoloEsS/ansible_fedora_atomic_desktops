#!/usr/bin/env bash
# Read-only verification for the Atomic desktop setup.
set -Eeuo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
# shellcheck source=common.sh
source "$SCRIPT_DIR/common.sh"

failures=0
warnings=0

pass() { printf 'PASS: %s\n' "$*"; }
fail() { printf 'FAIL: %s\n' "$*" >&2; ((failures += 1)); }
verify_warn() { printf 'WARN: %s\n' "$*" >&2; ((warnings += 1)); }

check_command() {
  local command_name=$1
  if command -v "$command_name" >/dev/null 2>&1; then
    pass "command available: $command_name"
  else
    fail "command unavailable: $command_name"
  fi
}

check_service() {
  local unit=$1
  if ! unit_exists "$unit"; then
    fail "$unit is not installed"
  elif ! systemctl is-enabled --quiet "$unit"; then
    fail "$unit is not enabled"
  elif ! systemctl is-active --quiet "$unit"; then
    fail "$unit is not active"
  else
    pass "$unit is enabled and active"
  fi
}

check_link() {
  local target=$1 expected=$2 actual
  actual=$(readlink -f -- "$target" 2>/dev/null || true)
  if [[ -L "$target" && $actual == "$expected" ]]; then
    pass "managed link: $target"
  else
    fail "managed link missing or incorrect: $target"
  fi
}

# Niri's local layout is independent of Umbriel's machine-local configuration.
check_output_layout() {
  if ! niri msg outputs >/dev/null 2>&1; then
    verify_warn "Niri output state unavailable outside the graphical session"
  else
    pass "Niri output state available (inspect niri msg outputs for the local layout)"
  fi
}

# Rolling Mise tools parsed from mise.toml [tools] (keys may be `name` or
# `backend:name/path`; the binary is the text after the last `/` or `:`).
mise_tools() {
  awk '/^\[tools\]/{flag=1; next} /^\[/{flag=0} flag' "$REPO_ROOT/mise.toml" \
    | sed -n 's/^[[:space:]]*"*\([^"=[:space:]]*\)"*[[:space:]]*=.*/\1/p' \
    | while IFS= read -r key; do
      key=${key##*/}; key=${key##*:}; [[ -n $key ]] && printf '%s\n' "$key"
    done | sort -u
}

mise_tool_available() {
  case $1 in
    neovim) "$MISE_BIN" exec -- nvim --version >/dev/null 2>&1 ;;
    ripgrep) "$MISE_BIN" exec -- rg --version >/dev/null 2>&1 ;;
    tree-sitter) "$MISE_BIN" exec -- tree-sitter --version >/dev/null 2>&1 ;;
    *) "$MISE_BIN" which "$1" >/dev/null 2>&1 ;;
  esac
}

while (($#)); do
  case $1 in
    --dry-run) DRY_RUN=true ;;
    --profile)
      (($# >= 2)) || usage_error "--profile requires a value"
      select_profile "$2"
      shift
      ;;
    -h|--help)
      printf 'Usage: %s [--profile NAME] [--dry-run]\n' "${0##*/}"
      exit 0
      ;;
    *) usage_error "unknown option: $1" ;;
  esac
  shift
done

for file in config.toml input.toml keybinds.toml submaps.toml layout.toml rules.toml; do
  check_link "$HOME/.config/umbriel/$file" "$REPO_ROOT/dotfiles/umbriel/.config/umbriel/$file"
done
check_link "$HOME/.local/bin/umbriel-universal-clipboard" "$REPO_ROOT/dotfiles/local-bin/.local/bin/umbriel-universal-clipboard"
check_link "$HOME/.config/xdg-desktop-portal/umbriel-portals.conf" "$REPO_ROOT/dotfiles/xdg-desktop-portal/.config/xdg-desktop-portal/umbriel-portals.conf"
[[ -r $HOME/.config/umbriel/local.toml ]] && pass "Umbriel local output config present" || verify_warn "Umbriel local output config missing"

if [[ -x /usr/bin/noctalia-greeter-session ]]; then
  pass "Noctalia Greeter session wrapper available"
else
  fail "Noctalia Greeter session wrapper missing"
fi
if [[ -r /var/lib/noctalia-greeter/greeter.toml ]]; then
  if cmp -s "$REPO_ROOT/profiles/$PROFILE/noctalia-greeter.toml" /var/lib/noctalia-greeter/greeter.toml; then
    pass "Noctalia Greeter profile matches"
  else
    verify_warn "Noctalia Greeter profile differs from tracked profile"
  fi
else
  verify_warn "Noctalia Greeter profile unavailable for inspection"
fi

reject_root
require_silverblue

if pending_deployment_exists; then
  fail "an rpm-ostree deployment is pending; reboot is required"
else
  pass "booted deployment is current"
fi

while IFS= read -r package; do
  if rpm -q --quiet "$package"; then
    pass "host package installed: $package"
  else
    fail "host package missing: $package"
  fi
done < <(read_manifest "$MANIFEST_DIR/host-packages.txt")

if rpm -q --quiet neovim; then
  fail "host Neovim RPM is installed; the profile expects Mise-managed Neovim"
else
  pass "host Neovim is Mise-managed, not RPM-installed"
fi

# Host commands include desktop tools, host-integrated services, and shared
# Mise shims.
for command_name in niri noctalia ghostty wtype gcc make wl-copy nvim rg tree-sitter tailscale ssh podman podman-compose; do
  check_command "$command_name"
done

if podman compose version >/dev/null 2>&1; then
  pass "Podman Compose provider is available"
else
  fail "Podman Compose provider is unavailable"
fi

for package in docker-ce docker-ce-cli docker-buildx-plugin docker-compose-plugin; do
  if rpm -q --quiet "$package"; then
    fail "Docker package remains installed: $package"
  fi
done
if systemctl is-enabled --quiet docker.service 2>/dev/null || systemctl is-active --quiet docker.service 2>/dev/null; then
  fail "Docker system service is enabled or active"
else
  pass "Docker system service is not enabled or active"
fi

MISE_BIN="$HOME/.local/bin/mise"
[[ -x $MISE_BIN ]] || MISE_BIN=mise
if command -v "$MISE_BIN" >/dev/null 2>&1; then
  pass "mise available: $MISE_BIN"
  while IFS= read -r tool; do
    if mise_tool_available "$tool"; then
      pass "mise tool installed and runnable: $tool"
    else
      fail "mise tool missing: $tool"
    fi
  done < <(mise_tools)
  links_ok=true
  for pair in "${MISE_CONFIG_PAIRS[@]}"; do
    [[ $(readlink -f -- "$HOME/.config/mise/${pair%%:*}" 2>/dev/null || true) == "$REPO_ROOT/${pair##*:}" ]] || links_ok=false
  done
  if [[ $links_ok == true ]]; then
    pass "global Mise configs point at repository"
  else
    fail "global Mise links are missing or incorrect"
  fi
  if (cd "$HOME" && "$MISE_BIN" which zoxide >/dev/null 2>&1); then
    pass "Mise tools resolve from home directory"
  else
    fail "Mise tools do not resolve from home directory"
  fi
else
  fail "Mise is unavailable at ~/.local/bin/mise"
fi

if command -v "$MISE_BIN" >/dev/null 2>&1 && "$MISE_BIN" bootstrap dotfiles status --missing >/dev/null 2>&1; then
  pass "Mise dotfiles converge"
else
  fail "Mise dotfiles have missing or conflicting entries"
fi

for helper in fedora-update-check fedora-update; do
  if command -v "$helper" >/dev/null 2>&1; then
    pass "update helper resolves: $helper"
  else
    fail "update helper missing: $helper"
  fi
done

if systemctl --user is-enabled --quiet fedora-update-check.timer 2>/dev/null; then
  pass "update-check timer is enabled"
else
  fail "update-check timer is not enabled"
fi

for pair in \
  "$HOME/.bashrc:dotfiles/bash/.bashrc" \
  "$HOME/.config/niri/config.kdl:dotfiles/niri/.config/niri/config.kdl" \
  "$HOME/.config/niri/local.kdl:profiles/$PROFILE/local.kdl.example" \
  "$HOME/.config/noctalia/config.toml:dotfiles/noctalia/.config/noctalia/config.toml" \
  "$HOME/.config/ghostty/config:dotfiles/ghostty/.config/ghostty/config" \
  "$HOME/.config/tmux/tmux.conf:dotfiles/tmux/.config/tmux/tmux.conf"; do
  target=${pair%%:*}
  source=${pair#*:}
  if [[ $source == profiles/* ]]; then
    [[ -r $target ]] && pass "desktop profile file present: $target" || fail "desktop profile file missing: $target"
  else
    check_link "$target" "$REPO_ROOT/$source"
  fi
done

# Neovim source path and ref are owned by mise.toml [bootstrap.repos].
nvim_repo_config=$(awk '/^\[bootstrap\.repos\]/{flag=1; next} /^\[/{flag=0} flag' "$REPO_ROOT/mise.toml")
nvim_source_root=$(printf '%s\n' "$nvim_repo_config" | grep -oE '"~/[^"]+"' | head -1 | tr -d '"' | sed "s|^~|$HOME|")
nvim_source_ref=$(printf '%s\n' "$nvim_repo_config" | grep -oE 'ref *= *"[^"]+"' | head -1 | cut -d'"' -f2)
if [[ -z $nvim_source_root || -z $nvim_source_ref ]]; then
  fail "Neovim repo manifest is missing from mise.toml [bootstrap.repos]"
else
  if [[ -L $HOME/.config/nvim && $(readlink -f -- "$HOME/.config/nvim") == "$nvim_source_root" ]]; then
    pass "Neovim config link points at the Mise-managed checkout"
  else
    fail "Neovim config link is missing or points at the wrong checkout"
  fi

  if [[ ! -d "$nvim_source_root/.git" ]]; then
    fail "Neovim checkout is missing: $nvim_source_root"
  else
    expected_nvim_ref=$(git -C "$nvim_source_root" rev-parse "origin/$nvim_source_ref^{commit}" 2>/dev/null || git -C "$nvim_source_root" rev-parse FETCH_HEAD 2>/dev/null || true)
    if [[ -n $expected_nvim_ref && $(git -C "$nvim_source_root" rev-parse HEAD 2>/dev/null) == "$expected_nvim_ref" ]]; then
      pass "Neovim config checkout matches $nvim_source_ref"
    elif [[ -n $(git -C "$nvim_source_root" status --porcelain=v1 2>/dev/null) ]]; then
      verify_warn "Neovim checkout has local changes (Mise updates skipped); reconcile and rerun the dotfiles phase"
    else
      verify_warn "Neovim checkout does not match $nvim_source_ref; rerun Mise bootstrap repos update"
    fi
  fi
fi

for unit in "${DESKTOP_SERVICES[@]}"; do
  check_service "$unit"
done

for unit in NetworkManager.service firewalld.service fstrim.timer; do
  if unit_exists "$unit" && systemctl is-active --quiet "$unit"; then
    pass "base service active: $unit"
  else
    verify_warn "base service inactive or absent: $unit"
  fi
done
if systemctl is-active --quiet tuned-ppd.service || systemctl is-active --quiet power-profiles-daemon.service; then
  pass "power-profile backend active"
else
  verify_warn "no power-profile backend active"
fi

if ! command -v firewall-cmd >/dev/null 2>&1 || ! firewall-cmd --state >/dev/null 2>&1; then
  verify_warn "firewalld is unavailable; SSH firewall access was not checked"
elif firewall-cmd --zone "$(firewall-cmd --get-default-zone)" --query-service ssh >/dev/null 2>&1; then
  pass "SSH allowed in the default firewalld zone"
else
  verify_warn "SSH is not allowed in the default firewalld zone"
fi

if command -v flatpak >/dev/null 2>&1; then
  while IFS='|' read -r app source url version checksum; do
    if flatpak info --system "$app" >/dev/null 2>&1; then
      pass "Flatpak installed: $app"
      if [[ $source == bundle ]]; then
        installed_version=$(flatpak info --system --show-version "$app" 2>/dev/null || true)
        if [[ $installed_version == "$version" ]]; then
          pass "Flatpak version matches manifest: $app $version"
        else
          fail "Flatpak version mismatch for $app (expected $version, got ${installed_version:-unknown})"
        fi
      fi
    else
      fail "Flatpak missing: $app"
    fi
  done < <(read_manifest "$MANIFEST_DIR/flatpaks.txt")
  # Extra launch probe for the RDP client only; WARN so a headless/container
  # environment without GPU/dbus does not fail an otherwise healthy install.
  if flatpak info --system com.freerdp.FreeRDP >/dev/null 2>&1 &&
     flatpak run --command=sdl-freerdp com.freerdp.FreeRDP --version >/dev/null 2>&1; then
    pass "FreeRDP Flatpak command launches"
  else
    verify_warn "FreeRDP Flatpak command is unavailable"
  fi
else
  fail "Flatpak command unavailable"
fi

if ! command -v xdg-settings >/dev/null 2>&1; then
  verify_warn "xdg-settings unavailable; default browser was not checked"
elif [[ $(xdg-settings get default-web-browser 2>/dev/null || true) == "$BRAVE_DESKTOP_FILE" ]]; then
  pass "default browser is Brave Origin"
else
  fail "default browser is not Brave Origin (got $(xdg-settings get default-web-browser 2>/dev/null || echo unknown))"
fi

if command -v toolbox >/dev/null 2>&1; then
if toolbox list --containers 2>/dev/null \
  | awk -v name="$TOOLBOX_NAME" '$2 == name { found = 1 } END { exit !found }'; then
    pass "Toolbx container present: $TOOLBOX_NAME"
    if toolbox run --container "$TOOLBOX_NAME" rpm -q --quiet gcc make wl-clipboard; then
      pass "Toolbx native Neovim build/clipboard packages are installed"
    else
      fail "Toolbx native Neovim build/clipboard packages are missing"
    fi
    if toolbox run --container "$TOOLBOX_NAME" rpm -q --quiet neovim; then
      fail "Toolbx Neovim RPM is still installed; use Mise"
    else
      pass "Toolbx Neovim is Mise-managed, not RPM-installed"
    fi
    if toolbox run --container "$TOOLBOX_NAME" "$MISE_BIN" which starship >/dev/null 2>&1; then
      pass "Starship resolves inside Toolbx"
    else
      fail "Starship missing inside Toolbx"
    fi
    if toolbox run --container "$TOOLBOX_NAME" "$MISE_BIN" exec -- starship print-config >/dev/null 2>&1; then
      if toolbox run --container "$TOOLBOX_NAME" "$MISE_BIN" exec -- starship print-config 2>/dev/null | grep -q '^\[container\]'; then
        pass "Starship toolbox marker is configured"
      else
        fail "Starship toolbox marker is missing"
      fi
    else
      verify_warn "Starship config was not checked inside Toolbx"
    fi
    if toolbox run --container "$TOOLBOX_NAME" bash --noprofile -ic 'alias podman' 2>/dev/null \
      | grep -Fq "flatpak-spawn --host podman"; then
      pass "Toolbx Podman alias forwards to the host"
    else
      fail "Toolbx Podman alias is missing"
    fi
    if toolbox run --container "$TOOLBOX_NAME" flatpak-spawn --host podman --version >/dev/null 2>&1; then
      pass "Toolbx can invoke host Podman"
    else
      fail "Toolbx cannot invoke host Podman via flatpak-spawn"
    fi
  else
    fail "Toolbx container missing: $TOOLBOX_NAME"
  fi
else
  fail "Toolbox command unavailable"
fi

if command -v fc-match >/dev/null 2>&1 && [[ $(fc-match --format '%{family}' 'JetBrainsMono Nerd Font' 2>/dev/null) == *'JetBrainsMono Nerd Font'* ]]; then
  pass "JetBrainsMono Nerd Font is available"
else
  fail "JetBrainsMono Nerd Font is unavailable"
fi

if command -v infocmp >/dev/null 2>&1 && infocmp xterm-ghostty >/dev/null 2>&1; then
  pass "terminfo entry resolves: xterm-ghostty"
elif ! command -v infocmp >/dev/null 2>&1; then
  verify_warn "infocmp unavailable; terminfo entry was not checked"
else
  fail "terminfo entry missing: xterm-ghostty"
fi

yazi_flavor=$CONFIG_HOME/yazi/flavors/tokyo-night.yazi/flavor.toml
[[ -r $yazi_flavor ]] && pass "Yazi Tokyo Night flavor is installed" || fail "Yazi Tokyo Night flavor is missing"

niri_config=$CONFIG_HOME/niri/config.kdl
if ! command -v niri >/dev/null 2>&1; then
  verify_warn "niri unavailable; configuration was not validated"
elif niri validate --config "$niri_config" >/dev/null 2>&1; then
  pass "Niri configuration validates"
else
  verify_warn "Niri configuration validation failed (or no graphical session)"
fi
check_output_layout

if command -v umbriel >/dev/null 2>&1; then
  if umbriel config validate >/dev/null 2>&1; then
    pass "Umbriel configuration validates"
  else
    verify_warn "Umbriel configuration validation failed"
  fi
else
  verify_warn "Umbriel unavailable; configuration was not validated"
fi

if ! command -v noctalia >/dev/null 2>&1; then
  verify_warn "noctalia unavailable; configuration was not validated"
elif noctalia config validate >/dev/null 2>&1; then
  pass "Noctalia configuration validates"
else
  verify_warn "Noctalia configuration validation failed"
fi

printf '\nVerification complete: %d failure(s), %d warning(s).\n' "$failures" "$warnings"
((failures == 0))
