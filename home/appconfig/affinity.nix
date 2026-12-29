# home/appconfig/affinity.nix
{ config, pkgs, lib, inputs, ... }:
let
  # Affinity under Wine can't re-dock torn-off panels, so manage the layout as text instead
  affinityLayout = pkgs.writeShellScriptBin "affinity-layout" ''
    exec ${pkgs.python3}/bin/python3 ${./affinity-layout.py} \
      ${inputs.affinity-nix.inputs.on-linux}/Auxiliary/Settings/Photo/2.0/Workspaces/Custom/Photo/Windows_Docked/WindowProfile.xml "$@"
  '';

  filmLuts = "${pkgs.film-luts}/share/luts/pat-david";

  # Affinity imports every LUT into one "Default" category; this sorts them by
  # manufacturer and Color / B&W.
  affinityLuts = pkgs.writeShellScriptBin "affinity-luts" ''
    exec ${pkgs.python3}/bin/python3 ${./affinity-luts.py} "${filmLuts}" "$@"
  '';

  # Both of the above need Photo closed, so run them right before it starts. They
  # refuse to do anything if it is already open; neither may stop it launching.
  photoLauncher = pkgs.writeShellScript "affinity-photo" ''
    ${pkgs.util-linux}/bin/flock "''${XDG_RUNTIME_DIR:-/tmp}/affinity-setup.lock" ${pkgs.writeShellScript "affinity-setup" ''
      ${affinityLuts}/bin/affinity-luts
      ${affinityLayout}/bin/affinity-layout
    ''} >&2 || true
    exec ${pkgs.affinity-photo}/bin/affinity-photo "$@"
  '';
  affinityPhoto = pkgs.symlinkJoin {
    name = "affinity-photo-with-setup";
    paths = [ pkgs.affinity-photo ];
    postBuild = ''
      ln -sf ${photoLauncher} $out/bin/affinity-photo
      # the desktop entry points at the unwrapped binary by absolute path
      desktop=$out/share/applications/affinity-photo.desktop
      sed "s|^Exec=[^ ]*|Exec=$out/bin/affinity-photo|" "$(readlink -f $desktop)" > desktop
      rm $desktop && install -m444 desktop $desktop
    '';
  };
in
{
  home.packages = [ affinityPhoto affinityLayout affinityLuts ];

  # out-of-store so edits to the repo copy apply without a rebuild
  xdg.configFile."affinity/photo-layout.txt".source =
    config.lib.file.mkOutOfStoreSymlink "/etc/nixos/home/appconfig/photo-layout.txt";

  # Film LUTs as drive L:, plus folders under Favorites in Wine's file dialog
  # (name shown in the dialog -> folder on disk). These live in the writable
  # overlay layer of Affinity's prefix, so changes show up after a full restart
  # of Affinity (including its leftover wineserver).
  home.activation.affinityLuts = lib.hm.dag.entryAfter [ "writeBoundary" ] (let
    prefix = "$HOME/.local/share/affinity";
    favoritesDir = "${prefix}/drive_c/users/${config.home.username}/Favorites";
    favorites = {
      "Film LUTs" = filmLuts;
      "Photos" = "${config.home.homeDirectory}/Violet/tank/photos";
    };
  in ''
    run mkdir -p "${prefix}/dosdevices" "${favoritesDir}"
    run ln -sfn "${filmLuts}" "${prefix}/dosdevices/l:"
  '' + lib.concatStrings (lib.mapAttrsToList (name: target: ''
    run ln -sfn "${target}" "${favoritesDir}/${name}"
  '') favorites));
}
