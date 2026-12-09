# AGENTS.md

Repository of personal dotfiles managed via Nix (home-manager, nix-darwin, NixOS) + GNU Stow for legacy config files.

## Project Structure

```
flake.nix                    — Flake entrypoint: home/darwin/nixos configurations
hosts/                       — Per-machine config files
  deimos/                    — Linux server (NixOS machine + home-manager user)
  mars/                      — macOS laptop (nix-darwin machine + home-manager user)
  common/home.nix            — Per-user git config shared across hosts
modules/                     — Reusable exported modules
  home/*.nix                 — Shared home-manager modules (common, linux-headless, mac-portable)
  nixos/*.nix                — NixOS modules (linux-headless, linux-lxc, jailed-agy, remote-agy)
  darwin/*.nix               — nix-darwin modules (mac-portable)
migrated/                    — Raw dotfiles (.zshrc, .vimrc) managed by BOTH stow and home-manager
legacy/                      — Non-Nix config files managed purely via `stow legacy`
```

## Key Conventions

### Flake inputs span multiple Nix versions

The flake uses two nixpkgs sources: `nixpkgs` (nixos-unstable) for Linux, and `nixpkgs-mars` (nixpkgs-26.05-darwin) for macOS. The `darwin`, `home-manager-mars`, and `nix-homebrew` inputs all follow `-mars`. When the darwin-specific inputs are eventually dropped, the flake can be simplified (see comment at `flake.nix:52`).

### Dual-dotfile management

The `migrated/` and `legacy/` directories use GNU Stow to symlink files into `$HOME`. Home-manager also sources `migrated/.zshrc` and `migrated/.vimrc` at runtime via path detection — it checks for a local checkout first (`~/dotfiles/migrated/...`) before falling back to the Nix-built path. This allows live editing without rebuilding.

### Module resolution

Host-level files import shared modules in a chain rather than flat-merging:

- `hosts/<name>/home.nix` → imports `hosts/common/home.nix` at minimum
- `modules/home/linux-headless.nix` and `mac-portable.nix` both import `modules/home/common.nix`

### Skill plugins

`allOverlays` = `tmuxOverlay` + `agentOverlays` is applied to every `pkgs` import in the flake. `tmuxOverlay` builds tmux with `modules/patches/tmux-3.8-winsize-escape.patch`, which stops an unanswered window-size pixel query from pinning the Escape delay at 500 ms under mosh (tmux#5886); drop it once upstream fixes this. `modules/patches/` is excluded from pre-commit hooks because whitespace-trimming would corrupt the exact-match diffs. `mkFreshOverlay` builds two overlays — `agentOverlays`: `llmAgentsOverlay` passes numtide's prebuilt agent binaries (`antigravity-cli`, `crush`, `qmd`; their update bot runs several times a day while nixpkgs lags, `nix flake update llm-agents` moves them), and `homeassistantCliOverlay` injects the `homeassistant-cli` flake's `default` under `pkgs.homeassistant-cli`. The per-name version guard makes each binding self-retiring once nixpkgs catches up. Hosts use plain `pkgs.<name>`; these inputs are never passed down as specialArgs. `llmAgentsOverlay` ships standalone as `overlays.llm-agents` so downstream flakes (katarina) get the fresh binaries without replicating the machinery; the ha overlay stays internal. Note: the overlay's version check must stay inside the lazily-held attribute value — an eager fold over names forces `prev.${name}` while nixpkgs' stdenv booter is still assembling and recurses.

`modules/home/skill-plugins.nix` (exported as `homeModules.skill-plugins`) adds a `skillPlugins` option under each agent's own namespace: `programs.crush.skillPlugins` and `programs.agy.skillPlugins` (plus matching `disabledSkills`). Naming a plugin is what enables registration, so hosts simply leave an option empty where that CLI isn't used. Each source is pruned to `skills/`, `references/`, `templates/`, `scripts/` and `LICENSE` — skills resolve their assets two levels up from `SKILL.md`, so those must stay siblings. Crush gets `$XDG_CONFIG_HOME/crush-skill-plugins.sh` (sourced by `legacy/.config/crush/crushrc`); Antigravity gets `~/.gemini/config/skills.json`, one manifest for the user's single `~/.gemini` config. The jailed wrapper (the NixOS `programs.jailed-agy` module) runs the same CLI against that same config, so the `agy` namespace covers it; it needs no extra mount — the jail already bind-mounts `/nix/store` and `~/.gemini`. The SDD plugin arrives as the `claude-plugin-sdd` flake input (no flake upstream, so `flake = false`).

Every skill's name and description go into the system prompt whether used or not, so a large plugin is a standing token cost (the SDD plugin's 22 skills are ~1.5k tokens). Each namespace also has a matching `disabledSkills` list — the trim lever, mapping to Crush's `option disable-skill` and agy's per-entry `exclude`. `hosts/deimos/home.nix` trims four SDD skills (~290 tokens, 19%) that are setup or upstream-feedback chores.

