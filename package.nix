{
  lib,
  rustPlatform,
  pkg-config,
  aws-lc,
  versionCheckHook,
}:

let
  mainProgram = "nixpkgs-update-log-checker";
in
rustPlatform.buildRustPackage (finalAttrs: {
  pname = "nixpkgs-update-log-checker";
  version = with builtins; (fromTOML (readFile ./Cargo.toml)).package.version;

  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [
      ./src
      ./tests
      ./Cargo.toml
      ./Cargo.lock
    ];
  };

  cargoLock.lockFile = ./Cargo.lock;

  nativeBuildInputs = [
    pkg-config
  ];

  # ureq 3.6.0 switched rustls to aws-lc-rs, and cargo-setup-hook sets
  # AWS_LC_SYS_USE_SYSTEM=1.
  buildInputs = [
    aws-lc
  ];

  nativeInstallCheckInputs = [
    versionCheckHook
  ];
  doInstallCheck = true;
  versionCheckProgram = "${placeholder "out"}/bin/${mainProgram}";
  versionCheckProgramArg = "--version";

  meta = {
    inherit mainProgram;
    description = "CLI to check the update log of nixpkgs";
    homepage = "https://github.com/kachick/nixpkgs-update-log-checker";
    license = lib.licenses.mit;
    maintainers = with lib.maintainers; [
      kachick
    ];
  };
})
