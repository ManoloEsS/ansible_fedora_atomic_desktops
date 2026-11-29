# Atomic Desktop

## Noctalia Greeter and recovery

The installer prepares greetd and the Acer-only Noctalia Greeter configuration;
it does not change the enabled display manager or reboot. GDM remains installed.
After the required package-layering reboot and installer rerun, inspect the
preparation phase output before switching. From a TTY or terminal, switch the
next boot manually:

```bash
sudo systemctl disable gdm.service
sudo systemctl enable greetd.service
sudo reboot
```

If enabling greetd fails, re-enable GDM before rebooting. To recover from a
TTY, run:

```bash
sudo systemctl disable greetd.service
sudo systemctl enable gdm.service
sudo reboot
```

In Noctalia, use the authenticated greeter appearance sync after logging in to
copy the palette and wallpaper. Its generated sync state and Umbriel/Luciole
theme files are not tracked. The greeter uses its system-font fallback; the
JetBrainsMono Nerd Font installer is user-local.

Automated Fedora Silverblue (44 or newer) setup for the desktop currently
described by
`deomarchyfy_fedora`. Host layers and application manifests are declarative;
user-local Mise tools intentionally track the latest releases when the
installer is rerun. This project recreates desktop functionality on a fresh
system; it does not migrate credentials, application state, containers, or
machine identities.

## Scope

The desktop profile defines the desired setup for a new system:

- Niri remains available with its separately configured output layout.
- Umbriel with the Acer landscape and MSI portrait layout, customized bindings,
  Noctalia and Luciole; Niri and Nautilus remain available.
- Noctalia bar, launcher, notifications, lock screen, power controls, and
  desktop-specific output widgets.
- Ghostty, Brave Origin, FreeRDP, Spotifast, and the existing shell workflow.
  Brave Origin is the host RPM and default browser; FreeRDP is a system
  Flatpak. Firefox remains available from the Silverblue base image. Spotifast
  is a system Flatpak from its publisher's release bundle.
- Rootless Podman with Compose, OpenSSH server, Tailscale, firewalld,
  tuned-ppd, and fstrim.
- Mise-managed CLI tools, Yazi, Herdr, tmux, and the Toolbx development
  container.

Laptop-only touchpad toggling, keyd remapping, and WiFi powersave policy are
not part of this profile.

## Layer Model

```text
Silverblue base image (assumed)
  GNOME/GDM, Firefox, git, openssh client, toolbox, podman, flatpak, fontconfig,
  portals, PipeWire, NetworkManager, Nautilus, polkit, firewalld.

Host packages and services
  rpm-ostree layers: niri, noctalia, ghostty, wtype, brave-origin, gcc, make,
  tailscale, and podman-compose. Podman is provided by the Silverblue base. OpenSSH server
  and wl-clipboard are in the base and are ensured but not layered.

User-local Mise
  latest Herdr, Yazi, tmux, fzf, bat, eza, zoxide, gh, jj, OpenCode, Neovim,
  ripgrep, Tree-sitter CLI, Starship, Node (npm for Mason), lazygit,
  prettierd, fd, Go, lazydocker, and podman-tui. Node exists globally so Mason can install its
  npm-based packages; lazygit backs `<leader>gg`, prettierd backs conform
  for JS/TS, and fd backs Snacks explorer and Telescope. Go is global; other
  project language runtimes (such as Rust and Python versions) stay per-project.
  Dotfiles are applied through
  Mise native dotfiles. Neovim's configuration is kept in the independent kickstart.nvim
  repository and
  follows its `master` branch.

Toolbx
  dev with the minimal native packages from
  manifests/toolbox-packages.txt (gcc, make, wl-clipboard, mpg123; git and
  openssh-clients are already in the fedora-toolbox base image). In interactive
  `dev` shells, the `podman` alias forwards to the host with
  `flatpak-spawn --host podman`; host rootless Podman and its Compose provider
  manage containers. The same rolling Mise CLI tools are available inside the
  container. Starship is global (host and Toolbx) and shows a `⬢ [dev]` marker
  inside containers via its `container` module.

Flatpak
  FreeRDP from Flathub and Spotifast from its publisher's release bundle.
  Both are installed system-wide and declared in `manifests/flatpaks.txt`.
```

