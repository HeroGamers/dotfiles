# Repository guidance for coding agents

## Scope

This file applies to the entire repository. It is the canonical instruction file
for coding agents; tool-specific files should include or point here instead of
copying these instructions.

## Repository map

- `flake.nix` defines flake inputs, development shells, formatter integration,
  custom packages, NixOS configurations, and standalone Home Manager outputs.
- `nixos/<host>/` contains host entry points and host-specific configuration.
- `nixos/common/` contains reusable NixOS modules. Prefer a common module when a
  setting is shared by more than one host.
- `home-manager/<host>/` contains per-host user configuration.
- `home-manager/common/` contains reusable Home Manager modules and dotfiles.
- `modules/` contains modules exported for consumers of this flake.
- `pkgs/by-name/` contains custom packages; `pkgs/default.nix` exposes them.
- `overlays/` contains the package overlays used by NixOS configurations.
- `secrets/` contains SOPS-encrypted data. Treat even encrypted secret files as
  sensitive and do not edit or decrypt them unless the task explicitly requires
  it.
- The default flake dev shell defines the contributor environment, while
  `treefmt.nix` is the formatting source of truth.

The NixOS configuration names are `ctf-vm`, `flareon`, `hacktop`,
`hero-desktop`, `oci-vps`, and `worktop`.

## Working agreement

1. Inspect the relevant host entry point and its imports before editing a common
   module. Keep host-specific behavior in the host directory.
2. Make the smallest declarative change that satisfies the task. Preserve
   existing option precedence (`mkDefault`, `mkForce`, and plain assignments).
3. Keep regions marked for `keep-sorted` sorted. Let the repository formatter
   handle layout instead of hand-formatting around them.
4. Do not update `flake.lock` or `npins/sources.json` unless the task is
   specifically about dependency updates.
5. Do not edit generated `.direnv`, `result`, or `result-*` paths.
6. Never print secret values or read material from `/run/secrets`. Do not run
   SOPS decryption in routine validation.
7. A live `nixos-rebuild switch`, Home Manager activation, service restart,
   network change, or destructive cleanup changes the user's machine. Only do
   one when the user explicitly requests it. Evaluation and builds are safe
   defaults.
8. Preserve unrelated work in a dirty worktree. Do not discard or rewrite user
   changes.
9. Never change `system.stateVersion` or `home.stateVersion` as part of a
   routine upgrade. Change one only for an explicitly requested compatibility
   migration after reviewing its consequences.
10. Put user-session programs and dotfiles in Home Manager. Put services,
    drivers, boot requirements, and genuinely system-wide packages in NixOS.
    Keep host-only packages in that host's directory and shared packages in the
    narrowest applicable common module.
11. Only commit, push, create a pull request, or bypass commit hooks when the
    user explicitly requests it.
12. This repository follows unstable nixpkgs. Verify changing NixOS and Home
    Manager options and package names against the pinned flake or current
    upstream documentation instead of relying only on memory.
13. After updating flake inputs, run `just review-todos`. Review any triggered
    comments against the new pins. The trigger syntax is documented in README.md.

## Development environment

If direnv is available, run `direnv allow` once. Otherwise use `nix develop`.
When a required tool is not installed, use `nix-shell -p <package>` for a
temporary environment. The `ns` wrapper is available as a shorter equivalent.

Useful commands:

```sh
just --list
just fmt
just check-format
just check
just check-host hero-desktop
```

Use `nix build .#<package> --no-link` for a changed custom package. Building a
host closure is stronger validation when warranted:

```sh
nix build .#nixosConfigurations.<host>.config.system.build.toplevel --no-link
```

## Validation

Run checks in proportion to the change, and report checks that could not run.

- Documentation-only: `just check-format`. Treefmt applies fixes before failing,
  so inspect the resulting diff.
- Single Nix file: use `nix-instantiate --parse path/to/file.nix` for fast syntax
  feedback before broader evaluation.
- Nix module or flake change: `just check-format`, `just check`, and
  `just check-host <affected-host>` for every affected host.
- Custom package change: the checks above plus
  `nix build .#<package> --no-link`.
- Cross-cutting common-module change: evaluate every host that imports it; use a
  full host build when evaluation alone would not exercise the behavior.

`just check` evaluates flake outputs and runs the declared check derivations
without building host closures. Keep evaluation writable: `--no-build` makes
the store read-only and can fail on missing evaluation-time dependencies after
garbage collection. The command opts into unfree evaluation because the flake
exports `elastic-package`; it is not a substitute for a targeted package or
system build when derivation contents changed.

## Review expectations

Before handing off work, inspect `git diff --check`, `git diff`, and
`git status --short`. Summarize the behavior changed, validation performed, and
any follow-up that still requires activation on a real host.

## Maintaining this file

Keep this file limited to durable knowledge useful across future sessions. Do
not duplicate facts that are obvious from the repository; point to the
authoritative file or command instead. Prefer pruning or rewriting stale
guidance over continually appending rules.
