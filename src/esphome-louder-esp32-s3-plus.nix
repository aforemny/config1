{
  lib,
  pkgs,
  sources,
  ...
}:
let
  # ESPHome firmware for the Sonocotta Louder ESP32-S3 Plus (ESP32-S3 N8R8,
  # TAS5825M amp), a Music Assistant player (src/music-assistant.nix):
  #
  #   nix-build -A config.packages.louder-esp32-s3-plus   (or nix build .#louder-esp32-s3-plus)
  #   nix-build -A config.packages.louder-esp32-s3-plus-usb-audio
  #
  # The config is Sonocotta's recommended Sendspin one
  # (firmware/esphome/7-louder-esp32-plus/louder-esp32-s3-plus-idf-sendspin.yaml),
  # assembled from their packages at a pinned commit. Music Assistant drives it
  # over Sendspin; the second media player (speaker_source) is what Home
  # Assistant sees and plays announcements on.
  #
  # The -usb-audio variant is also a USB sound card: plugged into a computer,
  # it enumerates as a 48 kHz stereo USB speaker, mixed with the media players
  # (the `usb_audio` component of the louder-esp32-pro pin). That takes the
  # USB port from the serial console: the serial log goes to UART0 instead.
  # Both variants share the device name, so a board switches between them by
  # an OTA update and stays the same device to Home Assistant.
  #
  # The result holds firmware.factory.bin, firmware.ota.bin and the config.
  # Flash the first time over USB (default port /dev/ttyACM0; hold IO0 while
  # plugging in if the board is not detected -- always for the -usb-audio
  # variant, whose USB is not a serial port), and update later over the air:
  #   result/bin/flash-louder-esp32s3-plus [PORT|IP]
  # Watch its log (over USB from boot on, or over the network) with
  #   result/bin/debug-louder-esp32s3-plus [PORT|IP]
  #
  # No secrets are compiled in, as the firmware lands in the world-readable
  # store: Wi-Fi is provisioned on the device, through the captive portal of
  # the "louder-esp32s3-plus-XXXXXX" access point it opens while unconfigured, and kept
  # in its NVS across OTA updates. (Not Improv: ESPHome fetches its library
  # from the PlatformIO registry, which refuses these downloads.) The native
  # API (6053) is encrypted with a key Home Assistant provisions (see `api`);
  # OTA is passwordless, i.e. trusted to the LAN.
  #
  # ESPHome (since 2026.7) builds with a native ESP-IDF toolchain that it
  # downloads itself: the IDF, Espressif's prebuilt -- dynamically linked --
  # compilers, a pip venv and IDF components. So the whole compile runs in a
  # buildFHSEnv inside a fixed-output derivation, whose output is just the two
  # images (`firmware`; the flash script is added outside, as a fixed-output
  # derivation must not reference the store). ESPHome's build timestamp is pinned to SOURCE_DATE_EPOCH, making
  # the images reproducible. The derivation name carries a hash of the config
  # and ESPHome, so any change to them fails the (then stale) outputHash
  # instead of silently reusing the old firmware: re-pin it from the error.
  name = "louder-esp32s3-plus";

  sonocotta = pkgs.fetchFromGitHub {
    owner = "sonocotta";
    repo = "esp32-audio-dock";
    rev = "57fa1c36fe55130e1fc65a52fe0f5c9d4b1022be";
    hash = "sha256-77m6UIJx/BSa4GUIWbXFrNItsR7fTkWMGX5/FzLLhns=";
  };
  tas58xx = pkgs.fetchFromGitHub {
    owner = "mrtoy-me";
    repo = "esphome-tas58xx";
    rev = "89f29cfd687200e908a6459404abfbb513adb17d";
    hash = "sha256-UFiBRTuZEIHw/q+hvQr77hfk5/yMpn97QUf48Z3rUq8=";
  };

  esphome = pkgs.esphome.overridePythonAttrs (old: {
    postPatch = (old.postPatch or "") + ''
      substituteInPlace esphome/writer.py \
        --replace-fail 'build_time = int(time.time())' \
          'build_time = int(os.environ.get("SOURCE_DATE_EPOCH") or time.time())'
    '';
    doCheck = false;
  });

  esphome-fhs = pkgs.buildFHSEnv {
    name = "esphome";
    targetPkgs =
      p: with p; [
        esphome
        git
        zlib
        libusb1
        ncurses
        stdenv.cc.cc.lib
      ];
    runScript = "esphome";
  };

  # Sonocotta's Sendspin config, without the W5500 Ethernet module (optional
  # on this board) and with Wi-Fi provisioned on the device (see above). Their
  # remote packages become local includes of the pinned checkout, copied into
  # the build directory (see buildPhase). With `usbAudio`, the I2S buffer is
  # cut from Sonocotta's 100ms, as it is most of USB audio's latency (with
  # usb_audio's 4 ms FIFO and its 20 ms mixer input).
  config =
    usbAudio:
    pkgs.writeText "${name}.yaml" ''
      substitutions:
        name: ${name}
        friendly_name: Louder-ESP32-S3-Plus
        task_stack_in_psram: "true"
        ${lib.optionalString usbAudio "audio_buffer_duration: 40ms"}
        sendspin_firmware_version: "${builtins.substring 0 7 sonocotta.rev}"

        i2s_lrclk_pin: GPIO15
        i2s_bclk_pin: GPIO14
        i2s_dout_pin: GPIO16

        tas58xx_variant: TAS5825M
        tas58xx_enable_pin: GPIO17
        # A single speaker, on the left output: play the mono downmix there
        # rather than the left channel alone. (Saved as the "_Mixer Mode"
        # select's default; a choice made at runtime overrides it.)
        tas58xx_mixer_mode: MONO
        # Fed from 19 V: BD mode can't sustain full power there without
        # cooling, so switch the more efficient way, for slightly more THD.
        tas58xx_modulation: 1SPW_MODE
        i2c_sda_pin: GPIO8
        i2c_scl_pin: GPIO9

        rgb_led_pin: GPIO21
        ir_rx_pin: GPIO07

      esphome:
        name: ''${name}
        friendly_name: ''${friendly_name}
        # One firmware for every board: each gets its own hostname, access
        # point and Home Assistant device, louder-esp32s3-plus-<last 3 MAC
        # bytes>.
        name_add_mac_suffix: true

      esp32:
        variant: ESP32S3
        flash_size: 8MB
        flash_mode: dio
        cpu_frequency: 240MHz
        framework:
          type: esp-idf
          version: recommended
          advanced:
            flash_chip: generic
          sdkconfig_options:
            CONFIG_ESP32S3_DATA_CACHE_64KB: "y"
            CONFIG_ESP32S3_DATA_CACHE_LINE_64B: "y"
            CONFIG_ESP32S3_INSTRUCTION_CACHE_32KB: "y"
            CONFIG_SPIRAM_RODATA: "y"
            CONFIG_SPIRAM_FETCH_INSTRUCTIONS: "y"
            CONFIG_BT_ALLOCATION_FROM_SPIRAM_FIRST: "y"
            CONFIG_BT_BLE_DYNAMIC_ENV_MEMORY: "y"
            CONFIG_MBEDTLS_EXTERNAL_MEM_ALLOC: "y"
            CONFIG_MBEDTLS_SSL_PROTO_TLS1_3: "y"

      logger:
        level: DEBUG
        initial_level: INFO

      api:
        # Used by Music Assistant (Sendspin) alone, no Home Assistant client
        # may ever connect.
        reboot_timeout: 0s
        # Encrypted, without a key compiled in: the device boots unprovisioned,
        # Home Assistant generates a key when adding it and hands it over, and
        # the device stores it and from then on refuses plaintext. Only a
        # factory reset (re-flashing over USB) clears it.
        encryption: {}

      ota:
        - platform: esphome
          id: ota_esphome

      wifi:
        ap: {}
      captive_portal:

      psram:
        mode: octal
        speed: 80MHz
        ignore_not_found: false

      network:
        enable_ipv6: true

      packages:
        dac: !include packages/dac-tas58xx.yaml
        audio: !include packages/audio.yaml
        sendspin: !include packages/sendspin.yaml
        external_dac: !include packages/sendspin-audio-addon-external-dac.yaml
        dac_enable: !include packages/sendspin-addon-dac-enable.yaml
        tas58xx: !include packages/sendspin-addon-tas58xx.yaml
        light: !include packages/light.yaml
        ir: !include packages/ir-receiver.yaml
        monitoring: !include packages/monitoring.yaml
        monitoring_wifi: !include packages/monitoring-wifi.yaml
        ${lib.optionalString usbAudio "usb_audio: !include packages/usb-audio.yaml"}
      ${lib.optionalString usbAudio ''
        # USB audio plays at the media player's volume too, which only Music
        # Assistant sets: open it fully, so the host's volume alone decides.
        # (Appended to usb-audio.yaml's on_start.)
        usb_audio:
          on_start:
            - media_player.volume_set:
                id: external_media_player
                volume: 100%
        external_components:
          - source:
              type: local
              path: components
            components: [usb_audio]
      ''}
    '';

  # The firmware with its flash and debug scripts and its config.
  louder =
    { usbAudio, outputHash }:
    let
      # The config with everything it includes, all by relative paths: the
      # pinned packages, the external components, and the TAS58xx boot sound. It
      # is compiled into the firmware and also ships next to it, as `esphome
      # upload` and `esphome logs` read the config before talking to the device.
      configDir = pkgs.runCommand "${name}-config" { } ''
        mkdir $out
        cp -r --no-preserve=mode ${sonocotta}/firmware/esphome/packages $out/packages
        cp -r --no-preserve=mode ${tas58xx}/components $out/components
        ${lib.optionalString usbAudio ''
          cp -r --no-preserve=mode ${sources.louder-esp32-pro}/components/usb_audio $out/components/
          cp ${sources.louder-esp32-pro}/packages/usb-audio.yaml $out/packages/
        ''}
        cp ${config usbAudio} $out/${name}.yaml
        substituteInPlace $out/packages/dac-tas58xx.yaml \
          --replace-fail 'github://mrtoy-me/esphome-tas58xx@''${tas58xx_branch}' components \
          --replace-fail 'refresh: 48h' ""
        substituteInPlace $out/packages/sendspin-addon-tas58xx.yaml \
          --replace-fail 'https://github.com/mrtoy-me/esphome-tas58xx/raw/main/components/tas58xx/silent_boot.flac' \
            components/tas58xx/silent_boot.flac
      '';

      configHash = builtins.substring 0 8 (builtins.hashString "sha256" "${configDir} ${esphome-fhs}");
      firmware = pkgs.stdenvNoCC.mkDerivation {
        name = "${name}-firmware-${configHash}";
        dontUnpack = true;
        nativeBuildInputs = [
          esphome-fhs
          pkgs.cacert
        ];

        SSL_CERT_FILE = "${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt";
        GIT_SSL_CAINFO = "${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt";
        SOURCE_DATE_EPOCH = 315532800; # 1980-01-01, as for nixpkgs' zip timestamps
        IDF_CCACHE_ENABLE = 0;

        # Compiled from a copy of the config: a fixed-output derivation must not
        # reference the store, which the build would pick up (in paths compiled
        # in) from a config read in place.
        buildPhase = ''
          runHook preBuild
          export HOME=$NIX_BUILD_TOP/home
          export ESPHOME_ESP_IDF_PREFIX=$NIX_BUILD_TOP/idf
          export ESPHOME_DATA_DIR=$NIX_BUILD_TOP/data
          cd $NIX_BUILD_TOP
          mkdir -p home
          cp -r --no-preserve=mode ${configDir}/. .
          esphome compile ${name}.yaml
          runHook postBuild
        '';

        installPhase = ''
          runHook preInstall
          install -Dm444 -t $out \
            data/build/${name}/build/firmware.factory.bin \
            data/build/${name}/build/firmware.ota.bin
          runHook postInstall
        '';

        outputHashMode = "recursive";
        outputHashAlgo = "sha256";
        inherit outputHash;
      };

      # Both take the device as their argument: a serial port (default
      # /dev/ttyACM0) or the speaker's IP address/hostname. ESPHome wants a
      # writable data directory next to the (read-only) config.
      esphomeScript =
        command: text:
        pkgs.writeShellApplication {
          name = "${command}-${name}";
          runtimeInputs = [ esphome ];
          text = ''
            device=''${1:-/dev/ttyACM0}
            ESPHOME_DATA_DIR=$(mktemp -d)
            export ESPHOME_DATA_DIR
            trap 'rm -rf "$ESPHOME_DATA_DIR"' EXIT
          ''
          + text;
        };

      # Over USB, the factory image: bootloader, partition table and app from
      # 0x0, padding the gaps between them -- which resets the NVS partition
      # (Wi-Fi, the API key, settings) as well. Over the network, the app alone
      # (OTA, port 3232).
      flash = esphomeScript "flash" ''
        case $device in
          /dev/*) image=${firmware}/firmware.factory.bin ;;
          *) image=${firmware}/firmware.ota.bin ;;
        esac
        esphome upload ${configDir}/${name}.yaml --device "$device" --file "$image"
      '';

      # The device log: over USB from boot on (press RESET to watch it boot; not
      # with `usbAudio`, whose serial log goes to UART0), or over the network
      # through the native API -- the latter only until Home Assistant provisions
      # the API key (see `api`), which this config lacks; then it is in Home
      # Assistant (the device's Logs).
      debug = esphomeScript "debug" ''
        esphome logs ${configDir}/${name}.yaml --device "$device"
      '';
    in
    pkgs.symlinkJoin {
      name = "${name}-firmware";
      paths = [
        firmware
        flash
        debug
        (pkgs.linkFarm "${name}-config" { config = configDir; })
      ];
    };
in
{
  packages = lib.mkIf (pkgs.stdenv.hostPlatform.system == "x86_64-linux") {
    louder-esp32-s3-plus = louder {
      usbAudio = false;
      outputHash = "sha256-T++G3WdWsl2BZ3Ca9sCAI/+p87NlenlbN7d8N/ny2m4=";
    };
    louder-esp32-s3-plus-usb-audio = louder {
      usbAudio = true;
      outputHash = "sha256-+jXDF8NymD24DAHZ4Ayn2sCcGKvH9Xx+zz43+sYW914=";
    };
  };
}
