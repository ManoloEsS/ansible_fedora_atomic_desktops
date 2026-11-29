#!/usr/bin/env bash
set -Eeuo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
# shellcheck source=common.sh
source "$SCRIPT_DIR/common.sh"

PACKAGE_MANIFEST="$MANIFEST_DIR/host-packages.txt"
REPOSITORY_MANIFEST="$MANIFEST_DIR/external-repositories.conf"
VENDOR_REPOSITORY_MANIFEST="$MANIFEST_DIR/vendor-repositories.conf"

usage() {
  printf 'Usage: %s [--profile NAME] [--dry-run]\n' "${0##*/}"
}

copr_repo_url() {
  local owner=$1 project=$2 arch=$3 version=$4
  printf 'https://download.copr.fedorainfracloud.org/results/%s/%s/fedora-%s-%s/' "$owner" "$project" "$version" "$arch"
}

CURL_FLAGS=(--fail --silent --show-error --location)

check_key_fingerprint() {
  local key_file=$1 expected=$2 label=$3 actual
  actual=$(gpg --show-keys --with-colons "$key_file" 2>/dev/null | awk -F: '/^fpr:/ {print $10; exit}')
  if [[ -z ${actual:-} ]]; then
    die "$label: could not read a fingerprint from the downloaded key"
  fi
  if [[ ${actual^^} != "${expected^^}" ]]; then
    die "$label: fingerprint mismatch (got $actual, expected $expected); refusing to trust"
  fi
  info "$label: fingerprint verified ($actual)"
}

provision_copr_repo() {
  local package=$1 owner=$2 project=$3 arch=$4 expected_fpr=$5 version=$6
  local repo_id base_url gpg_key destination temporary key_tmp legacy
  repo_id="copr-${owner//[^[:alnum:]]/-}-${project//[^[:alnum:]]/-}"
  base_url=$(copr_repo_url "$owner" "$project" "$arch" "$version")
  gpg_key="https://download.copr.fedorainfracloud.org/results/$owner/$project/pubkey.gpg"
  destination="/etc/yum.repos.d/${repo_id}.repo"

  if ! curl "${CURL_FLAGS[@]}" --output /dev/null "${base_url}repodata/repomd.xml"; then
    die "COPR $owner/$project has no Fedora $version/$arch metadata at ${base_url}; verify the COPR build or update $REPOSITORY_MANIFEST"
  fi
  info "COPR metadata reachable: ${base_url}"

  key_tmp=$(mktemp)
  trap 'rm -f -- "${key_tmp:-}"' RETURN
  curl "${CURL_FLAGS[@]}" "$gpg_key" --output "$key_tmp"
  check_key_fingerprint "$key_tmp" "$expected_fpr" "COPR $owner/$project"
  rm -f -- "$key_tmp"
  trap - RETURN

  temporary=$(mktemp)
  legacy=$(mktemp)
  trap 'rm -f -- "${temporary:-}" "${legacy:-}"' RETURN
  printf '[%s]\nname=COPR %s/%s\nbaseurl=%s\nenabled=1\ngpgcheck=1\ngpgkey=%s\nincludepkgs=%s\nskip_if_unavailable=0\n' \
    "$repo_id" "$owner" "$project" "$base_url" "$gpg_key" "$package" > "$temporary"
  if [[ $version == 45 ]]; then
    printf '[%s]\nname=COPR %s/%s\nbaseurl=%s\nenabled=1\ngpgcheck=1\ngpgkey=%s\nincludepkgs=%s\nskip_if_unavailable=0\n' \
      "$repo_id" "$owner" "$project" "$(copr_repo_url "$owner" "$project" "$arch" 44)" "$gpg_key" "$package" > "$legacy"
  fi
  install_repo_file "$temporary" "$destination" "$owner/$project" "$legacy"
  rm -f -- "$temporary" "$legacy"
  trap - RETURN
}

