{
  inputs,
  lib,
  config,
  pkgs,
  ...
}:
{
  # Enable pay-respects
  programs.pay-respects = {
    enable = true;
    enableZshIntegration = true;
  };

  # Enable ripgrep
  programs.ripgrep.enable = true;

  programs.fzf = {
    enable = true;
    enableZshIntegration = true;
  };

  # Direnv
  programs.direnv = {
    enable = true;
    enableZshIntegration = true;
    nix-direnv = {
      enable = true;
      # 3.2.0 touches the watched profile .rc on cache hits, so shells reload each other.
      # TODO(nix-direnv@3.2.0): Retest the stock package in two shells and drop the backport if fixed. See nix-community/nix-direnv#786.
      package = lib.mkIf (pkgs.nix-direnv.version == "3.2.0") (
        pkgs.nix-direnv.overrideAttrs {
          src = pkgs.nix-direnv.unresholved.overrideAttrs (old: {
            patches = (old.patches or [ ]) ++ [
              (pkgs.fetchpatch {
                url = "https://github.com/nix-community/nix-direnv/commit/94e4fe0c96eb995cc29725e09cd7168b8e7fe886.patch";
                hash = "sha256-nhIKPK3Mw6y3Ef5c0M51Pm1IAyeWPm1qeA++UXUfbY4=";
              })
            ];
          });
        }
      );
    };
  };

  # Zellij
  programs.zellij = {
    enable = lib.mkDefault true;
    enableZshIntegration = false;
    settings = {
      show_startup_tips = false;
    };
  };

  programs.oh-my-posh = {
    enable = true;
    enableZshIntegration = true;
    settings =
      let
        inherit (config.catppuccin) accent flavor sources;
        colors = (lib.importJSON "${sources.palette}/palette.json").${flavor}.colors;
      in
      lib.importJSON ./config/zsh/prompt.omp.json
      // {
        palette = lib.mapAttrs (_: color: color.hex) colors // {
          accent = colors.${accent}.hex;
        };
      };
  };

  # Common order values:
  #   500 (mkBefore): Early initialization (replaces initExtraFirst)
  #   550: Before completion initialization (replaces initExtraBeforeCompInit)
  #   1000 (default): General configuration (replaces initExtra)
  #   1500 (mkAfter): Last to run configuration
  programs.zsh =
    let
      direnv = lib.getExe config.programs.direnv.package;
      extraFirstInit = lib.mkOrder 1 ''
        # Load profiling module
        #zmodload zsh/zprof

        # nix shell prepends package bins to the inherited PATH. Let direnv
        # reload the project on top of those bins so unloading it preserves them.
        if [[ -n $NS_DIRENV_PARENT_PATH && -n $DIRENV_DIR && $PATH == *:"$NS_DIRENV_PARENT_PATH" ]]; then
          ns_package_bins=''${PATH%:"$NS_DIRENV_PARENT_PATH"}
          eval "$(builtin cd -q / && ${direnv} export zsh)"
          export PATH="$ns_package_bins:$PATH"
          eval "$(${direnv} export zsh)"
          # Keep explicitly requested tools first even if the project provides them.
          path=("''${(@s.:.)ns_package_bins}" "''${path[@]}")
          unset ns_package_bins
        fi
        unset NS_DIRENV_PARENT_PATH
      '';
      afterCompInit = lib.mkOrder 1100 ''
        # Load suggestions once the line editor is idle.
        autoload -Uz ${pkgs.zsh-defer}/share/zsh-defer/zsh-defer
        zsh-defer -d source ${pkgs.zsh-autosuggestions}/share/zsh-autosuggestions/zsh-autosuggestions.zsh

        bindkey "''${key[Up]}" up-line-or-search
        bindkey "''${key[Down]}" down-line-or-search
        bindkey "^[[H" beginning-of-line
        bindkey "^[[F" end-of-line
        bindkey "^[[3~" delete-char

        # Remote hosts may lack Kitty, Rex, or Zellij terminfo.
        if [[ $TERM == xterm-kitty || -n $ZELLIJ ${
          lib.optionalString (!config.programs.rex.sshGuard) "|| $TERM == xterm-rex"
        } ]]; then
          alias ssh='TERM=xterm-256color ssh'
        fi

        # Tern draws Kitty graphics but its WSLENV drops TERM_PROGRAM, and Codex
        # does not recognize Tern. Present as Kitty so Codex can render images.
        if [[ $WSLENV == *TERN_WSL_INTEGRATION* && -z $TERM_PROGRAM ]]; then
          function codex() { TERM_PROGRAM=kitty command codex "$@" }
        fi

        # `codex resume` only lists sessions from the signed-in account, but
        # resuming by id works across accounts. Pick from all of them.
        # -a also includes non-interactive (exec) sessions.
        function codex-pick() {
          local sources="'cli','vscode'"
          if [[ $1 == -a ]]; then
            sources+=",'exec'"
            shift
          fi
          local db=''${CODEX_HOME:-$HOME/.codex}/state_5.sqlite
          local id
          id=$(${lib.getExe pkgs.sqlite} -readonly -separator $'\t' "$db" "
            WITH t AS (SELECT *, max(unixepoch() - updated_at, 0) AS age FROM threads)
            SELECT id,
                   printf('%4s', CASE
                     WHEN age < 60 THEN age || 's'
                     WHEN age < 3600 THEN (age / 60) || 'm'
                     WHEN age < 86400 THEN (age / 3600) || 'h'
                     ELSE (age / 86400) || 'd'
                   END),
                   datetime(updated_at, 'unixepoch', 'localtime'),
                   replace(cwd, '$HOME', '~'),
                   replace(replace(coalesce(nullif(name, '''), nullif(title, '''), preview), char(9), ' '), char(10), ' '),
                   replace(replace(first_user_message, char(9), ' '), char(10), ' ')
            FROM t
            WHERE archived = 0 AND thread_source = 'user' AND source IN ($sources)
            ORDER BY updated_at DESC" |
            fzf --delimiter=$'\t' --with-nth=2,3,4,5 --no-sort \
              --preview='echo {6}' --preview-window=down,30%,wrap |
            cut -f1) || return
          [[ -n $id ]] && codex resume "$id" "$@"
        }

        # uv + virtualenvs need LD_LIBRARY_PATH directly; keep it scoped to uv only.
        # https://wiki.nixos.org/wiki/Python#Running_Python_packages_which_requires_compilation_and/or_contains_libraries_precompiled_without_nix
        function uvld() {
          if [[ -n "''${NIX_LD_LIBRARY_PATH:-}" ]]; then
            LD_LIBRARY_PATH="''${NIX_LD_LIBRARY_PATH}''${LD_LIBRARY_PATH:+:''${LD_LIBRARY_PATH}}" command uv "$@"
          else
            command uv "$@"
          fi
        }

        function nix_shell_wrapper() {
          if [[ -n $DIRENV_DIR && $1 != shell && $1 != flake ]]; then
            local -x NS_DIRENV_PARENT_PATH="$PATH"
          fi
          ${
            inputs.nix-shell-wrapper.packages.${pkgs.stdenv.hostPlatform.system}.default
          }/bin/nix-shell-wrapper "$@"
        }
      '';
      lastInit = lib.mkOrder 9999 ''
        # Print ZSH profiling results on shell exit
        #zprof
      '';
    in
    {
      enable = true;
      enableCompletion = true;
      syntaxHighlighting.enable = true;
      localVariables = {
        # Some optimizations from https://scottspence.com/posts/speeding-up-my-zsh-shell#plugin-management
        ZSH_AUTOSUGGEST_BUFFER_MAX_SIZE = 20;
        ZSH_AUTOSUGGEST_USE_ASYNC = 1;
      };

      initContent = lib.mkMerge [
        extraFirstInit
        (lib.mkIf config.programs.zellij.enable (
          lib.mkOrder 200 ''
            # Rex and Tern multiplex themselves. Tern's Linux panes set TERN_PANE;
            # its Windows app reaches WSL shells only through the WSLENV it extends.
            if [[ -z $REX_BLOCK && -z $TERN_PANE && $WSLENV != *TERN_WSL_INTEGRATION* \
              && -z $ZELLIJ && $TERM != dumb ]]; then
              exec zellij
            fi
          ''
        ))
        afterCompInit
        lastInit
      ];

      shellAliases = {
        ll = "ls -l";
        update = "nixos-rebuild switch --accept-flake-config --sudo --log-format internal-json -v |& nom --json";
        update-sudo = "sudo bash -c 'nixos-rebuild switch --accept-flake-config --log-format internal-json -v |& nom --json'";
        update-offline = "nixos-rebuild switch --accept-flake-config --sudo --offline --option substitute false --log-format internal-json -v |& nom --json";
        # vi = "vim";
        # vim = "nvim";
        lg = "lazygit";
        ns = "nix_shell_wrapper";
        signal = "signal-desktop --password-store=gnome-libsecret";
        element = "element-desktop --password-store=gnome-libsecret";
      };

      history = {
        size = 10000;
        path = "${config.xdg.dataHome}/zsh/history";
      };

      plugins = with pkgs; [
        # keep-sorted start block=yes
        {
          file = "nix-zsh-completions.plugin.zsh";
          name = "nix-zsh-completions";
          src = "${nix-zsh-completions}/share/zsh/plugins/nix";
        }
        # keep-sorted end
      ];

      oh-my-zsh = {
        enable = true;
        plugins = [
          "git"
          "aliases"
          "docker"
          "docker-compose"
          "node"
          # "pip"
        ];
      };
    };
}
