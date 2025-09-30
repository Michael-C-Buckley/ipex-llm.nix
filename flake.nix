{
  description = "Simple extract-and-run package";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-utils.url = "github:numtide/flake-utils";
  };

  outputs = {
    self,
    nixpkgs,
    flake-utils,
  }:
    flake-utils.lib.eachDefaultSystem (system: let
      pkgs = nixpkgs.legacyPackages.${system};
    in {
      packages.default = pkgs.stdenv.mkDerivation rec {
        pname = "ollama-ipex-llm-2";
        version = "1.0.0";

        src = pkgs.fetchurl {
          url = "https://github.com/ipex-llm/ipex-llm/releases/download/v2.3.0-nightly/ollama-ipex-llm-2.3.0b20250725-ubuntu.tgz";
          sha256 = "sha256:cd35864f288d1112e9243376860707c7b02d0cc6f62446e3593019dd530c7c87";
        };

        nativeBuildInputs = [pkgs.autoPatchelfHook];

        buildInputs = [
          pkgs.bash
          pkgs.stdenv.cc.cc.lib
          pkgs.gcc.cc.lib
          pkgs.zlib
          pkgs.glibc
          pkgs.libgcc
          pkgs.ocl-icd
          pkgs.level-zero
        ];

        unpackPhase = ''
          runHook preUnpack
          tar xzf $src
          runHook postUnpack
        '';

        dontBuild = true;

        # Provided by Intel's src
        autoPatchelfIgnoreMissingDeps = [
          "libggml-cpu.so"
        ];

        installPhase = ''
          runHook preInstall

          mkdir -p $out/
          # The archive has an inner folder structure
          cp -r ollama-ipex-llm-2.3.0b20250725-ubuntu/* $out/

          chmod +x $out/start-ollama.sh
          chmod +x $out/ollama-lib
          chmod +x $out/ls-sycl-device

          substituteInPlace $out/start-ollama.sh \
            --replace-fail "#!/bin/bash" "#!${pkgs.bash}/bin/bash" \
            --replace-fail "./ollama" "$out/ollama"
  
          substituteInPlace $out/ollama-lib \
            --replace-fail "#!/bin/bash" "#!${pkgs.bash}/bin/bash" \
            --replace-fail 'LD_LIBRARY_PATH=' 'LD_LIBRARY_PATH='"${pkgs.lib.makeLibraryPath buildInputs}"':'
 
          substituteInPlace $out/ls-sycl-device \
            --replace-fail "#!/bin/bash" "#!${pkgs.bash}/bin/bash" \
            --replace-fail 'LD_LIBRARY_PATH=' 'LD_LIBRARY_PATH='"${pkgs.lib.makeLibraryPath buildInputs}"':' 

          runHook postInstall
        '';

        # Fix dynamic library paths if needed
        fixupPhase = ''
          runHook preFixup

          # Use patchelf for dynamic binaries
          patchelf --set-interpreter ${pkgs.stdenv.cc.bintools.dynamicLinker} \
            $out/ls-sycl-device-bin $out/ollama $out/ollama-bin

          patchelf --set-rpath "$out:${pkgs.lib.makeLibraryPath [
            pkgs.stdenv.cc.cc.lib # libgcc_s.so
            pkgs.gcc.cc.lib # libstdc++.so
            pkgs.zlib # libz.so
            pkgs.glibc # libc.so, libm.so, etc.
            pkgs.libgcc # Additional gcc runtime
            pkgs.ocl-icd # Provides libOpenCL.so.1
            pkgs.level-zero # Provides libze_loader.so.1
          ]}" "$bin" || true

          for lib in $out/*.so*; do
            if [ -f "$lib" ]; then
              patchelf --set-rpath "$out:${pkgs.lib.makeLibraryPath buildInputs}" "$lib" 2>/dev/null || true
            fi
          done
          runHook postFixup
        '';

        meta = with pkgs.lib; {
          description = "Ollama patched by Intel to work with their hardware";
          homepage = "https://github.com/ipex-llm/ipex-llm";
          license = licenses.mit;
          platforms = platforms.linux;
          maintainers = ["Michael Buckley"];
        };
      };

      # Make it easy to run
      apps.default = {
        type = "app";
        program = "${self.packages.${system}.default}/start-ollama.sh";
      };

      # Development shell for testing
      devShells.default = pkgs.mkShell {
        buildInputs = [self.packages.${system}.default];
      };
    });
}