The host remains small enough for rpm-ostree rollback. Runtime state is kept
outside the repository and is intentionally empty on a fresh installation.

Neovim is installed once through Mise and is available on both the host and in
Toolbx. Its configuration repository is cloned to
`~/.local/share/fedora-desktop/sources/nvim` through `[bootstrap.repos]` in
`mise.toml`; `[dotfiles]` links that checkout to `~/.config/nvim`. The dotfiles
phase runs `mise bootstrap repos apply/update --skip-dirty` before applying
links. Dirty checkouts are preserved and skipped; commit or otherwise reconcile
local changes, then rerun the dotfiles phase to fetch the current `master` tip.
## Repositories

Only repositories needed by the declared host layers are configured:

- Fedora and Fedora Updates from the Silverblue base.
- Brave's official RPM repository (its signing key fingerprint is pinned in
  `manifests/vendor-repositories.conf`).
- Ghostty COPR `scottames/ghostty`.
- Tailscale's official Fedora repository.
- Terra, restricted to Umbriel, its portal, Luciole and Noctalia Greeter.
  Fedora 44 and 45 signing keys are pinned; another release needs a reviewed key.

COPR and vendor signing keys are fingerprint-checked before repository files
are installed. Recheck upstream fingerprints before changing the manifests.
All vendor and COPR repositories (including Tailscale) are declared
data-driven in `manifests/vendor-repositories.conf` and
`manifests/external-repositories.conf`. Flathub relies on its embedded
`.flatpakrepo` signature over TLS instead of a pinned fingerprint.

## Assumptions

- Fedora Silverblue `>= 44`, booted via ostree, with `sudo` available.
- GNU bash and coreutils on the host and in Toolbx.
- `XDG_CONFIG_HOME` is honored when set, otherwise `~/.config`.
- Mise tools track rolling `latest` and carry no lockfile by design; run
  `mise upgrade` manually between installer runs if desired. The Mise
  installer itself is TLS-trusted (`https://mise.run`), while repository keys
  and fonts stay fingerprint/SHA-pinned.
- The Neovim checkout follows its `master` tip when Mise updates a clean repo;
  dirty local edits are preserved and skipped.
- The verifier treats machine-specific state (monitor layout, Niri/Noctalia
  validators, firewall SSH, FreeRDP launch probe) as warnings, not failures,
  so headless runs and firmware refresh-rate changes do not fail verification.

## Installation

Review the scripts, manifests, and desktop profile first:

```sh
bash install.sh --dry-run --profile desktop --replace-dotfiles
bash install.sh --profile desktop --replace-dotfiles
```

On a fresh Fedora account, use `--replace-dotfiles` because Fedora creates
standard shell dotfiles such as `.bashrc` and `.bash_profile`. Conflicting
managed files and conflicting Neovim config paths are backed up under
`~/.local/state/fedora-desktop/backups/` before replacement.

The first pass performs preflight and installs the declared host packages. If
rpm-ostree creates a new deployment,
the command exits with status `10`; reboot manually and run the same command
again. The second pass installs the latest configured
Mise CLI tools, updates clean Mise bootstrap repos, applies dotfiles, installs Flatpaks,
creates Toolbx, and verifies the result.

The tracked Umbriel configuration uses modular includes and starts Noctalia.
The first dotfiles run copies
`profiles/desktop/umbriel-local.toml.example` to a machine-local
`~/.config/umbriel/local.toml` without replacing an existing file. Confirm the
display names and modes using `umbriel outputs` in the Umbriel session.
Select Umbriel at login; Niri remains available. Launch Luciole from the
launcher or with `luciole`; Nautilus remains installed. Umbriel's portal may
use Luciole for file chooser dialogs when available.

