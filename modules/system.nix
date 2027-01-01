# SYSTEM.NIX
# System-level config items
{ pkgs, config, lib, ... }:
let
    # Dialogs for ssh/ssh-agent. OpenSSH sets SSH_ASKPASS_PROMPT to say which kind it
    # wants; a confirmation is answered by exit status alone.
    sshAskpass = pkgs.writeShellApplication {
        name = "ssh-askpass-zenity";
        runtimeInputs = [ pkgs.zenity ];
        text = ''
            case "''${SSH_ASKPASS_PROMPT:-}" in
                confirm)
                    # Deny is the default button, so a stray Enter can't approve;
                    # the timeout also counts as a denial.
                    exec zenity --question --no-markup --default-cancel --timeout=60 \
                        --title="SSH key request" --ok-label=Allow --cancel-label=Deny \
                        --text="''${1:-Allow use of SSH key?}" ;;
                none)
                    exec zenity --info --no-markup --title="SSH" --text="''${1:-}" ;;
                *)
                    exec zenity --entry --hide-text --title="SSH" --text="''${1:-Passphrase:}" ;;
            esac
        '';
    };
in
{
    # User permissions & setup
    users.users.transsonicgirl = {
        isNormalUser = true;
        description = "transsonicgirl";
        extraGroups = [ "wheel" "networkmanager" "video" "audio" "input" "dialout" "plugdev" ];
        shell = pkgs.fish;
        openssh.authorizedKeys.keys = [ "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIORo1J0nR0C8Fu274GaY/FUccDKFo2lQYFhlbqckplvR transsonicgirl@morpheus" "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILZ9bE92r7V/d24g2mVRZv+BCQNJShaKbJlkN3rEMOMa itemboxes2004@gmail.com" "sk-ssh-ed25519@openssh.com AAAAGnNrLXNzaC1lZDI1NTE5QG9wZW5zc2guY29tAAAAIGz3zo0OqaByroA/nWjm5ULhCRKSt/KS9ZlRnf1urq+IAAAABHNzaDo= transsonicgirl yubikey" ];
    };

    # Kernel modules
    boot.extraModulePackages = [ config.boot.kernelPackages.v4l2loopback ];
    boot.kernelModules = [ "v4l2loopback" ];

    # Locale
    time.timeZone = "America/Los_Angeles";
    i18n.defaultLocale = "en_US.UTF-8";
    console.keyMap = "us";

    # System services
    services.printing.enable = true;
    services.printing.drivers = [ pkgs.brlaser ];
    services.flatpak.enable = true;
    services.cron.enable = true;
    networking.networkmanager.enable = true;
    services.openssh = {
        enable = true;
        settings.PasswordAuthentication = false;
        settings.PermitRootLogin = "no";
    };

    # Agent for the passphrase key when the YubiKey isn't around. Load it with
    # `ssh-add -c` to get an Allow/Deny dialog on each use.
    programs.ssh = {
        startAgent = true;
        enableAskPassword = true;
        askPassword = lib.getExe sshAskpass;
    };
    security.rtkit.enable = true;
    services.pulseaudio.enable = false;
    services.pipewire = {
      enable = true;
      alsa.enable = true;
      alsa.support32Bit = true;
      pulse.enable = true;
      wireplumber.enable = true;
    };
    
    services.udev.packages = [
        pkgs.boxflat

        # The Moonlander's System Control interface advertises a hat switch, so
        # the input_id builtin tags it ID_INPUT_JOYSTICK and it enumerates as a
        # DirectInput joystick -- landing a keyboard ahead of the MOZA wheel in
        # the device order games walk. Untag it.
        #
        # Ordering matters: this has to run after 60-input-id.rules (which sets
        # the tag) but before 60-persistent-input.rules and 60-steam-input.rules,
        # both of which consume it. A "60-m" prefix sorts between them;
        # services.udev.extraRules lands in 99-local.rules, which is too late.
        (pkgs.writeTextFile {
            name = "moonlander-nojoystick-udev-rules";
            destination = "/lib/udev/rules.d/60-moonlander-nojoystick.rules";
            text = ''
                SUBSYSTEM=="input", ATTRS{idVendor}=="3297", ATTRS{idProduct}=="1972", ENV{ID_INPUT_JOYSTICK}=="1", ENV{ID_INPUT_JOYSTICK}=""
            '';
        })
    ];

    # Environment vars
    environment.sessionVariables = {
        STEAM_EXTRA_COMPAT_TOOLS_PATHS = "${pkgs.proton-ge-bin}";
        EDITOR = "nvim";
    };

    # Fonts
    fonts.packages = with pkgs; [
        ioskeley-mono   # pkgs/ioskeley-mono, the default monospace font
        nerd-fonts.jetbrains-mono
        nerd-fonts.fira-code
        nerd-fonts.symbols-only
        noto-fonts
        noto-fonts-cjk-sans
        noto-fonts-color-emoji
        font-awesome
    ];
    # Anything asking fontconfig for "monospace" gets Ioskeley Mono
    fonts.fontconfig.defaultFonts.monospace = [ "IoskeleyMono Nerd Font Mono" ];

    # ZSA keyboard udev rules
    services.udev.extraRules = ''
        # Rules for Oryx web flashing and live training
        KERNEL=="hidraw*", ATTRS{idVendor}=="16c0", MODE="0664", GROUP="plugdev"
        KERNEL=="hidraw*", ATTRS{idVendor}=="3297", MODE="0664", GROUP="plugdev"

        # Legacy rules for live training over webusb (Not needed for firmware v21+)
          # Rule for all ZSA keyboards
          SUBSYSTEM=="usb", ATTR{idVendor}=="3297", GROUP="plugdev"
          # Rule for the Moonlander
          SUBSYSTEM=="usb", ATTR{idVendor}=="3297", ATTR{idProduct}=="1969", GROUP="plugdev"
          # Rule for the Ergodox EZ
          SUBSYSTEM=="usb", ATTR{idVendor}=="feed", ATTR{idProduct}=="1307", GROUP="plugdev"
          # Rule for the Planck EZ
          SUBSYSTEM=="usb", ATTR{idVendor}=="feed", ATTR{idProduct}=="6060", GROUP="plugdev"

        # Wally Flashing rules for the Ergodox EZ
        ATTRS{idVendor}=="16c0", ATTRS{idProduct}=="04[789B]?", ENV{ID_MM_DEVICE_IGNORE}="1"
        ATTRS{idVendor}=="16c0", ATTRS{idProduct}=="04[789A]?", ENV{MTP_NO_PROBE}="1"
        SUBSYSTEMS=="usb", ATTRS{idVendor}=="16c0", ATTRS{idProduct}=="04[789ABCD]?", MODE:="0666"
        KERNEL=="ttyACM*", ATTRS{idVendor}=="16c0", ATTRS{idProduct}=="04[789B]?", MODE:="0666"

        # Keymapp / Wally Flashing rules for the Moonlander and Planck EZ
        SUBSYSTEMS=="usb", ATTRS{idVendor}=="0483", ATTRS{idProduct}=="df11", MODE:="0666", SYMLINK+="stm32_dfu"
        # Keymapp Flashing rules for the Voyager
        SUBSYSTEMS=="usb", ATTRS{idVendor}=="3297", MODE:="0666", SYMLINK+="ignition_dfu"
        '';
}