install_repo_file() {
  local temporary=$1 destination=$2 label=$3 backup legacy matched=false
  shift 3
  if [[ -r $destination ]] && cmp --silent "$temporary" "$destination"; then
    info "Repository already configured: $label"
  elif [[ -e $destination || -L $destination ]]; then
    if [[ -f $destination && ! -L $destination ]]; then
      for legacy in "$@"; do
        if [[ -s $legacy ]] && cmp --silent "$legacy" "$destination"; then
          matched=true
          break
        fi
      done
    fi
    if [[ $matched == true ]]; then
      backup="${destination}.backup-$(date -u +%Y%m%dT%H%M%SZ)"
      [[ ! -e $backup && ! -L $backup ]] || die "backup already exists: $backup"
      run_root cp -a -- "$destination" "$backup"
      run_root install -o root -g root -m 0644 "$temporary" "$destination"
      if is_dry_run; then
        info "Would migrate known repository definition: $label (backup: $backup)"
      else
        info "Migrated known repository definition: $label (backup: $backup)"
      fi
    else
      die "$destination differs from the expected $label definition; inspect it before continuing"
    fi
  else
    run_root install -o root -g root -m 0644 "$temporary" "$destination"
    info "Configured repository: $label"
  fi
}

retire_duplicate_repo() {
  local destination=$1 expected=$2 backup
  [[ -e $destination || -L $destination ]] || return 0
  if [[ ! -f $destination || -L $destination ]] || ! cmp --silent "$expected" "$destination"; then
    warn "$destination differs from the known duplicate; leaving it unchanged"
    return 0
  fi
  backup="${destination}.backup-$(date -u +%Y%m%dT%H%M%SZ)"
  [[ ! -e $backup && ! -L $backup ]] || die "backup already exists: $backup"
  run_root mv -- "$destination" "$backup"
  if is_dry_run; then
    info "Would retire duplicate repository (backup: $backup)"
  else
    info "Retired duplicate repository (backup: $backup)"
  fi
}

download_repo_file() {
  local repo_url=$1 package=$2 temporary=$3
  curl "${CURL_FLAGS[@]}" "$repo_url" --output "$temporary"
  grep -q 'gpgkey' "$temporary" || die "downloaded repository for $package lacks gpgkey; refusing to use it"
}

download_and_verify_key() {
  local key_url=$1 expected_fpr=$2 label=$3 key_tmp
  key_tmp=$(mktemp)
  trap 'rm -f -- "${key_tmp:-}"' RETURN
  curl "${CURL_FLAGS[@]}" "$key_url" --output "$key_tmp"
  check_key_fingerprint "$key_tmp" "$expected_fpr" "$label"
  rm -f -- "$key_tmp"
  trap - RETURN
}

provision_vendor_repo() {
  local package=$1 repo_url=$2 key_url=$3 expected_fpr=$4 destination=$5
  local temporary

  download_and_verify_key "$key_url" "$expected_fpr" "Vendor $package"

  if is_dry_run; then
    info "Would install vendor repository file for $package to $destination"
    return
  fi

  temporary=$(mktemp)
  trap 'rm -f -- "${temporary:-}"' RETURN
  download_repo_file "$repo_url" "$package" "$temporary"
  install_repo_file "$temporary" "$destination" "vendor $package"
  rm -f -- "$temporary"
  trap - RETURN
}

