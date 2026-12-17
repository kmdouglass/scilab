{
  description = "lebpc39 NixOS config";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";

    # Host-specific settings that must stay out of this public repo (e.g.
    # real network addresses). Points at a private, local-only git repo;
    # see README.md for how to set it up.
    scilab-private.url = "git+file:///home/kmd/src/scilab-private";
    scilab-private.flake = false;

    focus-field-viewer.url = "github:LEB-EPFL/focus-field-viewer";
  };

  outputs = { self, nixpkgs, scilab-private, focus-field-viewer, ... }@inputs: {
    nixosConfigurations.lebpc39 = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      # focus-field-viewer is passed in for its package only; its NixOS
      # module is not imported (see focus-field-viewer.nix).
      specialArgs = { inherit scilab-private focus-field-viewer; };
      modules = [
        ./configuration.nix
        {
          # Records the git commit this system was built from, shown by
          # `nixos-version --configuration-revision`. Falls back to the
          # dirty-tree revision (CI builds after editing flake.lock) or to
          # unset, so it never breaks a build.
          system.configurationRevision = self.rev or self.dirtyRev or null;
        }
      ];
    };
  };
}
