{
  description = "home-ops development environment";

  inputs = {
    # Pinned in flake.lock. kubectl, talosctl, flux and flate are release
    # builds pinned below, so bumping this never moves the cluster CLIs.
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    # Formatter tooling only. Kept apart from the pin above so formatter
    # updates never move kubectl/talosctl.
    nixpkgs-tools.url = "github:NixOS/nixpkgs/nixos-unstable";
    treefmt-nix = {
      url = "github:numtide/treefmt-nix";
      inputs.nixpkgs.follows = "nixpkgs-tools";
    };
    git-hooks = {
      url = "github:cachix/git-hooks.nix";
      inputs.nixpkgs.follows = "nixpkgs-tools";
    };
    utils.url = "github:numtide/flake-utils";
    krew2nix = {
      url = "github:SabreOSS/krew2nix/inputs-krew-index";
      inputs.krewIndex.url = "github:kubernetes-sigs/krew-index/59b9a22e16dd9a4892f97207d7e33b644d069369";
      # Without this, kubectl comes from whatever nixpkgs the local registry
      # points at (1.23.5 on the dev box), not from the pin above.
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = {
    self,
    nixpkgs,
    nixpkgs-tools,
    treefmt-nix,
    git-hooks,
    utils,
    krew2nix,
    ...
  }:
    utils.lib.eachDefaultSystem (system: let
      pkgs = import nixpkgs {
        inherit system;
        config.allowUnfree = true;
      };

      # kubectl and talosctl are release builds pinned to the cluster: kubectl
      # within one minor of Kubernetes, talosctl matching Talos
      # (kubernetes/apps/system-upgrade/.env). nixpkgs moves on its own
      # schedule, so it can't keep either in step. Hashes are the releases'
      # published sha256 files (dl.k8s.io kubectl.sha256, Talos sha256sum.txt),
      # in SRI form; bump version and hashes together with each upgrade step
      # (Renovate does not update this file).
      kubectlVersion = "1.34.13";
      kubectlRelease = let
        platforms = {
          x86_64-linux = {
            os = "linux/amd64";
            hash = "sha256-tLtJTpRmp6lLuFFBRUi8DT4vjakHV+bszDNx5khkhZE=";
          };
          aarch64-linux = {
            os = "linux/arm64";
            hash = "sha256-ZugoPVLZvB+cDp2q3nyXHNINtaN5MGhiiX37JTlfPgM=";
          };
          x86_64-darwin = {
            os = "darwin/amd64";
            hash = "sha256-dlWwAcJK3/rGL3kFveJ8zdL1nMMruUf3Ko9umEymnLE=";
          };
          aarch64-darwin = {
            os = "darwin/arm64";
            hash = "sha256-wka+764425f9gpd4ZP6SU80Uo/ZjJYJ+VggnR71yFD0=";
          };
        };
        platform = platforms.${system};
      in
        pkgs.stdenvNoCC.mkDerivation {
          pname = "kubectl";
          version = kubectlVersion;
          src = pkgs.fetchurl {
            url = "https://dl.k8s.io/release/v${kubectlVersion}/bin/${platform.os}/kubectl";
            inherit (platform) hash;
          };
          dontUnpack = true;
          installPhase = "install -Dm755 $src $out/bin/kubectl";
        };

      # krew2nix wraps whatever kubectl it is given with the plugins below.
      kubectl = krew2nix.packages.${system}.kubectl.override {kubectl = kubectlRelease;};

      talosctlVersion = "1.12.12";
      talosctl = let
        platforms = {
          x86_64-linux = {
            suffix = "linux-amd64";
            hash = "sha256-OjrZ/gLflPi8/oWp2YKZH79RCiFn+w5dGywUnWVBCQ4=";
          };
          aarch64-linux = {
            suffix = "linux-arm64";
            hash = "sha256-f96o3DCxNNk0oTkm+WU7s0Ux4EDsZn2kb6/Uod7ka3o=";
          };
          x86_64-darwin = {
            suffix = "darwin-amd64";
            hash = "sha256-lxj1nWToKKCSrED+AS6plwcFEQetXmSybEfSdR1LwJ4=";
          };
          aarch64-darwin = {
            suffix = "darwin-arm64";
            hash = "sha256-dZleQuw0q+dC18Ign56y4Lr0T4duDPJeBHfUd1j4e/o=";
          };
        };
        platform = platforms.${system};
      in
        pkgs.stdenvNoCC.mkDerivation {
          pname = "talosctl";
          version = talosctlVersion;
          src = pkgs.fetchurl {
            url = "https://github.com/siderolabs/talos/releases/download/v${talosctlVersion}/talosctl-${platform.suffix}";
            inherit (platform) hash;
          };
          dontUnpack = true;
          installPhase = "install -Dm755 $src $out/bin/talosctl";
        };

      treefmt = treefmt-nix.lib.evalModule nixpkgs-tools.legacyPackages.${system} ./treefmt.nix;
      pre-commit = git-hooks.lib.${system}.run {
        src = ./.;
        hooks.treefmt = {
          enable = true;
          package = treefmt.config.build.wrapper;
          # treefmt locks its cache db; parallel batches fail to open it.
          require_serial = true;
        };
      };

      # Renders and diffs the Flux tree offline (replaces flux-local). Not in
      # nixpkgs, and it needs a newer Go than the pinned nixpkgs, so this
      # installs the release build. Hashes are the release's published .sha256;
      # bump version and hashes together (Renovate does not update this file).
      flateVersion = "0.8.2";
      flate = let
        platforms = {
          x86_64-linux = {
            suffix = "linux_amd64";
            hash = "sha256-BKzn6uOn9O07NjbOCK619RRoZkdlAQBcgg773gZW8qE=";
          };
          aarch64-linux = {
            suffix = "linux_arm64";
            hash = "sha256-9zl+xPC8XdSQYZSXM4wEsHcaWYFMh1vhBN733Dwm50E=";
          };
          x86_64-darwin = {
            suffix = "darwin_amd64";
            hash = "sha256-HXci3DW7xzWzO6iKkM4uQSPCXRb1CD6lxp6wCcmhbCQ=";
          };
          aarch64-darwin = {
            suffix = "darwin_arm64";
            hash = "sha256-zGTBDjFdFjBmcZqWLjKE2UbqfHlPCTzAbkdGTAVkKas=";
          };
        };
        platform = platforms.${system};
      in
        pkgs.stdenvNoCC.mkDerivation {
          pname = "flate";
          version = flateVersion;
          src = pkgs.fetchurl {
            url = "https://github.com/home-operations/flate/releases/download/v${flateVersion}/flate_${flateVersion}_${platform.suffix}.tar.gz";
            inherit (platform) hash;
          };
          sourceRoot = ".";
          installPhase = "install -Dm755 flate $out/bin/flate";
        };

      # Flux CLI matched to the cluster's Flux distribution (flux-instance
      # values.yaml, 2.7.x). The pinned nixpkgs ships 2.4 and nixpkgs-tools is
      # ahead of the cluster, so this installs the release build. Hashes are
      # the release's flux_<version>_checksums.txt; bump them with the Flux
      # distribution (Renovate does not update this file).
      fluxVersion = "2.7.5";
      fluxcd = let
        platforms = {
          x86_64-linux = {
            suffix = "linux_amd64";
            hash = "sha256-HpIUHoSYKJ5LJ0ETha6xg5YFMXbPKXsMuZq9bKgpPnU=";
          };
          aarch64-linux = {
            suffix = "linux_arm64";
            hash = "sha256-idPrtH7l96De8zIX6Ny4heC+xB0B0OI/yE6augQWwk4=";
          };
          x86_64-darwin = {
            suffix = "darwin_amd64";
            hash = "sha256-IFi0nvOLV3O5qoez24PWjLr1CC7PkIy9iVKhf2rw4ug=";
          };
          aarch64-darwin = {
            suffix = "darwin_arm64";
            hash = "sha256-efqulkutwLCPYe9iKPY2vqmcZ1BTdjSFX6i4T3WwBtg=";
          };
        };
        platform = platforms.${system};
      in
        pkgs.stdenvNoCC.mkDerivation {
          pname = "flux";
          version = fluxVersion;
          src = pkgs.fetchurl {
            url = "https://github.com/fluxcd/flux2/releases/download/v${fluxVersion}/flux_${fluxVersion}_${platform.suffix}.tar.gz";
            inherit (platform) hash;
          };
          sourceRoot = ".";
          installPhase = "install -Dm755 flux $out/bin/flux";
        };
    in {
      formatter = treefmt.config.build.wrapper;
      checks.formatting = treefmt.config.build.check self;

      devShells.default = pkgs.mkShell {
        packages =
          pre-commit.enabledPackages
          ++ (with pkgs; [
            age
            cloudflared
            flate
            go-task
            gum
            (wrapHelm kubernetes-helm {
              plugins = with pkgs.kubernetes-helmPlugins; [
                helm-diff
              ];
            })
            cilium-cli
            helmfile
            jq
            k9s
            kubecolor
            kubeconform
            kustomize
            minijinja
            moreutils
            sops
            stern
            viddy
            yq
          ])
          ++ [
            fluxcd
            talosctl
            (kubectl.withKrewPlugins (plugins:
              with plugins; [
                node-shell
                cert-manager
                cnpg
                browse-pvc
                rook-ceph
                view-secret
              ]))
          ];

        shellHook = ''
          ${pre-commit.shellHook}

          export FLAKE_ROOT="$(git rev-parse --show-toplevel)"

          # Directory Paths
          export ROOT_DIR=$FLAKE_ROOT
          export KUBERNETES_DIR=$FLAKE_ROOT/kubernetes
          export BOOTSTRAP_DIR=$KUBERNETES_DIR/bootstrap
          export TALOS_DIR=$KUBERNETES_DIR/talos

          # Per-clone credentials, kept inside .git/ so they can never be
          # committed. --git-common-dir resolves to the main clone's .git from
          # any worktree, so all worktrees share them. Created by `task setup`;
          # see README "Workstation setup".
          export HOME_OPS_CONFIG_DIR="''${HOME_OPS_CONFIG_DIR:-$(git rev-parse --path-format=absolute --git-common-dir)/home-ops}"
          export KUBECONFIG=$HOME_OPS_CONFIG_DIR/kubeconfig
          export TALOSCONFIG=$HOME_OPS_CONFIG_DIR/talosconfig
          export SOPS_AGE_KEY_FILE=$FLAKE_ROOT/age.key

          # 1Password desktop-app integration only trusts the machine's own op
          # (the setgid wrapper on NixOS and the Linux packages, the signed
          # binary on macOS). Append the pinned op so an installed one wins and
          # this is only a fallback.
          export PATH="$PATH:${pkgs._1password-cli}/bin"
        '';
      };
    });
}