while (($#)); do
  case $1 in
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
if pending_deployment_exists; then
  info "An rpm-ostree deployment is already pending. Reboot before continuing."
  exit 10
fi
require_command rpm
require_command sudo
require_command curl
require_command gpg

mapfile -t requested_packages < <(read_manifest "$PACKAGE_MANIFEST")
missing_packages=()
for package in "${requested_packages[@]}"; do
  rpm -q --quiet "$package" || missing_packages+=("$package")
done

# Only provision repositories needed by the missing packages.
needs_package() {
  local wanted=$1 candidate
  for candidate in "${missing_packages[@]}"; do
    [[ $candidate == "$wanted" ]] && return 0
  done
  return 1
}

while IFS='|' read -r package repo_url key_url fingerprint destination; do
  [[ -n ${package:-} ]] || continue
  [[ -n ${fingerprint:-} ]] || die "missing GPG fingerprint for $package in $VENDOR_REPOSITORY_MANIFEST"
  if needs_package "$package"; then
    provision_vendor_repo "$package" "$repo_url" "$key_url" "$fingerprint" "$destination"
  fi
done < <(read_manifest "$VENDOR_REPOSITORY_MANIFEST")

arch=$(rpm --eval '%{_arch}')
fedora_ver=$(fedora_version)
{
  # Terra signs each Fedora release with a different key. Verify a new release
  # fingerprint before extending this case.
  case "$fedora_ver" in
    44) terra_fingerprint=AE09157A4DE88B497EA1D5D300CDAB43DE226D6F ;;
    45) terra_fingerprint=C2AC02124AF114F086592E3C8DDE7D14C1C23D8C ;;
    *) die "Terra signing key for Fedora $fedora_ver is not pinned; review it before continuing" ;;
  esac
  terra_url="https://repos.fyralabs.com/terra${fedora_ver}"
  curl "${CURL_FLAGS[@]}" --output /dev/null "$terra_url/repodata/repomd.xml" ||
    die "Terra Fedora $fedora_ver metadata is unavailable"
  download_and_verify_key "$terra_url/key.asc" "$terra_fingerprint" "Terra Fedora $fedora_ver"
  temporary=$(mktemp)
  legacy=$(mktemp)
  legacy_current=$(mktemp)
  printf '[atomic-desktop-terra]\nname=Terra Fedora %s (desktop packages)\nbaseurl=%s\nenabled=1\ngpgcheck=1\ngpgkey=%s/key.asc\nincludepkgs=umbriel-nightly luciole-nightly xdg-desktop-portal-umbriel-nightly noctalia-greeter\nskip_if_unavailable=0\n' \
    "$fedora_ver" "$terra_url" "$terra_url" > "$temporary"
  printf '[atomic-desktop-terra]\nname=Terra Fedora %s (desktop packages)\nbaseurl=%s\nenabled=1\ngpgcheck=1\ngpgkey=%s/key.asc\nincludepkgs=umbriel-nightly luciole-nightly xdg-desktop-portal-umbriel-nightly\nskip_if_unavailable=0\n' \
    "$fedora_ver" "$terra_url" "$terra_url" > "$legacy_current"
  if [[ $fedora_ver == 45 ]]; then
    printf '[atomic-desktop-terra]\nname=Terra Fedora 44 (desktop packages)\nbaseurl=https://repos.fyralabs.com/terra44\nenabled=1\ngpgcheck=1\ngpgkey=https://repos.fyralabs.com/terra44/key.asc\nincludepkgs=umbriel-nightly luciole-nightly xdg-desktop-portal-umbriel-nightly\nskip_if_unavailable=0\n' > "$legacy"
  fi
  install_repo_file "$temporary" /etc/yum.repos.d/atomic-desktop-terra.repo "Terra Fedora $fedora_ver" "$legacy" "$legacy_current"
  if [[ $fedora_ver == 45 ]]; then
    printf '[noctalia-terra45]\nname=Terra Fedora 45 (Noctalia Greeter)\nbaseurl=https://repos.fyralabs.com/terra45\nenabled=1\ngpgcheck=1\ngpgkey=https://repos.fyralabs.com/terra45/key.asc\nincludepkgs=noctalia-greeter\nskip_if_unavailable=0\n' > "$legacy"
    retire_duplicate_repo /etc/yum.repos.d/noctalia-terra45.repo "$legacy"
  fi
  rm -f -- "$temporary" "$legacy" "$legacy_current"
}
while IFS='|' read -r package owner project fingerprint; do
  [[ -n ${package:-} ]] || continue
  [[ -n ${fingerprint:-} ]] || die "missing GPG fingerprint for $package in $REPOSITORY_MANIFEST"
  if needs_package "$package" || [[ $package == ghostty ]]; then
    provision_copr_repo "$package" "$owner" "$project" "$arch" "$fingerprint" "$fedora_ver"
  fi
done < <(read_manifest "$REPOSITORY_MANIFEST")

if ((${#missing_packages[@]} == 0)); then
  info "All requested host packages are installed; no deployment change needed"
  exit 0
fi

info "Layering missing packages: ${missing_packages[*]}"
run_root rpm-ostree install "${missing_packages[@]}"

if is_dry_run; then
  info "Dry run complete; a real package installation would require a reboot before continuing"
  exit 0
else
  info "A new deployment has been created. Reboot now, then run configure-system.sh."
fi
exit 10
