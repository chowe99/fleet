# A Windows-style KDE Plasma 6 desktop with LibreOffice, set up system-wide
# (users are generated, so there is no per-user home-manager config).
{
  lib,
  pkgs,
  ...
}: let
  # A Plasma global theme that only adds a layout; everything else falls
  # back to Breeze. Plasma runs the layout on each user's first login.
  layoutId = "codered.fleet.desktop";
  layout = pkgs.runCommand "codered-fleet-layout" {} ''
    dir=$out/share/plasma/look-and-feel/${layoutId}
    install -Dm644 ${./desktop-layout.js} $dir/contents/layouts/org.kde.plasma.desktop-layout.js
    install -Dm644 ${pkgs.writeText "metadata.json" (builtins.toJSON {
      KPackageStructure = "Plasma/LookAndFeel";
      KPlugin = {
        Id = layoutId;
        Name = "CodeRed Fleet";
        Description = "Bottom taskbar, start menu and pinned apps";
      };
    })} $dir/metadata.json
  '';

  # Microsoft's open-source stand-in for Segoe UI, the Windows interface font.
  selawik = pkgs.stdenvNoCC.mkDerivation rec {
    pname = "selawik";
    version = "1.01";
    src = pkgs.fetchzip {
      url = "https://github.com/microsoft/Selawik/releases/download/${version}/Selawik_Release.zip";
      hash = "sha256-BbjXJ8HFXrRklMOnGXyZIZeQ5Oksda4AqQXHmNqN6AQ=";
      stripRoot = false;
    };
    installPhase = "install -Dm644 *.ttf -t $out/share/fonts/truetype";
    meta.license = lib.licenses.ofl;
  };

  # Ctrl+Shift+Esc opens System Monitor, as it opens Task Manager on Windows. kglobalaccel takes
  # an app's default shortcuts from share/kglobalaccel; this copy wins over the package's own.
  taskManagerKeys = lib.hiPrio (pkgs.runCommand "fleet-task-manager-keys" {} ''
    f=share/kglobalaccel/org.kde.plasma-systemmonitor.desktop
    install -Dm644 ${pkgs.kdePackages.plasma-systemmonitor}/$f $out/$f
    sed -i 's/^X-KDE-Shortcuts=.*/X-KDE-Shortcuts=Ctrl+Shift+Esc,Meta+Esc/' $out/$f
  '');

  # Where everything is, for people coming from Windows. Pinned in the start menu (desktop-layout.js).
  guide = pkgs.makeDesktopItem {
    name = "fleet-getting-started";
    desktopName = "Getting Started";
    comment = "Where everything is, coming from Windows";
    icon = "help-about";
    exec = "xdg-open ${./getting-started.html}";
    categories = ["Utility"];
  };
in {
  imports = [./hardening.nix];

  services.desktopManager.plasma6.enable = true;
  services.displayManager.sddm.enable = true;
  networking.networkmanager.enable = true;
  services.printing.enable = true;

  environment.systemPackages = [
    layout
    taskManagerKeys
    guide
    pkgs.chromium
    pkgs.xdg-utils
    pkgs.libreoffice-qt
    pkgs.hunspellDicts.en_AU
  ];
  environment.etc."xdg/kdeglobals".text = ''
    [KDE]
    LookAndFeelPackage=${layoutId}
  '';

  programs.firefox = {
    enable = true;
    # Opens straight to the page asked for: no welcome or what's-new tab, no data-reporting
    # banner, no default-browser question.
    policies = {
      OverrideFirstRunPage = "";
      OverridePostUpdatePage = "";
      DisableTelemetry = true;
      DisableFirefoxStudies = true;
      DontCheckDefaultBrowser = true;
    };
    preferences = {
      "spellchecker.dictionary_path" = "/run/current-system/sw/share/hunspell";
      "spellchecker.dictionary" = "en-AU";
    };
  };

  # Files open in the app the guide names, not whichever browser claims the type.
  xdg.mime.defaultApplications =
    lib.genAttrs ["text/html" "x-scheme-handler/http" "x-scheme-handler/https"] (_: "firefox.desktop")
    // lib.genAttrs ["application/pdf"] (_: "org.kde.okular.desktop")
    // lib.genAttrs (map (t: "image/" + t) ["jpeg" "png" "gif" "webp" "bmp" "tiff"]) (_: "org.kde.gwenview.desktop")
    // lib.genAttrs ["application/zip"] (_: "org.kde.ark.desktop");

  # Metric-compatible stand-ins so Office documents keep their layout. fontconfig already maps
  # Calibri, Cambria, Arial, Times New Roman and Courier New to these; Segoe UI and Consolas it doesn't.
  fonts.packages = [pkgs.liberation_ttf pkgs.carlito pkgs.caladea selawik];
  fonts.fontconfig.localConf = ''
    <?xml version="1.0"?>
    <!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
    <fontconfig>
      <alias binding="same"><family>Segoe UI</family><accept><family>Selawik</family></accept></alias>
      <alias binding="same"><family>Consolas</family><accept><family>Liberation Mono</family></accept></alias>
    </fontconfig>
  '';

  i18n.defaultLocale = lib.mkDefault "en_AU.UTF-8";
  time.timeZone = lib.mkDefault "Australia/Perth";
}
