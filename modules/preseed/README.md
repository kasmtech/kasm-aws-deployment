# Kasm DB preseed module

Generates the **engineering overrides** for the Kasm `default_properties.yaml` DB preseed
and exposes them, together with `merge_preseed.py`, for the caller to store where the
database host can read them. At first boot the database host merges the overrides over
the `default_properties.yaml` seed shipped inside the Kasm release package, and the Kasm
installer seeds the database from the merged result.

The module does not carry a copy of the Kasm defaults. The seed always comes from the
release being installed, so it always matches the installed version, including
`alembic_version` (which `merge_preseed.py` always takes from the package).

The overrides contain only the deltas:

- extra groups and users (Site, Workspace and System admins, All Site Users) with their
  settings, memberships and permissions
- API keys supplied through `api_configs`; key secret hashes are computed from
  `random_uuid` salts, so they stay stable across applies
- zone, server pool, autoscale and AWS VM provider configuration
- a small set of global-setting and group-setting overrides (`settings_overrides`,
  `group_settings_overrides`)

## Boot-time flow

1. The database host downloads and extracts the Kasm release.
2. It downloads the overrides YAML and `merge_preseed.py` and verifies both against the
   SHA-256 values rendered into its userdata before running anything.
3. It merges the overrides over
   `kasm_release/conf/database/seed_data/default_properties.yaml` in place.
4. `install.sh` seeds the database from the merged file.

## Referencing package seed rows

Identity fields use `${uuid:...}` tokens, resolved by `merge_preseed.py` on the database
host. Every unique token in the merged document maps to one generated UUID, which keeps
cross-references consistent. Overrides can reference rows in the packaged seed by reusing
the package's tokens (see `package_group_ids` and `package_user_ids`).

Rows that carry a `name` are matched on it, so `builtin_group_priorities` only needs the
group's name; the merged row keeps every other column from the package.

## Notes

- The overrides change only when the deployment configuration changes.
- The database host needs `python3` with PyYAML at first boot; the userdata installs it
  when missing.
- The overrides contain secrets (the autoscale access key, password hashes). They are
  held in state.
