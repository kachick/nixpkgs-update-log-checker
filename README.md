# nixpkgs-update-log-checker

Tracker for automatic updates in nixpkgs

## Usage

### Basics

```plaintext
Usage: nixpkgs-update-log-checker [OPTIONS] --packages <PACKAGES>...

Options:
  -p, --packages <PACKAGES>...  List of package names to check
      --fail-on-warning         Exit with failure if any warning is encountered
      --config <CONFIG>         Path to a TOML configuration file with ignore rules
```

### Configuration

You can ignore logs by regex pattern or exact log URL using `--config`:

```toml
[[ignore]]
pattern = "go: go\\.mod requires go >="
reason = "Allow Go version delay across packages"

[[ignore]]
url = "https://nixpkgs-update-logs.nixos.org/fresh-editor/2026-11-10.log"
packages = ["fresh-editor"] # Optional: restrict to listed packages
reason = "Fix merged, waiting for next run"
```

### Flake

```bash
nix run github:kachick/nixpkgs-update-log-checker -- --packages pname
```

### Your maintained packages

```bash
pnames="$(NIX_PATH=nixpkgs=channel:nixpkgs-unstable nix run github:kachick/nixpkgs-maintained-by -- -id kachick)"
echo "$pnames" | xargs nix run github:kachick/nixpkgs-update-log-checker -- --packages
```

See also [nixpkgs-maintained-by](https://github.com/kachick/nixpkgs-maintained-by).

## GitHub Actions

For example: [nixpkgs-health-check-action](https://github.com/kachick/nixpkgs-health-check-action)

## Limitation

- The log analysis is based on experience, so it might give wrong results if it sees a pattern I’m not familiar with.
- See [DESIGN.md](./DESIGN.md) for why this tool parses log files instead of reading the supervisor database.
- Ideally we should respect [these skipped logs](https://github.com/NixOS/nixpkgs-update/blob/363f92cdbbf57bb13eec95c22c2b068d45fa2cea/src/Skiplist.hs#L168),
  however supporting the small subset of it

## Resources

- [List of update logs](https://nixpkgs-update-logs.nixos.org/)
- [Upstream](https://github.com/NixOS/nixpkgs-update)
- [Notifier](https://github.com/NixOS/nixpkgs-update/issues/476)

## Motivation

I wanted to keep track of the packages I maintain or depend on.\
Another reason is that I came across [this text](https://github.com/NixOS/nixpkgs-update/blob/363f92cdbbf57bb13eec95c22c2b068d45fa2cea/doc/details.md?plain=1#L64-L67).

> There are a lot of packages `nixpkgs-update` currently has no hope of updating.\
> Please dredge the logs to find out why your pet package is not receiving updates.
