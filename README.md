# Fedora Atomic Desktop

A local Ansible deployment for a fresh **Fedora Silverblue 45** desktop. It
configures Umbriel and Noctalia while retaining GNOME, GDM and Niri as
alternatives. The deployment is additive: it does not remove undeclared
packages, Flatpaks, containers, credentials or user data.

## Starting point

Install Fedora Silverblue 45 from the official ISO, create a normal user with
sudo access, boot into the installed system, and connect to the internet. Run
the deployment **on the host**, not inside Toolbx. The project targets x86_64:
the pinned Spotifast bundle is architecture-specific. Review the manifests,
profiles, scripts and playbooks before applying them.

Silverblue already provides GNOME, GDM, Firefox, Nautilus, Podman, Toolbx,
Flatpak, Git, firewalld and other base services. The deployment checks the
installed RPMs and layers only missing requirements. Base contents can change
between Fedora composes. It does not remove Distrobox if already present, but
does not require it; development uses Toolbx.

## Desired state

- Umbriel, Luciole, Noctalia and the Noctalia Greeter, with Niri also available.
  The greeter is **prepared but not enabled automatically**.
- Brave Origin as the default browser, Ghostty, FreeRDP and Spotifast.
- Doom Emacs in `~/.config/emacs` with the personal config from
  `doom_emacs_dotfiles` linked to `~/.doom.d`; run `doom sync --env` once from
  a host terminal after deploying.
- Rootless Podman and `podman-compose`, SSH and Tailscale, and a `dev` Toolbx.
- User-local rolling Mise tools, Neovim configuration, shell and desktop
  dotfiles, a user update-check timer, and a JetBrainsMono Nerd Font.
- Desktop-specific Niri and Umbriel output examples copied only when the
  corresponding local configuration does not exist.

RPM and Toolbx requirements, repositories, and the pinned Spotifast bundle
are declared in `manifests/ansible-desktop.yaml`. Mise tools and dotfile
mappings are in `mise.toml`.
The optional Webi envman loader is linked from the repository; its `PATH.env`,
`ENV.env`, `alias.env` and `function.sh` files stay local and are created empty
by the loader if missing. An existing conflicting loader must be reviewed
before applying dotfiles.
FreeRDP comes from Flathub; Spotifast is a publisher bundle pinned by URL,
version and SHA-256. Normal Flatpak updates do not update that bundle: review
the publisher release and update all three manifest fields together.

Third-party RPM sources are declared in the Ansible manifest.
Brave, Tailscale, Ghostty COPR and Terra keys are fingerprint-checked; Terra is
restricted to desktop packages. Repo conflicts are not silently overwritten.
Review signing-key fingerprints independently before changing them. Flathub
uses its supplied `.flatpakrepo` key and TLS. Mise's installer is TLS-trusted
and rolling rather than checksum-pinned.

## Install

Run as the desktop user from this checkout, in a host terminal with a working
user systemd session. Do not run Ansible as root: Ansible uses privilege
escalation for system operations and user files must belong to your account.
Ensure this checkout remains at a stable path, because managed dotfiles link to
files in it.

```bash
bash scripts/bootstrap-mise.sh
mise run deploy-pre
```

The pre-deployment playbook verifies repositories and stages missing host RPMs
in one transaction. If it stages a deployment it stops with a reboot message
and a nonzero Ansible result. **Reboot manually**, then continue. If no
deployment was staged, continue without rebooting.

```bash
mise run deploy-post
```

Existing regular shell files are backed up under
`~/.local/state/fedora-desktop/backups/`; existing Umbriel portal configuration
is protected. A symlink to an identical portal file in another checkout is
relinked to this project; different configurations require manual review.
Other dotfile conflicts must be
resolved manually. The Mise bootstrap installs rolling tools. The deployment does not
automatically authenticate Tailscale or GitHub:

```bash
sudo tailscale up --ssh
gh auth login
```

The pre- and post-deployment playbooks refuse to proceed when an rpm-ostree
deployment is pending. Post-deployment also checks that the host RPM
requirements are installed, so it cannot silently proceed before reboot.
Rerun the appropriate playbook after fixing any error. Mise repository updates
can make changes when upstream has advanced; Yazi packages are reinstalled
when their manifest changes or the managed flavor is missing. `--check` is a
partial preview: operations depending on downloaded
artifacts, newly staged RPMs or user-session commands may be skipped.

From the project directory, the equivalent check-mode shortcuts are
`mise run check-pre` and `mise run check-post`. All four tasks use the
Mise-managed Ansible tool and can prompt for the become password. The bootstrap
links this project's Mise configuration globally, making Ansible available
outside the checkout too. Run the tasks from the project root on the host,
not inside Toolbx.
If the shared Mise installation was created with a different system Python
inside Toolbx, reinstall Ansible on the host with
`mise install --force ansible@latest`.

## Display manager and recovery

After the deployment and reboot, verify the greeter preparation output. To
switch the next boot manually:

```bash
sudo systemctl disable gdm.service
sudo systemctl enable greetd.service
sudo reboot
```

If enabling greetd fails, re-enable GDM before rebooting. To recover from a TTY:

```bash
sudo systemctl disable greetd.service
sudo systemctl enable gdm.service
sudo reboot
```

In Noctalia, use the authenticated greeter appearance sync after logging in
to copy the palette and wallpaper. The profile in
`profiles/desktop/noctalia-greeter.toml` targets the Acer display. Select
Umbriel at login; check outputs with `umbriel outputs`. Niri's local output
configuration can be checked with `niri msg outputs`. Machine-local settings
are not overwritten on subsequent runs.

On SELinux-enabled systems the playbook labels the greeter state directory
`xdm_var_lib_t`, allowing the greeter to save the last selected session in
`sync.toml`. The project does not set a fixed default session.

`rpm-ostree rollback` followed by a reboot can restore a previous OS deployment,
but does **not** undo changes under `/etc`, Flatpaks, Toolbx or home-directory
links. Review backups and restore those separately.

## Network and security

The deployment enables `sshd` and `tailscaled`, and allows SSH in firewalld's
default zone. **This permits LAN SSH from networks assigned to that zone**;
review the zone and SSH authentication policy before applying on untrusted
networks. Firewall or service changes can interrupt remote sessions.
Tailscale authentication and tailnet policy remain manual. No private keys or
credentials belong in this repository; `profiles/desktop/profile.env` is
ignored and may contain only the optional RDP host and username.

Rootless Podman is daemonless. The interactive `podman` alias inside `dev`
forwards to host Podman; the deployment does not migrate container images,
volumes or Docker state.

## Updates and verification

`fedora-update` stages an OS update and updates system Flatpaks. Reboot to
activate the OS update. The enabled user timer performs notification-only
checks. Mise tools (`mise upgrade`), Toolbx packages, firmware, and Spotifast's
bundle remain separate update responsibilities.

Test the desktop, display layouts, network access, Toolbox and application
logins manually.
The Umbriel Secret portal is configured but its operation with Spotifast
should be verified by signing in and restarting the application. Optional
printer, packet capture and RDP instructions are in `other_tools/`.

For installation commands see [SETUP.md](SETUP.md); for monitor and local
profile details see [profiles/desktop/README.md](profiles/desktop/README.md).
