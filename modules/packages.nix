# PACKAGES.NIX
# Package lists
{ pkgs, ... }:
{
    environment.systemPackages = with pkgs; [
# Browsers / comms
        firefox
        google-chrome
        discord
        signal-desktop
        telegram-desktop
        thunderbird

# System utils
        nautilus
        previewqt
        keymapp
        pulseaudio

# Productivity / media
        obsidian
        libreoffice
        obs-studio
        spotify
        vlc
        krita
        gimp
        darktable
        calibre
        zoom-us
        # affinity-photo is wrapped and installed by home/appconfig/affinity.nix
        affinity-designer
        affinity-publisher

# Terminals + shell tools
        kitty
        fish
        fishPlugins.fzf-fish
        fzf
        ripgrep
        fd
        bottom
        hyfetch
        wget
        rsync
        unzip
        unrar
        p7zip
        usbutils
        pciutils
        hdparm
        dmidecode
        iproute2
        ethtool
        tcpdump
        nmap
        whois
        bind
        htop
        lsof
        strace
        sysstat
        smartmontools
        parted
        gptfdisk
        nvme-cli
        file
        psmisc
        util-linux
        cabextract
        p7zip
        unzip

# Hyprland/desktop
        waybar
        hyprpaper
        hypridle    # not a service: lock.sh runs it only while hyprlock is up
        grim
        slurp
        wl-clipboard
        playerctl
        bibata-cursors

# Secrets / VPN
        _1password-gui
        _1password-cli
        keepassxc
        mullvad-vpn
        tor-browser

# Games / launchers
        steam
        lutris
        prismlauncher
        protontricks
        winetricks
        boxflat

# Engineering
        orca-slicer     # prusa-slicer broken in nixpkgs (Dec 2026, Eigen compile error)
        kicad
    ];

# Program enables
    # Steam
    # Proton linking is broken right now. See transsonicgirl.nix for a workaround
    programs.steam = {
        enable = true;
        extraCompatPackages = [ pkgs.proton-ge-bin ];
    };

    services.mullvad-vpn.enable = true;
    hardware.openrazer.enable = true;
    hardware.openrazer.users = [ "transsonicgirl" ];
    services.tor.enable = true;
    services.tor.client.enable = true;
    services.tailscale.enable = true;
    programs.fish.enable = true;
    programs._1password.enable = true;
    programs._1password-gui.enable = true;
    programs._1password-gui.polkitPolicyOwners = [ "transsonicgirl" ];
}
