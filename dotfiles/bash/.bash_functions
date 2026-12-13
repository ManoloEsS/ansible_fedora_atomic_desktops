# Select a file with fzf and preview it with bat.
ff() {
  fzf --preview 'bat --style=numbers --color=always {}' "$@"
}

eff() {
  local file
  file="$(ff "$@")" || return
  [[ -n "${file}" ]] || return
  "${EDITOR}" "${file}"
}

open() (
  xdg-open "$@" >/dev/null 2>&1 &
)

n() {
  if (( $# == 0 )); then
    command nvim .
  else
    command nvim "$@"
  fi
}

# Open files or folders in the running Emacs window; with no arguments, the
# current folder. Returns at once, and starts Emacs in the background if it is
# not running. `e +42 file` opens at line 42. Emacs is on the host only, so in
# a toolbox (e.g. herdev) the host runs emacsclient, in the same folder.
e() {
  local client=(emacsclient)
  if [[ -e /run/.containerenv ]]; then
    client=(flatpak-spawn --host --directory="${PWD}" emacsclient)
  fi
  "${client[@]}" --no-wait --reuse-frame --alternate-editor='' "${@:-.}"
}

herdev() {
  toolbox run --container dev herdr
}

adm() {
  herdr session attach admin
}

packettracer() {
    distrobox enter ubuntu -- packettracer "$@"
}


# mise upgrade, then refresh Doom Emacs' env snapshot so Emacs sees new tool
# paths (e.g. GOROOT after a Go upgrade). The snapshot must come from a host
# shell, so inside a container only the upgrade runs. Restart Emacs after.
mise-up() {
  mise upgrade "$@" || return
  if [[ -e /run/.containerenv ]]; then
    printf 'mise-up: in a container; run `doom sync --env` from a host shell\n' >&2
    return
  fi
  local doom="${HOME}/.config/emacs/bin/doom"
  # Emacs loads ~/.emacs.d first when it exists, so refresh that install.
  [[ -x "${HOME}/.emacs.d/bin/doom" ]] && doom="${HOME}/.emacs.d/bin/doom"
  "${doom}" sync --env
}
