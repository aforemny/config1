{
  # LDAP authentication for Jellyfin against the local lldap, with Keycloak kept
  # authoritative over the directory. This replaces the retired Keycloak OIDC
  # SSO plugin: Jellyfin no longer speaks OIDC at all, users sign in with the
  # native login form, and their credentials are checked directly against lldap.
  #
  # Two halves share this file:
  #
  #   * Keycloak side (declarative via the declarative-runtime pairing): the
  #     `nomath` realm and the managed user accounts. Keycloak remains the single
  #     source of truth for who exists and what their password is; the WRITABLE
  #     lldap federation (src/ldap.nix, sync_registrations = true) writes each
  #     account -- and the password the user sets during onboarding -- through
  #     to lldap, so lldap is the directory every consumer (Jellyfin)
  #     authenticates against. No Jellyfin OIDC client or role/group scaffolding
  #     is defined anymore; Jellyfin authorization is handled on the Jellyfin
  #     side (see EnableAllFolders below), not via Keycloak realm roles.
  #
  #   * Jellyfin side (no NixOS/Terraform surface exists): the official
  #     `jellyfin/jellyfin-plugin-ldapauth` ("LDAP Authentication") v24
  #     (targetAbi 12.0) is unpacked from its signed release and installed
  #     into the plugin dir, and its config XML (`LDAP-Auth.xml` -- Jellyfin
  #     derives the name from the LDAP-Auth.dll assembly) is rendered from the
  #     shared lldap admin password (the search/bind account). The plugin binds
  #     as that account to locate the user, then re-binds as the user with the
  #     entered password to verify it.
  #
  #     The plugin's config is the single source of truth and is re-rendered
  #     authoritatively on every start. It keeps one piece of runtime state --
  #     the LdapUsers link table (lldap uid <-> Jellyfin user id) -- but that is
  #     a rebuildable cache: on login the plugin falls back to matching by
  #     username when the link is absent, so wiping it every start is non-fatal
  #     and preserves watch state. Existing Jellyfin accounts are matched by
  #     username (LdapUsernameAttribute = uid == the OIDC preferred_username), so
  #     accounts the old SSO plugin created keep their libraries and history.
  #
  # MIGRATION: accounts the OIDC plugin provisioned carry its
  # AuthenticationProviderId. LDAP-Auth only adopts accounts whose provider is
  # already its own, so without intervention the login form would try to
  # auto-create a duplicate and fail. preStart repoints those accounts' provider
  # to LDAP-Auth (idempotent, best-effort) so LDAP login claims them in place.
  systems.tower.modules = [
    (
      {
        config,
        lib,
        pkgs,
        ...
      }:
      let
        realm = "nomath";
        dataDir = config.services.jellyfin.dataDir;
        configDir = config.services.jellyfin.configDir;

        # lldap coordinates (mirror src/ldap.nix). Jellyfin talks to lldap's
        # loopback LDAP listener in plaintext -- same trust boundary Keycloak's
        # federation already uses (ldap://127.0.0.1:3890).
        baseDn = "dc=nomath,dc=org";
        usersDn = "ou=people,${baseDn}";
        adminDn = "uid=admin,${usersDn}";
        ldapPort = 3890;
        # Search/bind account: the lldap admin. Its password already backs the
        # realm SMTP below and Keycloak's federation, so no new secret is minted.
        adminPasswordFile = config.age.secrets.lldap-admin-password.path;

        # IAuthenticationProvider FullNames. The OIDC value is what the retired
        # plugin stamped onto the accounts it created (UserSyncService.cs); the
        # LDAP value is what LDAP-Auth expects to own (GetType().FullName).
        oidcProvider = "Jellyfin.Plugin.OIDC.Auth.OidcAuthProvider";
        ldapProvider = "Jellyfin.Plugin.LDAP_Auth.LdapAuthenticationProviderPlugin";

        # Jellyfin names a BasePlugin<T> config file after the plugin assembly
        # (Path.ChangeExtension(AssemblyFileName, ".xml")); the release DLL is
        # LDAP-Auth.dll, so the file must be exactly this.
        pluginConfigFile = "LDAP-Auth.xml";

        # LDAP-Auth's plugin guid (meta.json), used to find stray copies.
        ldapGuid = "958aad66-3784-4d2a-b89a-a7b6fab6e25c";

        # Jellyfin administrators, by lldap uid. Fed to the plugin's admin
        # filter, which it re-evaluates on every login and syncs onto the
        # account's IsAdministrator flag -- so removing a name here demotes
        # that user on their next sign-in.
        admins = [ "aforemny" ];

        # ABI-matched release (targetAbi 12.0.0.0, for Jellyfin 12.x). Bump it
        # together with Jellyfin: a plugin built for an older ABI fails at
        # runtime. The official zip carries LDAP-Auth.dll, its
        # Novell.Directory.Ldap runtime dep, and meta.json at the zip root,
        # hence stripRoot = false.
        ldapPlugin = pkgs.fetchzip {
          url = "https://github.com/jellyfin/jellyfin-plugin-ldapauth/releases/download/v24/ldap-authentication_24.0.0.0.zip";
          hash = "sha256-yiyoLahv+tzNWB4JVPoC4fxl+gj8IoYVXv0bi2FGlmM=";
          stripRoot = false;
        };

        # Plugin config seed. Element names/order mirror
        # Jellyfin.Plugin.LDAP_Auth.Config.PluginConfiguration. The bind password
        # is a placeholder substituted at runtime so it never enters the
        # world-readable store.
        #
        #   LdapSearchFilter ANDs with the entered-username match, so it gates
        #   *who may sign in*: any lldap person except the admin bind account
        #   (which is a service credential, and whose name would also collide
        #   with Jellyfin's local `admin`). Since Keycloak is the only writer of
        #   lldap accounts, this effectively means "a Keycloak-managed user".
        #   LdapUsernameAttribute = uid keeps the Jellyfin username equal to the
        #   OIDC preferred_username so pre-existing accounts are matched in place.
        #   EnableAllFolders grants library access on creation (parity with the
        #   old jellyfin-user role mapping). AllowPassChange stays false: lldap
        #   passwords are owned by Keycloak's onboarding flow, not Jellyfin.
        ldapConfigTemplate = pkgs.writeText pluginConfigFile ''
          <?xml version="1.0" encoding="utf-8"?>
          <PluginConfiguration xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:xsd="http://www.w3.org/2001/XMLSchema">
            <LdapUsers />
            <LdapServer>127.0.0.1</LdapServer>
            <LdapPort>${toString ldapPort}</LdapPort>
            <UseSsl>false</UseSsl>
            <UseStartTls>false</UseStartTls>
            <SkipSslVerify>false</SkipSslVerify>
            <LdapBindUser>${adminDn}</LdapBindUser>
            <LdapBindPassword>@LDAP_BIND_PW@</LdapBindPassword>
            <LdapBaseDn>${usersDn}</LdapBaseDn>
            <LdapSearchFilter>(&amp;(objectClass=person)(!(uid=admin)))</LdapSearchFilter>
            <LdapAdminBaseDn></LdapAdminBaseDn>
            <LdapAdminFilter>(|${lib.concatMapStrings (uid: "(uid=${uid})") admins})</LdapAdminFilter>
            <EnableLdapAdminFilterMemberUid>false</EnableLdapAdminFilterMemberUid>
            <LdapSearchAttributes>uid, mail</LdapSearchAttributes>
            <LdapClientCertPath></LdapClientCertPath>
            <LdapClientKeyPath></LdapClientKeyPath>
            <LdapRootCaPath></LdapRootCaPath>
            <CreateUsersFromLdap>true</CreateUsersFromLdap>
            <AllowPassChange>false</AllowPassChange>
            <LdapUidAttribute>uid</LdapUidAttribute>
            <LdapUsernameAttribute>uid</LdapUsernameAttribute>
            <LdapPasswordAttribute>userPassword</LdapPasswordAttribute>
            <EnableLdapProfileImageSync>false</EnableLdapProfileImageSync>
            <RemoveImagesNotInLdap>false</RemoveImagesNotInLdap>
            <LdapProfileImageAttribute>jpegPhoto</LdapProfileImageAttribute>
            <LdapProfileImageFormat>Default</LdapProfileImageFormat>
            <EnableAllFolders>true</EnableAllFolders>
            <EnabledFolders />
            <PasswordResetUrl></PasswordResetUrl>
          </PluginConfiguration>
        '';

        # branding.xml is rendered declaratively (no runtime state lives here) to
        # drop the "Sign in with Keycloak" disclaimer the OIDC setup injected --
        # its /sso/OIDC/Start link now 404s. The native login form drives LDAP
        # auth, so no button is needed. Element order matches Jellyfin 10.11.
        brandingConfig = pkgs.writeText "branding.xml" ''
          <?xml version="1.0" encoding="utf-8"?>
          <BrandingOptions xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:xsd="http://www.w3.org/2001/XMLSchema">
            <LoginDisclaimer></LoginDisclaimer>
            <CustomCss></CustomCss>
            <SplashscreenEnabled>false</SplashscreenEnabled>
          </BrandingOptions>
        '';
      in
      {
        age.secrets.maddy-admin-password.generator.script = "alnum";

        # --- Keycloak side -------------------------------------------------
        # Keycloak-authoritative accounts, written through to lldap by the
        # WRITABLE federation (src/ldap.nix). Grant a new person by adding a
        # users.<name> entry; they can then sign in to Jellyfin against lldap.
        services.keycloak.runtime = {
          realms.${realm} = {
            enabled = true;
            display_name = "nomath.org";
            # Email-based onboarding for Keycloak-managed accounts: users are
            # created with no password and self-serve via "Forgot password".
            # Requires working outbound mail (SMTP below -> maddy on apostolforemny).
            reset_password_allowed = true;
            verify_email = true;
            login_with_email_allowed = true;
            smtp_server = {
              host = "mail.nomath.org";
              port = "587";
              starttls = true;
              from = "admin@nomath.org";
              from_display_name = "nomath.org";
              auth = {
                username = "admin@nomath.org";
                passwordFile = config.age.secrets.maddy-admin-password.path;
              };
            };
          };

          # Users are Keycloak-authoritative: declared here and written through
          # to lldap by the WRITABLE federation (src/ldap.nix), so lldap stays
          # the directory Jellyfin and mail consume. Each account is created with
          # a real email and no password; the user onboards via "Forgot
          # password" over the realm SMTP above, which both proves the address
          # and sets the password. The password the user sets lands in lldap,
          # which is what Jellyfin's LDAP login then verifies against.
          #
          # No required_actions, and email_verified = true: the reconciler
          # re-applies both on every run, so required actions the user already
          # completed would be re-added, and the provider's email_verified
          # default (false) would re-trigger the realm's verify_email on the
          # next login. The address is admin-declared, and the reset email
          # already verifies it.
          # first_name/last_name populate givenName/sn; OpenLDAP's person schema
          # (src/ldap.nix) makes sn mandatory on the create-time LDAP add.
          users.aforemny = {
            realm = realm;
            email = "aforemny@posteo.de";
            first_name = "Alexander";
            last_name = "Foremny";
            enabled = true;
            email_verified = true;
          };
          users.kirchner = {
            realm = realm;
            email = "kirchner@posteo.de";
            first_name = "Fabian";
            last_name = "Kirchner";
            enabled = true;
            email_verified = true;
          };
          users.aapostol = {
            realm = realm;
            email = "apostol.adina@gmail.com";
            first_name = "Adina";
            last_name = "Apostol";
            enabled = true;
            email_verified = true;
          };
          users.tapostol = {
            realm = realm;
            email = "tapostol@foremny.me";
            first_name = "Tammo";
            last_name = "Apostol";
            enabled = true;
            email_verified = true;
          };
          users.kapostol = {
            realm = realm;
            email = "kapostol@foremny.me";
            first_name = "Koda";
            last_name = "Apostol";
            enabled = true;
            email_verified = true;
          };
          users.frunge = {
            realm = realm;
            email = "fabianr1987@hotmail.com";
            first_name = "Fabian";
            last_name = "Runge";
            enabled = true;
            email_verified = true;
          };
        };

        # --- Jellyfin side -------------------------------------------------
        # preStart runs as the jellyfin user, before the server scans plugins,
        # with the lldap bind password exposed via LoadCredential= in
        # $CREDENTIALS_DIRECTORY.
        systemd.services.jellyfin.serviceConfig.LoadCredential = [
          "ldap-bind-pw:${adminPasswordFile}"
        ];
        systemd.services.jellyfin.preStart = lib.mkAfter ''
          set -euo pipefail

          # Remove the retired SSO plugins and their configs: the 9p4
          # jellyfin-plugin-sso and the Ezeqielle OIDC RBAC plugin. LDAP-Auth
          # matches accounts by username, so no per-plugin link state needs to
          # survive; dropping the config files also clears the client secrets
          # they stored in plaintext.
          rm -rf "${dataDir}/plugins/sso-authentication" "${dataDir}/plugins/oidc-rbac"
          rm -f "${dataDir}/plugins/configurations/SSO-Auth.xml" \
                "${dataDir}/plugins/configurations/Jellyfin.Plugin.OIDC.xml"

          # Adopt any accounts the OIDC plugin provisioned: repoint their auth
          # provider to LDAP-Auth so the LDAP login form claims them (matched by
          # username) with watch state intact, instead of erroring on a
          # duplicate-name auto-create. Idempotent; a no-op on a fresh server or
          # once migrated. preStart runs before the server, so the DB is not
          # locked. Best-effort: never fail startup over this.
          db="${dataDir}/data/jellyfin.db"
          if [ -f "$db" ]; then
            ${pkgs.sqlite}/bin/sqlite3 "$db" \
              "UPDATE Users SET AuthenticationProviderId = '${ldapProvider}' WHERE AuthenticationProviderId = '${oidcProvider}';" \
              || echo "jellyfin: OIDC->LDAP account migration skipped (non-fatal)" >&2
          fi

          # Install the LDAP-Auth plugin (fixed dir; meta.json carries the real
          # version). Re-synced every start so the pinned build is authoritative.
          #
          # Drop every other copy first: Jellyfin's "Update Plugins" task
          # installs newer releases into "<Name>_<version>/" dirs, and two
          # loaded copies of LDAP-Auth.dll break every login with an
          # InvalidCastException on PluginConfiguration. Match by plugin guid,
          # not dir name, since the release names its dir differently.
          plugin_dir="${dataDir}/plugins/ldap-auth"
          for meta in "${dataDir}"/plugins/*/meta.json; do
            [ -e "$meta" ] || continue
            if ${pkgs.jq}/bin/jq -e '.guid == "${ldapGuid}"' "$meta" >/dev/null 2>&1; then
              rm -rf "$(dirname "$meta")"
            fi
          done
          rm -rf "$plugin_dir"
          mkdir -p "$plugin_dir"
          cp -r ${ldapPlugin}/. "$plugin_dir/"
          chmod -R u+rwX "$plugin_dir"
          # Pin it: no auto-update, so the updater cannot add a second copy.
          ${pkgs.jq}/bin/jq '.autoUpdate = false' "$plugin_dir/meta.json" > "$plugin_dir/meta.json.tmp"
          mv "$plugin_dir/meta.json.tmp" "$plugin_dir/meta.json"

          # Render the plugin config authoritatively every start. It carries the
          # LDAP bind password, so write it 0600 from the LoadCredential-provided
          # value -- it never enters the store. The LdapUsers link table is
          # rebuilt on next login by username match.
          conf_dir="${dataDir}/plugins/configurations"
          mkdir -p "$conf_dir"
          umask u=rw,g=,o=
          bind_pw="$(cat "$CREDENTIALS_DIRECTORY/ldap-bind-pw")"
          sed "s|@LDAP_BIND_PW@|$bind_pw|" ${ldapConfigTemplate} > "$conf_dir/${pluginConfigFile}"

          # Reset branding declaratively so the retired SSO login button is gone
          # (no runtime state lives here either).
          install -D -m 0644 ${brandingConfig} "${configDir}/branding.xml"
        '';
      }
    )
  ];
}
