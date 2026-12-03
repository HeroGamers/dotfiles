# dotfiles [nix edition]

Configuration files

Manual setup references:

- [Worktop local inference with llama.cpp and OMP](home-manager/worktop/local-inference/README.md)

## Development

Enter the repository environment with `nix develop` (or allow the included
nix-direnv configuration), then run `just --list` to see the available workflows.
Entering the environment installs a pre-commit hook backed by the same treefmt
configuration as `nix fmt`.
`just check-format` and `just check` provide the fast pre-commit validation
path; use `just check-host <host>` after changing a NixOS configuration.

`just check` uses writable evaluation so Nix can restore missing evaluation-time
dependencies, then runs the declared formatting and pre-commit checks. It does
not build host closures. Avoid adding `--no-build`: that makes evaluation
read-only and can cause invalid-store-path errors after garbage collection.

GitHub Actions runs the formatting and static checks on pull requests and
pushes to `nix`. Host evaluation remains a targeted local check with
`just check-host <host>` so routine CI stays fast and does not need access to
private inputs.

Coding agents should start with [AGENTS.md](AGENTS.md). Tool-specific instruction
files only delegate to that canonical guidance.

### Reviewing tagged TODOs

Run `just review-todos` after updating flake inputs, or whenever you want to
check upstream progress. Put one trigger in a tracked source comment and write
the action after it, for example `TODO(nix-direnv@3.2.0): Retest the backport.`
The action can include related issues or PRs for context.

| Trigger | When to review |
| --- | --- |
| `TODO(owner/repo#123)` | The GitHub issue closes or the PR merges. A PR closed without merging is reported separately. |
| `TODO(nixpkgs#abcdef1)` | The locked GitHub input contains that commit. Use a root input name and a 7–40 digit hexadecimal SHA. |
| `TODO(nix-direnv@3.2.0)` | The pinned nixpkgs package version on the current system differs from the recorded version. |
| `TODO(date:2027-03-01)` | The local date reaches or passes the review date. |

Plain `TODO:` comments remain manual. GitHub issue and ancestry lookups use
the public GitHub API. Due items are advisory. A malformed tag or a failed
lookup produces a nonzero exit so an incomplete review is visible.