This repository describes a fresh desktop setup. Install phases add missing
declared packages and applications; they do not uninstall software or migrate
packages, application data, containers, or machine state that is not listed.

The installer enables `sshd` and `tailscaled`, but does not authenticate or
populate them. Podman is rootless and does not need a system daemon. Authenticate
a fresh machine manually (remote development uses Tailscale SSH, so include
`--ssh` and grant access in the tailnet policy):

```sh
sudo tailscale up --ssh
gh auth login
```

The system-configuration phase also permanently allows SSH in firewalld's
default zone. This intentionally supports LAN SSH as well as Tailscale SSH;
hosts on networks assigned to that zone can reach the SSH service.

Podman starts with no migrated containers, images, or volumes. No Docker daemon,
Docker group, socket forwarding, or Docker repository is configured. The
interactive `podman` alias in `dev` invokes the host's Podman as the same user;
projects in the shared home directory are accessible to both environments.
`podman compose` uses the host-installed `podman-compose` provider. Dockerfiles
and common Compose projects generally work, but validate projects that depend on
Docker-specific or advanced BuildKit features.

Spotifast is pinned by version and SHA-256 in `manifests/flatpaks.txt`. To
upgrade it, select a publisher release, verify its published checksum, update
the URL, version, and checksum together, then rerun
`bash scripts/install-flatpak.sh --profile desktop`. The installer downloads
and verifies the bundle only when the installed version differs from the
manifest. Because Spotifast is distributed as a bundle and Flathub support is
planned, it is not updated by the regular `flatpak update` command. The laptop
has no profile in this repository and is intentionally unaffected by these
desktop requirements.

Spotifast 0.17.3 requires signing in again after upgrading. Its Flatpak needs
a working Secret portal to retain that login across restarts. From the
graphical session, inspect availability with:

```sh
busctl --user introspect org.freedesktop.portal.Desktop /org/freedesktop/portal/desktop org.freedesktop.portal.Secret
```

An exposed interface alone does not prove the backend works; test by signing
in and restarting Spotifast. Secret portal availability has not been verified
for this Umbriel setup.

For routine updates, `fedora-update` stages an rpm-ostree upgrade and updates
system Flatpaks; reboot to apply the OS deployment. Run `mise upgrade` separately
for rolling Mise tools. These commands do not update the pinned Spotifast bundle:
review its release and update the manifest as described above. Installing
missing packages during a setup run is not the same as upgrading existing ones.

## Dotfiles and Profile

Dotfiles are managed by the Mise configuration in `mise.toml`; GNU Stow is not
used. Inspect convergence before applying changes:

```sh
mise bootstrap dotfiles status
mise bootstrap dotfiles diff
mise bootstrap dotfiles apply --dry-run
```

Global Mise tools are intentionally rolling. Go is installed globally; other
language runtimes are project-managed. A project can pin its own Go version or
declare a runtime such as Python:

```sh
cd /path/to/project
mise use python@3.13
mise use go@1.24
```

Projects that need reproducible tool resolution can maintain their own
`mise.lock` and use `mise install --locked`; that policy is independent of
this desktop bootstrap.

The desktop output rules are installed from
`profiles/desktop/local.kdl.example`. They are tracked because this repository
describes one known desktop. Confirm the result with:

```sh
niri msg outputs
```

`profiles/desktop/profile.env` is ignored and may contain an optional RDP host
and username. It must never contain passwords, tokens, or private keys.
See [other_tools/dockur-rdp.md](other_tools/dockur-rdp.md) for the Dockur VM's
RDP endpoint and `win-rdp` usage.

## Optional Hardware Setup

