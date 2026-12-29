#DESKTOP.NIX
#Desktop setup & config
{ pkgs, ... }:
let
  catppuccin-kde = pkgs.catppuccin-kde.override {
    flavour = [ "mocha" ];
    accents = [ "mauve" ];
  };
in
{
  services.displayManager.sddm = {
    enable = true;
    wayland.enable = true;
  };

  services.displayManager.defaultSession = "hyprland";

  programs.hyprland = {
    enable = true;
    withUWSM = true;
  };

  # Lock screen. The NixOS module (not just the package) matters: it creates
  # the `hyprlock` PAM service — without it hyprlock can't verify your password.
  programs.hyprlock.enable = true;
  xdg.portal = {
    enable = true;
    extraPortals = [
      pkgs.xdg-desktop-portal-gtk
      pkgs.kdePackages.xdg-desktop-portal-kde
    ];
    # KDE only for the file picker: GTK's filters are case-sensitive, so Affinity
    # (Wine -> portal) hid every .NEF/.JPG/.CR3. Everything else stays as before.
    config.hyprland = {
      default = [ "hyprland" "gtk" ];
      "org.freedesktop.impl.portal.FileChooser" = [ "kde" ];
    };
  };


  qt = {
    enable = true;
    platformTheme = "kde";
  };

  # Dolphin, plus thumbnails for it and the KDE file picker, including camera RAW
  environment.systemPackages = ( with pkgs.kdePackages; [
    kio-extras
    kdegraphics-thumbnailers
    dolphin
    breeze
    breeze-icons
  ]) ++ [
    catppuccin-kde
  ];

  environment.pathsToLink = [ "/lib/qt-6" ];

  # Dolphin's "Open with" list is empty outside Plasma without an applications.menu
  environment.etc."xdg/menus/applications.menu".source =
    "${pkgs.kdePackages.plasma-workspace}/etc/xdg/menus/plasma-applications.menu";

  # KDE skips thumbnails on network mounts unless given a size limit (bytes).
  # System-wide default, so KDE can still write its own ~/.config/kdeglobals.
  # The scheme's colors are included in full, not just its name: Dolphin's file view
  # reads [Colors:View] from here directly and is white without it.
  environment.etc."xdg/kdeglobals".source = pkgs.runCommand "kdeglobals" { } ''
    cat ${catppuccin-kde}/share/color-schemes/CatppuccinMochaMauve.colors - > $out <<'EOF'

    [General]
    ColorScheme=CatppuccinMochaMauve

    [Icons]
    Theme=breeze-dark

    [KDE]
    widgetStyle=Breeze

    [PreviewSettings]
    MaximumRemoteSize=104857600
    EOF
  '';
}
