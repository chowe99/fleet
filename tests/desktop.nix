# Acceptance test: the Windows-familiar extras on the desktop. Office and Windows fonts resolve to
# metric-compatible stand-ins, Chromium runs next to Firefox (and a school locks it like Firefox),
# Windows shortcuts open the matching tools, and the getting-started guide is in the start menu.
# Run: nix build .#checks.x86_64-linux.desktop -L   (screenshots in result/)
{
  self,
  pkgs,
}: let
  # The school profile gives Chromium the same lockdown and homepage as Firefox (evaluated, no VM).
  school =
    (self.lib.mkFleet {
      groups.lab.profile = "school";
      settings = builtins.fromJSON (builtins.readFile ./fixtures/fleet-settings.json);
    }).lab.config.programs.chromium;
in
  assert school.enable;
  assert school.homepageLocation == "https://portal.school.example/";
  assert school.extraOpts.RestoreOnStartupURLs == ["https://portal.school.example/"];
  assert school.extraOpts.IncognitoModeAvailability == 1;
  assert school.extraOpts.BrowserGuestModeEnabled == false;
  assert school.extraOpts.ExtensionInstallBlocklist == ["*"];
  assert builtins.elem "chrome://flags" school.extraOpts.URLBlocklist;
    pkgs.testers.runNixOSTest {
      name = "desktop";
      enableOCR = true;

      nodes.machine = {
        imports = [self.nixosModules.desktop];
        virtualisation.memorySize = 4096;
        virtualisation.cores = 2;
        users.users.alice.isNormalUser = true;
        services.displayManager.autoLogin = {
          enable = true;
          user = "alice";
        };
        # Test-only: on a slow host the screen must not dim, switch off or lock while OCR reads it.
        environment.etc."xdg/powerdevilrc".text = ''
          [AC][Display]
          DimDisplayWhenIdle=false
          TurnOffDisplayWhenIdle=false
        '';
        environment.etc."xdg/kscreenlockerrc".text = ''
          [Daemon]
          Autolock=false
        '';
      };

      testScript = ''
        import time

        machine.wait_for_unit("multi-user.target")

        with subtest("Office and Windows fonts resolve to metric-compatible stand-ins"):
            for asked, want in [
                ("Segoe UI", "Selawik"),
                ("Calibri", "Carlito"),
                ("Cambria", "Caladea"),
                ("Arial", "Liberation Sans"),
                ("Times New Roman", "Liberation Serif"),
                ("Courier New", "Liberation Mono"),
                ("Consolas", "Liberation Mono"),
            ]:
                got = machine.succeed(f"fc-match -f '%{{family}}' '{asked}'")
                assert want in got, f"{asked} -> {got!r}, expected {want}"

        with subtest("the getting-started guide is a start-menu entry, and the apps it names exist"):
            entry = "/run/current-system/sw/share/applications/fleet-getting-started.desktop"
            machine.succeed(f"grep -qx 'Name=Getting Started' {entry}")
            page = machine.succeed(f"sed -n 's|^Exec=.* ||p' {entry}").strip()
            machine.succeed(f"grep -q 'Ctrl.*Shift.*Esc' {page}")
            machine.succeed(
                "command -v firefox chromium soffice dolphin spectacle plasma-systemmonitor "
                "kwrite okular gwenview ark systemsettings"
            )

        machine.wait_until_succeeds("pgrep -u alice plasmashell", timeout=300)
        machine.sleep(20)

        with subtest("Chromium runs, under the hardened kernel settings"):
            dom = machine.succeed(
                "su - alice -c \"timeout 120 chromium --headless=new --no-first-run --disable-gpu "
                "--dump-dom 'data:text/html,<p>chromium-ok</p>'\""
            )
            assert "chromium-ok" in dom, dom

        with subtest("the guide is pinned in the start menu and opens in Firefox"):
            machine.send_key("meta_l")
            machine.wait_for_text("Getting")
            machine.screenshot("start-menu")
            machine.send_chars("Getting Started")
            machine.sleep(3)
            machine.send_key("ret")
            machine.wait_until_succeeds("pgrep -u alice firefox", timeout=60)
            machine.wait_for_text("Where your apps")
            machine.screenshot("guide")
            # Only the guide: no first-run tab next to it, no data-reporting banner over it.
            screen = machine.get_screen_text()
            for unwanted in ("Problem loading", "sends some data"):
                assert unwanted not in screen, f"{unwanted!r} on screen: {screen}"
            machine.succeed("pkill -u alice firefox")

        def opens(keys, proc):
            deadline = time.time() + 120
            while time.time() < deadline:
                machine.send_key(keys)
                rc, _ = machine.execute(f"timeout 10 sh -c 'until pgrep -u alice -f {proc}; do sleep 1; done'")
                if rc == 0:
                    return
            raise Exception(f"{keys} did not start {proc}")

        with subtest("Windows shortcuts open the matching tools"):
            opens("ctrl-shift-esc", "plasma-systemmonitor")
            machine.screenshot("task-manager")
            machine.succeed("pkill -u alice -f plasma-systemmonitor")
            opens("meta_l-e", "dolphin")
            machine.succeed("pkill -u alice -f dolphin")
            opens("meta_l-shift-s", "spectacle")
            machine.succeed("pkill -u alice -f spectacle")
            machine.send_key("meta_l-l")
            machine.wait_until_succeeds(
                "loginctl show-session $(loginctl show-user alice -p Display --value) -p LockedHint --value | grep -qx yes",
                timeout=60,
            )

        with subtest("the guide's other shortcuts are the session's"):
            keys = machine.succeed("cat /home/alice/.config/kglobalshortcutsrc")
            for line in [
                "Show Desktop=Meta+D,",
                "Window Quick Tile Left=Meta+Left,",
                "Window Quick Tile Right=Meta+Right,",
                "show-on-mouse-pos=Meta+V,",
                "Lock Session=Meta+L",
            ]:
                assert line in keys, f"no {line!r} in kglobalshortcutsrc"
            machine.succeed("grep -qx 'X-KDE-Shortcuts=Meta+[.],.*' /run/current-system/sw/share/kglobalaccel/org.kde.plasma.emojier.desktop")
      '';
    }
