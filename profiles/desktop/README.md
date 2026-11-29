# Desktop Profile

This profile describes the fixed desktop hardware while shared defaults remain
portable. The tracked output rules are intentional: this repository recreates
the current desktop, not an arbitrary laptop.

The Umbriel profile describes the current two-monitor layout by identity:

- Acer ED340CU, landscape, `3440x1440@119.998`, scale 1.0.
- MSI MP273U, rotated 90 degrees, `3840x2160@60`, scale 1.5,
  positioned at `[-1440, -500]`.

Connector names may change with the dock. `umbriel-local.toml.example` is
copied to `~/.config/umbriel/local.toml` only if absent. The separate Niri
`local.kdl.example` retains its own older output rules and should be reviewed
for the current hardware; the Umbriel layout does not change Niri's layout.

`profile.env` is ignored and may contain non-secret local preferences such as
an RDP endpoint. Do not put passwords, tokens, private keys, or credentials in
the profile or repository.

The installer creates `~/.config/niri/local.kdl` from the tracked example and
does not overwrite it on later runs.
