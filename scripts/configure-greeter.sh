#!/usr/bin/env bash
# Prepare Noctalia Greeter without enabling or starting a display manager.
set -Eeuo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
# shellcheck source=common.sh
source "$SCRIPT_DIR/common.sh"

usage() {
  printf 'Usage: %s [--profile NAME] [--dry-run]\n' "${0##*/}"
}

while (($#)); do
  case "$1" in
    --dry-run) DRY_RUN=true ;;
    --profile)
      (($# >= 2)) || usage_error "--profile requires a value"
      select_profile "$2"
      shift
      ;;
    -h|--help) usage; exit 0 ;;
    *) usage_error "unknown option: $1" ;;
  esac
  shift
done

reject_root
require_silverblue
require_booted_deployment_current
for command in sudo python3 getent id mktemp; do
  require_command "$command"
done

source_config="$REPO_ROOT/profiles/$PROFILE/noctalia-greeter.toml"
greetd_config=/etc/greetd/config.toml
state_dir=/var/lib/noctalia-greeter
greeter_config="$state_dir/greeter.toml"
wrapper=/usr/bin/noctalia-greeter-session
helper=/usr/bin/noctalia-greeter-apply-appearance

[[ -r $source_config ]] || die "greeter profile missing: $source_config"
[[ -x $wrapper && -x $helper ]] || die "Noctalia Greeter wrapper or setup helper is missing"
[[ -r $greetd_config && ! -L $greetd_config ]] || die "greetd config missing, unreadable, or a symlink: $greetd_config"
python3 -c 'import sys, tomllib; tomllib.load(open(sys.argv[1], "rb"))' "$source_config" ||
  die "invalid greeter profile: $source_config"

greeter_user=$(python3 - "$greetd_config" <<'PY'
import sys
import tomllib

try:
    with open(sys.argv[1], "rb") as stream:
        session = tomllib.load(stream)["default_session"]
    user = session["user"]
    if not isinstance(user, str) or not user:
        raise ValueError("default_session.user must be a nonempty string")
    print(user)
except (OSError, KeyError, ValueError, TypeError) as error:
    sys.exit(f"invalid greetd configuration: {error}")
PY
) || die "could not determine greetd session account"
getent passwd "$greeter_user" >/dev/null || die "greetd session account does not exist: $greeter_user"
greeter_group=$(id -gn "$greeter_user")

temporary_dir=$(mktemp -d)
trap 'rm -rf -- "$temporary_dir"' EXIT
updated_greetd="$temporary_dir/greetd.toml"
python3 - "$greetd_config" "$updated_greetd" "$wrapper" <<'PY'
import pathlib
import re
import sys
import tomllib

source, destination, wrapper = sys.argv[1:]
text = pathlib.Path(source).read_text()
config = tomllib.loads(text)
command = config.get("default_session", {}).get("command")
if command == wrapper:
    pathlib.Path(destination).write_text(text)
    sys.exit(0)
if command != "agreety --cmd /bin/sh":
    sys.exit("greetd command is customized; inspect it before changing it")
sections = list(re.finditer(r"(?m)^\s*\[([^\]]+)\]\s*(?:#.*)?$", text))
matches = [m for m in sections if m.group(1).strip() == "default_session"]
if len(matches) != 1:
    sys.exit("cannot safely locate the default_session section")
start = matches[0].end()
end = next((m.start() for m in sections if m.start() > start), len(text))
section = text[start:end]
section, count = re.subn(
    r'(?m)^(\s*command\s*=\s*)"agreety --cmd /bin/sh"(\s*(?:#.*)?)$',
    lambda match: match.group(1) + '"' + wrapper + '"' + match.group(2),
    section,
)
if count != 1:
    sys.exit("cannot safely update greetd command")
updated = text[:start] + section + text[end:]
tomllib.loads(updated)
pathlib.Path(destination).write_text(updated)
PY

backup_file() {
  local path=$1 backup
  backup="${path}.backup-$(date -u +%Y%m%dT%H%M%SZ)"
  sudo -- test ! -e "$backup" || die "backup already exists: $backup"
  run_root cp -a -- "$path" "$backup"
  info "Backup path: $backup"
}

if sudo -- test -d "$state_dir"; then
  state_owner=$(sudo -- stat -c '%U' "$state_dir")
  [[ $state_owner == "$greeter_user" ]] ||
    die "$state_dir is owned by $state_owner, not $greeter_user; inspect before continuing"
  if ! sudo -- test -e "$greeter_config" && ! sudo -- test -e "$state_dir/sync.toml"; then
    run_root "$helper" --setup-system
  fi
else
  run_root "$helper" --setup-system
fi

greeter_needs_install=true
if sudo -- test -L "$greeter_config"; then
  die "greeter config is a symlink; inspect before changing it: $greeter_config"
elif sudo -- test -f "$greeter_config"; then
  sudo -- cat "$greeter_config" > "$temporary_dir/existing-greeter.toml"
  if cmp --silent "$source_config" "$temporary_dir/existing-greeter.toml"; then
    info "Greeter profile already installed"
    greeter_needs_install=false
  else
    python3 - "$temporary_dir/existing-greeter.toml" <<'PY' ||
import sys
import tomllib

with open(sys.argv[1], "rb") as stream:
    if tomllib.load(stream):
        sys.exit("greeter.toml contains settings; refusing to overwrite it")
PY
      die "existing greeter configuration requires review: $greeter_config"
  fi
fi

if ! cmp --silent "$greetd_config" "$updated_greetd"; then
  backup_file "$greetd_config"
  run_root install -o root -g root -m 0644 "$updated_greetd" "$greetd_config"
  if command -v restorecon >/dev/null 2>&1; then
    run_root restorecon "$greetd_config"
  fi
  info "Prepared greetd session command"
else
  info "greetd session command already configured"
fi

if [[ $greeter_needs_install == true ]]; then
  if sudo -- test -f "$greeter_config"; then
    backup_file "$greeter_config"
  fi
  run_root install -o "$greeter_user" -g "$greeter_group" -m 0644 "$source_config" "$greeter_config"
  if command -v restorecon >/dev/null 2>&1; then
    run_root restorecon "$greeter_config"
  fi
  info "Prepared Noctalia Greeter profile"
fi
info "Display manager enablement and PAM were not changed"
