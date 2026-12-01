{
  description = "Personal agent skills (plus curated upstream skills), exposed as a flake";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    lark-cli = {
      url = "github:larksuite/cli";
      flake = false;
    };
    mattpocock = {
      url = "github:mattpocock/skills";
      flake = false;
    };
    pstack = {
      url = "github:backnotprop/pstack";
      flake = false;
    };
  };

  outputs =
    { self
    , nixpkgs
    , lark-cli
    , mattpocock
    , pstack
    ,
    }:
    let
      systems = [
        "aarch64-darwin"
        "x86_64-darwin"
        "x86_64-linux"
        "aarch64-linux"
      ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});

      # Skills from this repository.
      ownSkills = [
        "simplify"
      ];

      # Skills picked from mattpocock/skills (dir relative to repo root; name = basename).
      mattpocockSkills = [
        "skills/productivity/handoff"
      ];

      # All skills from backnotprop/pstack (auto-discovered under skills/).
      pstackSkills = nixpkgs.lib.pipe (builtins.readDir (pstack + "/skills")) [
        (nixpkgs.lib.filterAttrs (
          name: type: type == "directory" && builtins.pathExists (pstack + "/skills/${name}/SKILL.md")
        ))
        (nixpkgs.lib.mapAttrs (name: _: pstack + "/skills/${name}"))
      ];

      # lark-cli: every upstream skills/lark-* sub-skill is copied under
      # references/subskills/ of this repo's router (skills/lark-cli).
      # Agent hosts discover nested SKILL.md files as standalone skills, so the
      # sub-skill entry points are renamed to GUIDE.md and references rewritten.
      # Inputs are narrowed with builtins.path so unrelated commits (here or
      # upstream) don't change the hash and force a rebuild.
      larkCliUpstream = builtins.path {
        path = lark-cli + "/skills";
        name = "lark-cli-upstream-skills";
      };
      larkCliRouter = builtins.path {
        path = ./skills/lark-cli;
        name = "lark-cli-router";
      };
      larkCliSkill =
        pkgs:
        pkgs.runCommandLocal "lark-cli-skill" { } ''
          dest="$out/references/subskills"
          mkdir -p "$dest"
          cp -R ${larkCliUpstream}/lark-*/ "$dest/"
          chmod -R u+w "$dest"
          find "$dest" -name SKILL.md -execdir mv {} GUIDE.md \;
          grep -rl 'SKILL\.md' "$dest" --include='*.md' \
            | xargs -r sed -i 's/SKILL\.md/GUIDE.md/g'
          # plugin-guide lives outside this tree at runtime; its real file name is SKILL.md.
          grep -rl 'plugin-guide/GUIDE\.md' "$dest" --include='*.md' \
            | xargs -r sed -i 's#plugin-guide/GUIDE\.md#plugin-guide/SKILL.md#g'
          cp -R ${larkCliRouter}/. "$out/"
        '';

      mkSkills =
        pkgs:
        pstackSkills
        // nixpkgs.lib.genAttrs ownSkills (name: self + "/skills/${name}")
        // builtins.listToAttrs (
          map (dir: nixpkgs.lib.nameValuePair (baseNameOf dir) (mattpocock + "/${dir}")) mattpocockSkills
        )
        // {
          lark-cli = larkCliSkill pkgs;
        };
    in
    {
      # skills.<system>.<name> = directory whose root contains SKILL.md.
      skills = forAllSystems mkSkills;

      packages = forAllSystems (pkgs: {
        default = pkgs.linkFarm "skills" (self.skills.${pkgs.stdenv.hostPlatform.system});
      });

      formatter = forAllSystems (pkgs: pkgs.nixfmt-tree);
    };
}