The NixOS `programs.remote-agy` module (running `antigravity-hub`'s standalone `language_server` under the agent user) carries the same framework: `skillPlugins`/`disabledSkills` write the same `skills.json` manifest into the agent user's `~/.gemini/config/` from `ExecStartPre`, plus `globalRules` — an always-loaded global prompt (`types.lines`) whose shipped Gitea section is `mkBefore` config, so host assignments are appended after it — `giteaSidecar` registers a native sidecar managed by `SidecarManager`, and `browser` runs a headless Chromium daemon (`antigravity-remote-browser`) writing `~/.config/google-chrome/DevToolsActivePort` alongside `pkgs.nodejs` on the daemon `PATH` so the built-in `browser` subagent can attach via `chrome-devtools-mcp --autoConnect`. Plugin pruning logic is shared via `modules/lib/skill-plugins-lib.nix`.

### Secrets via `identities` input

The `fw_nix` input (`futureware-tech/nix`) provides an `identities` module used across all configurations. It exposes:

- `identities.users.${user}.sign.<keyname>.publicKey` — SSH signing keys
- `identities.getAccessKeys { user = ...; }` — authorized_keys for login
- `identities.getSigningEntries {}` — git signers file entries

These are passed via `specialArgs.primaryUser` and the `fw_nix.nixosModules.identities` import. Any host config that touches SSH keys or git signing depends on this.

### SOPS / AGE encryption

Secrets are encrypted with AGE using hardware-backed identities (Apple Secure Enclave, Yubikey). The identities file lives at `~/.config/sops/age/keys.txt` (Linux) or `~/Library/Application Support/sops/age/keys.txt` (macOS). Decryption only works on the hardware device; the identity files themselves are not sensitive.

### Jailed AGY wrapper

The `jailed-agy.nix` module wraps `antigravity-cli` in a sandbox via `jail.nix`. It's highly custom: sets up local pip/ruby/gem paths, forwards Nix vars, bind-mounts Nix store for `nix-shell`, and blocks root. If you need to add tools or adjust the jail, modify the combinator list there.

### macOS SSH agent is Secretive

On Mars (macOS), `SSH_AUTH_SOCK` points to the Secretive app socket manually (not a generic ssh-agent). This was a deliberate tradeoff: `ssh-agent-mux` doesn't work well with Secretive + YubiKey agent together. Commit signing keys use the `key::` SSH URI format (`gpg.format = "ssh"`).

### stateVersion immutability

Both `modules/nixos/linux-headless.nix` and `modules/darwin/mac-portable.nix` have `"Never change"` comments next to `system.stateVersion`. Do not modify these.

## Essential Commands

| Command                                      | Description                                                       |
| -------------------------------------------- | ----------------------------------------------------------------- |
| `nix flake check`                            | Run pre-commit hooks (nixfmt, dead code checks via git-hooks.nix) |
| `nix develop`                                | Enter dev shell with pre-commit hook packages available           |
| `home-manager switch --flake .#artem@deimos` | Apply home-manager config for deimos (Linux)                      |
| `home-manager switch --flake .#artem@mars`   | Apply home-manager config for mars (macOS)                        |
| `darwin-rebuild switch --flake .#mars`       | Apply nix-darwin config for mars                                  |
| `nixos-rebuild switch --flake .#deimos`      | Apply NixOS config for deimos                                     |
| `stow legacy`                                | Symlink non-Nix configs from `legacy/` into `$HOME`               |

### Pre-commit exclusions

The git-hooks.nix pre-commit check explicitly excludes `migrated/`, `legacy/`, and `modules/patches/` paths (the patch files are whitespace-exact diffs and must not be reformatted). Formatting tools only run on `.nix` files in `hosts/`, `modules/`, `flake.nix`, etc.

## Gotchas

- **SSH_AUTH_SOCK in tmux** — The tmux config hardcodes `SSH_AUTH_SOCK=$HOME/.ssh/ssh_auth_sock`. On Linux this is a socket symlinked by home-manager; on macOS Secretive provides it. Changing this path breaks SSH inside tmux.
- **Home-assistant sshfs mount** — The deimos home config mounts a remote Home Assistant directory via sshfs. The `umount.fuse.sshfs` wrapper script in `linux-headless.nix` is required because of SUID restrictions on fusermount.
- **Direnv + nix-direnv** — Enabled globally; `.envrc` files use `use flake` to enter dev shells automatically.
- **Zsh loads from file, not Nix attrSet** — The `.zshrc` is sourced as a raw file path (not via `programs.zsh.initExtra`). Modifications to zsh behavior may need to go in either the Nix config (`initContent`) or the raw `migrated/.zshrc` depending on whether you want persistence outside Nix.
