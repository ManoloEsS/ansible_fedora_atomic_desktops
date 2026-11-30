# Install the desktop

Start from a fresh Fedora Silverblue 45 x86_64 installation, with a normal
sudo-enabled account and internet access. Run these commands on the host from
the project directory, not in Toolbx.

1. Review `README.md`, the manifests, desktop profile and playbooks.
2. Bootstrap user-local Ansible:

   ```bash
   bash scripts/bootstrap-mise.sh
   ```

3. Prepare repositories and stage required RPMs. The first run uses `uv` to
   download Ansible into an isolated cache:

   ```bash
   mise run deploy-pre
   ```

4. If a deployment was staged, reboot manually. A reboot-required result is
   reported as an Ansible failure so automation cannot proceed accidentally.
5. Configure the desktop:

   ```bash
   mise run deploy-post
   ```

   Existing shell files are backed up; other dotfile conflicts and an existing
   Umbriel portal configuration require manual review. `--check` is only a
   partial preview. Some Mise tasks conservatively report changed on reruns.

6. Authenticate Tailscale and GitHub if needed, verify the desktop and output
   layouts, and follow the README's optional manual greetd switch.
