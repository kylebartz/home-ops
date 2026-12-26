# `nix fmt` formats the repo; CI and the pre-commit hook run the same config.
{pkgs, ...}: {
  projectRootFile = "flake.nix";

  programs = {
    # YAML, JSON/JSON5 and Markdown, Prettier-compatible (same tool as onedr0p/home-ops).
    oxfmt.enable = true;
    # Nix and shell, matching nix-config.
    alejandra.enable = true;
    shfmt.enable = true;
  };

  settings = {
    # A file type nothing formats fails the run, so new ones get a decision.
    on-unmatched = "fatal";
    global.excludes = [
      # Reformatting breaks the SOPS MAC and the file no longer decrypts.
      "*.sops.*"
      # Jinja templates for Talos; not valid YAML until rendered.
      "*.j2"
      "*.env"
      "*.envrc"
      "*.toml"
      # HOCON app configs (Suwayomi's server.conf); treefmt has no formatter for it.
      "*.conf"
      "*.lock"
      ".editorconfig"
      ".gitattributes"
      "*/.gitignore"
      ".gitignore"
      ".shellcheckrc"
      ".github/CODEOWNERS"
      # Symlink to .agents/skills.
      ".claude/skills"
    ];
  };
}