Printer configuration is machine-specific and is not part of the automated
install. For optional host-side CUPS setup on Fedora Silverblue, see
[other_tools/printer-setup.md](other_tools/printer-setup.md).

## Optional Software Setup

For host-side Wireshark/TShark packet capture and the Toolbx capture limitation,
see
[other_tools/wireshark-capture.md](other_tools/wireshark-capture.md).

## Updates

This setup uses explicit, notify-only update commands rather than GNOME
Software. The GNOME Software application may still be present in the base image.
Two streams are covered; everything else stays manual:

- OS deployment (`rpm-ostree`, base plus host layers).
- System Flatpaks.

A daily user timer (`fedora-update-check.timer`) runs
`fedora-update-check`, which performs read-only checks and sends one
Noctalia notification when the pending set changes (a state file prevents
repeat nags). Nothing is staged or applied automatically; reboot timing
stays yours, which matters on a machine with persistent toolbox and Herdr
sessions.

Act on a notification with `Super+Alt+U` or by running `fedora-update` in
a terminal: it stages the OS deployment (takes effect on reboot) and
updates system Flatpaks immediately. Deliberately out of scope: Mise tools
(`mise upgrade` when you choose), the toolbox userland (`dnf upgrade`
inside `dev`), firmware (`fwupdmgr`), and Neovim/Mason packages.

## Remote Development over Tailscale SSH

SSH sessions land on the host and authenticate through Tailscale identity,
so no SSH keys are needed on clients. Tailscale SSH sessions skip
`pam_systemd`, leaving `XDG_RUNTIME_DIR` unset; without it rootless
Podman/Toolbox fails with `failed to initialize container`. The managed
`.bashrc` repairs this automatically (before the non-interactive early
return), so `toolbox enter dev` and `toolbox run --container dev …` work
from any Tailscale SSH shell.

Herdr follows "run where the work lives, attach from wherever you are":

- The persistent **default** Herdr session runs **inside the `dev`
  toolbox** — every pane is a toolbox environment by default. Its sockets
  live in `~/.config/herdr/`, which `$HOME`-sharing makes attachable from
  the host side, so SSH in and run `herdr` to pick up dev panes. This path
  never invokes the Podman client and is unaffected by the session-env
  issue above.
- Host administration (`rpm-ostree`, system services) uses a separate
  **named** session on the host: `herdr session attach admin`. Named
  sessions have independent panes, sockets, and runtime state, so the two
  servers never collide over the shared socket directory.

After a reboot the toolbox container is not running, so neither is its
Herdr server. Revive it manually (no autostart unit by design):

```sh
toolbox enter dev
herdr
```

Rerunning `herdr` restores the saved session layout (workspaces, tabs,
panes), not the running processes; relaunch agents afterwards. Detach any
client with the configured prefix + `q`; panes keep running.

## Fresh-System Boundary

This project does not restore or copy:

- SSH or GPG keys, GitHub credentials, browser profiles, or Tailscale state.
- SSH host keys or old `/etc` configuration.
- Podman containers, images, volumes, or `~/.local/share/containers`.
- Flatpak application data or old home-directory state.

The clean install creates new identities and fresh application state. User data
and credentials must be restored or authenticated separately if desired.

## Verification and Recovery

The final phase runs the read-only verifier:

```sh
bash scripts/verify.sh --profile desktop
rpm-ostree status
systemctl status sshd tailscaled
podman info
podman compose version
niri msg outputs
nvim --version
```

Verification checks the Silverblue deployment, host layers, rolling Mise tools
and links, Niri and Noctalia configuration, exact monitor modes, Podman and its
Compose provider, SSH/Tailscale services, firewalld SSH access, Flatpaks,
Toolbx's host-Podman alias, fonts, and Ghostty terminfo.

If a deployment fails, select the previous boot entry or run:

```sh
sudo rpm-ostree rollback
sudo reboot
```

Rollback reverts `/usr`; service state and home configuration are managed
separately by the installer and are not credential backups.
