{
  pkgs,
  claude-plugin-sdd,
  ...
}:
let
  # All 22 SDD skills cost ~1.5k prompt tokens on every request, whether used
  # or not. These four are one-time setup or upstream-feedback chores that
  # should never trigger from a normal session, so they are dropped from the
  # always-on list. The rest stay: they are the actual SDD workflow.
  sddTrimmedSkills = [
    "init"
    "report-friction"
    "enrich"
    "organize"
  ];
in
{
  imports = [
    ../common/home.nix
    ../../modules/home/skill-plugins.nix
  ];

  # Spec-Driven Development skills (ADRs, specs, sprint planning). Pinned by
  # the flake input, so a rebuild moves them, not a git pull. Here Antigravity
  # is only ever run through the jail, which shares the same ~/.gemini config.
  programs.crush.skillPlugins.claude-plugin-sdd = claude-plugin-sdd;
  programs.agy.skillPlugins.claude-plugin-sdd = claude-plugin-sdd;

  programs.crush.disabledSkills = sddTrimmedSkills;
  programs.agy.disabledSkills = sddTrimmedSkills;

  services.vscode-server.enable = true;
  services.vscode-server.installPath = [
    "$HOME/.vscode-server"
    "$HOME/.antigravity-server"
  ];

  home.packages = with pkgs; [
    sshfs
    nixd
    # `ha`: JSON on stdout, structured exit codes, and `ha schema` for
    # discovery, which suits agents better than the Python hass-cli's
    # tables. Injected into pkgs by the flake's agent overlays.
    homeassistant-cli
    uv
    python3
    yt-dlp
    attic-client
    opencode
    tea
    signal-cli
    qmd
    crush
  ];

  systemd.user.services.signal-cli = {
    Unit = {
      Description = "signal-cli daemon";
      After = [ "network-online.target" ];
      Wants = [ "network-online.target" ];
    };
    Service = {
      ExecStart = "${pkgs.signal-cli}/bin/signal-cli daemon --tcp 127.0.0.1:7583 --receive-mode manual";
      Restart = "always";
      RestartSec = "10s";
    };
    Install = {
      WantedBy = [ "default.target" ];
    };
  };
}
