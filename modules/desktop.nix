#DESKTOP.NIX
#Desktop setup & config
{ pkgs, ... }:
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

  # Dolphin, plus thumbnails for it and the KDE file picker, including camera RAW
  environment.systemPackages = with pkgs.kdePackages; [
    kio-extras
    kdegraphics-thumbnailers
    dolphin
  ];
  environment.pathsToLink = [ "/lib/qt-6" ];

  # Dolphin's "Open with" list is empty outside Plasma without an applications.menu
  environment.etc."xdg/menus/applications.menu".source =
    "${pkgs.kdePackages.plasma-workspace}/etc/xdg/menus/plasma-applications.menu";

  # KDE skips thumbnails on network mounts unless given a size limit (bytes).
  # System-wide default, so KDE can still write its own ~/.config/kdeglobals.
  environment.etc."xdg/kdeglobals".text = ''
    [PreviewSettings]
    MaximumRemoteSize=104857600
  '';
}
