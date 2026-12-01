{
  homeManagerModules.neomutt =
    {
      lib,
      osConfig,
      pkgs,
      ...
    }:
    lib.mkIf (osConfig.tags.graphical or false) {
      programs.neomutt = {
        enable = true;
        vimKeys = true;
        settings = {
          pipe_decode = "yes";
          rfc2047_parameters = "yes";
          confirm_append = "no";
          # Mailbox lists by their label (`posteo/Sent`), not their path, which
          # is relative for the current account and a full URL for the others.
          browser_sort = "desc";
          # List every subscribed IMAP folder (subfolders too, e.g. posteo's
          # Archives.2019), not only the configured mailboxes: neomutt adds
          # them from the server whenever a mailbox there is opened.
          imap_check_subscribed = "yes";
          sort_aux = "last-date";
          sort = "threads";
          wait_key = "no";
        };
        binds = [
          {
            map = [
              "index"
              "pager"
            ];
            key = "r";
            action = "group-reply";
          }
        ];
        # Dates with the year (Jan 02 2020), except in inboxes (Jan 02): with
        # zero-inbox they hold only recent mail, and Archive all the old.
        extraConfig = ''
          folder-hook . 'set index_format="%4C %Z %[%b %d %Y] %-15.15L (%?l?%4l&%4c?) %s"'
          folder-hook '/(INBOX|Inbox)$' 'set index_format="%4C %Z %[%b %d] %-15.15L (%?l?%4l&%4c?) %s"'
        '';
        macros = [
          {
            map = [
              "index"
              "pager"
            ];
            key = "B";
            action = "|${pkgs.urlscan}/bin/urlscan\\n";
          }
        ];
      };
      home.file = {
        ".mailcap".text = ''
          text/html; ${pkgs.lynx}/bin/lynx -stdin -dump -width ''${COLUMNS:-72}; copiousoutput
          text/calendar; ${pkgs.vcal}/bin/vcal -all -; copiousoutput
          application/pdf; ${pkgs.poppler-utils}/bin/pdftotext - -; copiousoutput
        '';
        ".urlview".text = ''
          COMMAND xdg-open %s
        '';
      };
    };
  users.aforemny.modules = [
    (
      {
        config,
        lib,
        osConfig,
        pkgs,
        ...
      }:
      let
        # The IMAP URL of an account's mailbox, as neomutt spells it.
        mailbox =
          account: name:
          let
            a = config.accounts.email.accounts.${account};
          in
          "imaps://${a.userName}@${a.imap.host}:${toString a.imap.port}/${name}";
        # Mailboxes are labelled `<account>/<folder>` (the inbox just
        # `<account>`): every server has its own Drafts, Sent, …, and four
        # accounts' inboxes are INBOX or Inbox.
        named = account: map (m: m // { name = "${account}/${m.name or m.mailbox}"; });
        jump = key: url: {
          map = [
            "index"
            "pager"
          ];
          inherit key;
          action = "<change-folder>${url}<enter>";
        };
      in
      lib.mkIf (osConfig.tags.graphical or false) {
        # Without the sidebar: `y` lists the mailboxes of all accounts (with
        # their counts), `gl` the current account's folders on the server
        # (subfolders inside, e.g. posteo's `Archives.`), and `gi`/`ga` jump to
        # posteo.de's Inbox/Archive.
        programs.neomutt.macros = [
          {
            map = [
              "index"
              "pager"
            ];
            key = "gl";
            action = "<change-folder>?<toggle-mailboxes>";
          }
          (jump "gi" (mailbox "posteo.de" "Inbox"))
          (jump "ga" (mailbox "posteo.de" "Archive"))
        ];
        # One-off/occasional bulk archiving of the posteo.de INBOX into
        # Archive (zero-inbox), via IMAP UID MOVE.
        home.packages = [
          (pkgs.writers.writePython3Bin "aforemny-posteo-de-archive-inbox" { } (
            builtins.readFile ./neomutt/archive-inbox.py
          ))
        ];
        # Zero-inbox: in posteo.de's folders, `a` moves the message (`;a` the
        # tagged ones) into Archive; elsewhere it stays create-alias. Done with
        # folder-hooks rather than the account's extraConfig, which runs from
        # an account-hook: that also fires on background mailbox polling, and
        # a macro set there would stay bound after switching accounts.
        programs.neomutt.extraConfig = ''
          folder-hook . 'bind index,pager a create-alias'
          folder-hook 'imaps://aforemny@posteo\.de@posteo\.de:993/' 'macro index,pager a "<save-message>imaps://aforemny@posteo.de@posteo.de:993/Archive<enter>" "archive message"'
        '';
        # Mailboxes are read over IMAP (no local sync), so neomutt talks to the
        # servers directly and sends through their SMTP. Passwords come from
        # ~/.secrets (see user-secrets.nix).
        accounts.email.accounts = {
          "posteo.de" = {
            address = "aforemny@posteo.de";
            realName = "Alexander Foremny";
            primary = true;
            neomutt = {
              enable = true;
              mailboxType = "imap";
              mailboxName = "posteo";
              extraMailboxes = named "posteo" [
                { mailbox = "Archive"; }
                { mailbox = "Drafts"; }
                { mailbox = "Sent"; }
                { mailbox = "Trash"; }
                { mailbox = "Junk"; }
              ];
            };
            userName = "aforemny@posteo.de";
            passwordCommand = "systemd-creds --user decrypt ~/.secrets/aforemny@posteo.de.cred -";
            imap = {
              host = "posteo.de";
              port = 993;
            };
            smtp = {
              host = "posteo.de";
              port = 465;
            };
            signature = {
              showSignature = "append";
              text = ''
                Alexander Foremny
                Haltenhoffstr. 53, 30167 Hannover

                Telefon: +49 176 613 370 68
                E-Mail: aforemny@posteo.de

                UStId-Nr.:  DE309468887
              '';
            };
          };
          "foremny.me" = {
            address = "a@foremny.me";
            realName = "Alexander Foremny";
            primary = false;
            neomutt = {
              enable = true;
              mailboxType = "imap";
              mailboxName = "foremny.me";
              extraMailboxes = named "foremny.me" [
                { mailbox = "Drafts"; }
                { mailbox = "Sent"; }
                { mailbox = "Trash"; }
              ];
            };
            userName = "a@foremny.me";
            passwordCommand = "systemd-creds --user decrypt ~/.secrets/a@foremny.me.cred -";
            imap = {
              host = "mx.foremny.me";
              port = 993;
            };
            smtp = {
              host = "mx.foremny.me";
              port = 465;
            };
            signature = {
              showSignature = "append";
              text = ''
                Alexander Foremny
              '';
            };
          };
          # Internal mail on tower's Stalwart (src/stalwart.nix): only reaches
          # other Stalwart accounts. The password is an app password created
          # at https://cal.nomath.org/account.
          "nomath.org" = {
            address = "aforemny@nomath.org";
            realName = "Alexander Foremny";
            primary = false;
            neomutt = {
              enable = true;
              mailboxType = "imap";
              mailboxName = "nomath";
              extraMailboxes = named "nomath" [
                { mailbox = "Drafts"; }
                {
                  mailbox = "Sent Items";
                  name = "Sent";
                }
                {
                  mailbox = "Deleted Items";
                  name = "Trash";
                }
              ];
            };
            userName = "aforemny@nomath.org";
            passwordCommand = "systemd-creds --user decrypt ~/.secrets/aforemny@nomath.org.cred -";
            imap = {
              host = "mail1.nomath.org";
              port = 993;
            };
            smtp = {
              host = "mail1.nomath.org";
              port = 465;
            };
            # Stalwart's default folder names.
            folders = {
              inbox = "INBOX";
              drafts = "Drafts";
              sent = "Sent Items";
              trash = "Deleted Items";
            };
          };
          "applicative.systems" = {
            address = "alexander.foremny@applicative.systems";
            realName = "Alexander Foremny";
            primary = false;
            neomutt = {
              enable = true;
              mailboxType = "imap";
              # Gmail's special folders live under the `[Gmail]/` namespace and
              # are named per the mailbox language, so they cannot be spelled
              # like the other accounts'. Verified against this account's IMAP
              # LIST: it is en-GB, hence `Bin` rather than `Trash`. Re-check
              # with an IMAP LIST if the mailbox language ever changes.
              mailboxName = "applicative";
              extraMailboxes = named "applicative" [
                {
                  mailbox = "[Gmail]/Drafts";
                  name = "Drafts";
                }
                {
                  mailbox = "[Gmail]/Sent Mail";
                  name = "Sent";
                }
                {
                  mailbox = "[Gmail]/All Mail";
                  name = "All Mail";
                }
                {
                  mailbox = "[Gmail]/Bin";
                  name = "Trash";
                }
              ];
            };
            userName = "alexander.foremny@applicative.systems";
            # Google dropped password-only IMAP/SMTP for Workspace accounts in
            # 2025, so this must hold a 16-character app password (needs 2FA on
            # the account), not the login password.
            passwordCommand = "systemd-creds --user decrypt ~/.secrets/alexander.foremny@applicative.systems.cred -";
            imap = {
              host = "imap.gmail.com";
              port = 993;
            };
            smtp = {
              host = "smtp.gmail.com";
              port = 465;
            };
            folders = {
              inbox = "INBOX";
              drafts = "[Gmail]/Drafts";
              trash = "[Gmail]/Bin";
              # Gmail files every message sent through its SMTP into Sent Mail
              # on its own; letting neomutt upload a copy too (`record`) would
              # duplicate every sent message. null emits `unset record`.
              sent = null;
            };
          };
        };
      }
    )
  ];
}
