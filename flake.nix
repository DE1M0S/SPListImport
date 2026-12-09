{
  # Reproducible dev shell for SPListImport.
  # Pins: PowerShell 7 and Node.js via flake.lock (nixpkgs revision).
  # PowerShell modules are pinned separately in build/dependencies.psd1 and
  # installed repo-locally into .modules/ by build/Install-Dependencies.ps1,
  # so the same pins also work on Windows/macOS without Nix.
  description = "SPListImport development environment";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  };

  outputs = { self, nixpkgs }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" "x86_64-darwin" "aarch64-darwin" ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
    in
    {
      devShells = forAllSystems (pkgs: {
        default = pkgs.mkShell {
          packages = [
            pkgs.powershell # runtime + Pester/PSScriptAnalyzer host
            pkgs.nodejs_22  # OpenSpec CLI (requires Node >= 22.20.0)
            pkgs.git
          ];
          shellHook = ''
            export SPLISTIMPORT_ROOT="$PWD"
            # Repo-local PowerShell modules take precedence over user/system ones.
            export PSModulePath="$PWD/.modules''${PSModulePath:+:$PSModulePath}"
            export PATH="$PWD/node_modules/.bin:$PATH"
            if [ ! -d "$PWD/.modules" ] || [ ! -d "$PWD/node_modules" ]; then
              echo "SPListImport: run 'npm ci && pwsh ./build/Install-Dependencies.ps1' to install pinned dependencies."
            fi
          '';
        };
      });
    };
}
