#######################################
##                                   ##
##        Deployment Variables       ##
##                                   ##
#######################################
variable "domain_name" {
  description = "The domain name to use for your Kasm deployment - used when creating a new DNS zone"
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9]+([\\-\\.]{1}[a-z0-9]+)*\\.[a-z]{2,6}", var.domain_name))
    error_message = "There are invalid characters in the kasm_domain_name - it must be a valid domain name."
  }
}

/*
 * Default Properties config settings
 *
 * The default_properties.yaml seed inside the Kasm release package provides
 * all version-specific defaults (settings, groups, users, alembic_version).
 * The variables below only describe the engineering deltas that are merged
 * on top of it at database first boot.
 */
variable "disable_db_logging" {
  description = "When true, sets the log_retention global setting to 0 to disable Kasm database log retention."
  type        = bool
  default     = false
}

variable "settings_overrides" {
  description = "Global settings values to override in the package seed, merged by setting name. log_retention is forced to '0' when disable_db_logging is true. provision_timeout is in seconds (package default is 600)."
  type        = map(string)

  # Deliberate deltas from the package seed.
  default = {
    add_images_to_default_group = "False"
    debug_retention             = "300000"
    log_retention               = "400000"
    # Scale -> Provision Timeout: how long to wait for an autoscaled VM to
    # check in before it is destroyed. 15 minutes; the package seed ships 10.
    provision_timeout = "900"
  }
}

variable "group_settings_overrides" {
  description = "Global (group_id null) group-setting default rows to override or add in the package seed, merged by (name, group_id). Pins deliberate engineering choices regardless of the package defaults."
  type = map(object({
    value      = optional(string)
    value_type = optional(string)
  }))

  default = {
    # Deliberate delta from the package seed; also pinned on the All Users
    # group in package_group_settings since the package seed sets it there too.
    allow_kasm_force_delete = {
      value      = "False"
      value_type = "bool"
    }
    # Explicitly disabled (the 1.19.0-1 tag had this enabled; the package
    # default is False - pinned so it stays disabled either way).
    enable_container_logging = {
      value      = "False"
      value_type = "bool"
    }
  }
}

variable "passwords" {
  description = "Passwords for the default users. A user in default_users is only seeded when its entry here is non-empty."
  type = object({
    site_admin      = optional(string, "")
    workspace_admin = optional(string, "")
    system_admin    = optional(string, "")
  })
  default = {}
}

variable "api_configs" {
  description = "API key configurations to seed. Each entry creates an API key with the given permissions; the key secret hash is computed from the password with a Terraform-managed salt. Map keys are used in the api_credentials output."
  type = map(object({
    api_key     = string
    name        = string
    password    = string
    permissions = optional(list(string), [])
    expires     = optional(string, null)
    enabled     = optional(bool, true)
    read_only   = optional(bool, true)
  }))
  default = {}
}

variable "extra_engineering_properties" {
  description = "Arbitrary additional top-level default_properties content (e.g. saml_configs, storage_providers) merged into the engineering overrides before they are merged over the package seed"
  type        = any
  default     = {}
}

/*
 * References to rows that already exist in the package seed file.
 *
 * merge_preseed.py resolves every unique $${uuid:...} token in the merged
 * document to the same generated UUID, so re-using a token from the package
 * seed lets the engineering overrides reference package rows (for example
 * adding users to the packaged Administrators group).
 */
variable "package_group_ids" {
  description = "group_id values (or $${uuid:...} tokens) of groups that already exist in the package seed file"
  type        = map(string)

  default = {
    admins    = "$${uuid:group_id:2}"
    all_users = "68d557ac-4cac-42cc-a9f3-1c7c853de0f3"
  }
}

variable "package_user_ids" {
  description = "user_id values (or $${uuid:...} tokens) of users that already exist in the package seed file"
  type        = map(string)

  default = {
    user = "$${uuid:user_id:2}"
  }
}

variable "package_user_memberships" {
  description = "Extra group memberships to add for users that already exist in the package seed file"
  type        = map(list(string))

  default = {
    user = ["all_site_users"]
  }
}

variable "package_group_settings" {
  description = "Per-group settings to add or override on groups that already exist in the package seed file. Keys must exist in package_group_ids."
  type = map(map(object({
    value      = optional(string)
    value_type = optional(string)
  })))

  default = {
    admins = {
      allow_kasm_pause = {
        value      = "True"
        value_type = "bool"
      }
      allow_kasm_stop = {
        value      = "True"
        value_type = "bool"
      }
      allow_totp_2fa = {
        value      = "True"
        value_type = "bool"
      }
      disabled_image_message = {
        value      = "This image is currently disabled."
        value_type = "string"
      }
      require_2fa = {
        value      = "True"
        value_type = "bool"
      }
      show_disabled_images = {
        value      = "True"
        value_type = "bool"
      }
    }
    all_users = {
      allow_kasm_force_delete = {
        value      = "False"
        value_type = "bool"
      }
      allow_kasm_pause = {
        value      = "False"
        value_type = "bool"
      }
      allow_kasm_stop = {
        value      = "False"
        value_type = "bool"
      }
      keepalive_expiration_action = {
        value      = "delete"
        value_type = "string"
      }
      usage_limit = {
        value      = "{}"
        value_type = "usage_limit"
      }
    }
  }
}

variable "builtin_group_priorities" {
  description = "Priority overrides for the groups built into the package seed file, keyed by group name. Kasm resolves a user's settings from their lowest-numbered group; the seed ships All Users at 1000."
  type        = map(number)

  default = {
    "All Users" = 2
  }
}

variable "default_users" {
  description = "Additional users to create for this Kasm deployment, beyond those in the package seed file. Users are only created when a matching non-empty entry exists in the passwords variable."
  type = map(object({
    username          = string
    groups            = list(string)
    index             = number
    created           = optional(string, "$${datetime:utcnow}")
    password_set_date = optional(string, "$${datetime:utcnow}")
    pw_hash           = optional(string, null)
    realm             = optional(string, "local")
  }))

  default = {
    system_admin = {
      username = "system@kasm.local"
      index    = 3
      groups = [
        "admins",
        "all_site_users",
        "all_users"
      ]
    }
    site_admin = {
      username = "siteadmin@kasm.local"
      index    = 4
      groups = [
        "site_admins",
        "all_site_users",
        "all_users"
      ]
    }
    workspace_admin = {
      username = "workspaceadmin@kasm.local"
      index    = 5
      groups = [
        "workspace_admins",
        "all_site_users",
        "all_users"
      ]
    }
  }
}

variable "default_groups" {
  description = "Additional Kasm groups to create for this deployment, beyond those in the package seed file. Groups are only created when at least one created user is a member."
  type = map(object({
    name           = string
    description    = string
    permissions    = list(string)
    priority       = number
    group_id       = optional(string, null)
    group_metadata = optional(object({}), {})
    program_data   = optional(object({}), null)
    settings = optional(map(object({
      value      = optional(string)
      value_type = optional(string)
    })))
    is_system = optional(bool, false)
  }))

  default = {
    all_site_users = {
      name         = "All Site Users"
      description  = "Kasm All site users group."
      priority     = 1000
      program_data = {}
      permissions = [
        "user"
      ]
      settings = {
        allow_2fa_self_enrollment = {
          value      = "True"
          value_type = "bool"
        }
        allow_kasm_audio = {
          value      = "True"
          value_type = "bool"
        }
        allow_kasm_clipboard_down = {
          value      = "True"
          value_type = "bool"
        }
        allow_kasm_clipboard_seamless = {
          value      = "True"
          value_type = "bool"
        }
        allow_kasm_clipboard_up = {
          value      = "True"
          value_type = "bool"
        }
        allow_kasm_delete = {
          value      = "True"
          value_type = "bool"
        }
        allow_kasm_downloads = {
          value      = "True"
          value_type = "bool"
        }
        allow_kasm_gamepad = {
          value      = "True"
          value_type = "bool"
        }
        allow_kasm_microphone = {
          value      = "True"
          value_type = "bool"
        }
        allow_kasm_printing = {
          value      = "True"
          value_type = "bool"
        }
        allow_kasm_sharing = {
          value      = "True"
          value_type = "bool"
        }
        allow_kasm_uploads = {
          value      = "True"
          value_type = "bool"
        }
        allow_kasm_webcam = {
          value      = "True"
          value_type = "bool"
        }
        allow_persistent_profile = {
          value      = "True"
          value_type = "bool"
        }
        allow_totp_2fa = {
          value      = "True"
          value_type = "bool"
        }
        allow_user_storage_mapping = {
          value      = "True"
          value_type = "bool"
        }
        allow_webauthn_2fa = {
          value      = "True"
          value_type = "bool"
        }
        auto_add_local_users = {
          value      = "True"
          value_type = "bool"
        }
        "control_panel.advanced_settings.show_game_mode" = {
          value      = "True"
          value_type = "bool"
        }
        "control_panel.advanced_settings.show_ime_input_mode" = {
          value      = "True"
          value_type = "bool"
        }
        "control_panel.advanced_settings.show_keyboard_controls" = {
          value      = "True"
          value_type = "bool"
        }
        "control_panel.advanced_settings.show_pointer_lock" = {
          value      = "True"
          value_type = "bool"
        }
        "control_panel.advanced_settings.show_prefer_local_cursor" = {
          value      = "True"
          value_type = "bool"
        }
        "control_panel.show_delete_session" = {
          value      = "True"
          value_type = "bool"
        }
        "control_panel.show_fullscreen" = {
          value      = "True"
          value_type = "bool"
        }
        "control_panel.show_logout" = {
          value      = "True"
          value_type = "bool"
        }
        "control_panel.show_return_to_workspaces" = {
          value      = "True"
          value_type = "bool"
        }
        "control_panel.show_streaming_quality" = {
          value      = "True"
          value_type = "bool"
        }
        idle_disconnect = {
          value      = "20"
          value_type = "float"
        }
        kasm_audio_default_on = {
          value      = "True"
          value_type = "bool"
        }
        keepalive_expiration = {
          value      = "3600"
          value_type = "int"
        }
        keepalive_expiration_action = {
          value      = "delete"
          value_type = "string"
        }
        max_kasms_per_user = {
          value      = "5"
          value_type = "int"
        }
        max_user_storage_mappings = {
          value      = "2"
          value_type = "int"
        }
        read_only_user_storage_mapping = {
          value      = "False"
          value_type = "bool"
        }
        # Every user this module seeds is a member of this group
        require_2fa = {
          value      = "True"
          value_type = "bool"
        }
      }
    }
    site_admins = {
      name         = "Site Administrators"
      description  = "Kasm SaaS administrators group."
      priority     = 3
      program_data = {}
      permissions = [
        "user",
        "users_view",
        "users_modify",
        "users_create",
        "users_delete",
        "users_auth_session",
        "groups_view",
        "groups_modify",
        "groups_create",
        "groups_delete",
        "groups_view_ifmember",
        "groups_modify_ifmember",
        "agents_view",
        "staging_view",
        "casting_view",
        "casting_modify",
        "casting_create",
        "casting_delete",
        "sessions_view",
        "sessions_modify",
        "sessions_delete",
        "session_recordings_view",
        "images_view",
        "images_modify",
        "images_create",
        "images_delete",
        "images_modify_resources",
        "devapi_view",
        "webfilters_view",
        "webfilters_modify",
        "webfilters_create",
        "webfilters_delete",
        "brandings_view",
        "brandings_modify",
        "brandings_create",
        "brandings_delete",
        "settings_view",
        "settings_modify_auth",
        "settings_modify_storage",
        "auth_view",
        "auth_modify",
        "auth_create",
        "auth_delete",
        "licenses_view",
        "system_view",
        "system_export_schema",
        "reports_view",
        "zones_view",
        "connection_proxy_view",
        "physical_tokens_view",
        "physical_tokens_modify",
        "physical_tokens_create",
        "physical_tokens_delete",
        "servers_view",
        "autoscale_schedule_view",
        "registries_view",
        "registries_modify",
        "registries_create",
        "registries_delete",
        "storage_providers_view",
        "storage_providers_modify",
        "storage_providers_create",
        "storage_providers_delete",
        "egress_gateways_view",
        "egress_gateways_modify",
        "egress_gateways_create",
        "egress_gateways_delete",
        "egress_credentials_view",
        "egress_credentials_modify",
        "egress_credentials_create",
        "egress_credentials_delete",
        "egress_providers_view",
        "egress_providers_modify",
        "egress_providers_create",
        "egress_providers_delete",
        "ad_user_management_view",
        "ad_user_management_modify",
        "ad_user_management_create",
        "ad_user_management_delete",
        "banners_view",
        "banners_modify",
        "banners_create",
        "banners_delete",
        "labels_view"
      ]
    }
    workspace_admins = {
      name         = "Workspace Administrators"
      description  = "Kasm Workspace administrators group."
      priority     = 4
      program_data = {}
      permissions = [
        "user",
        "users_view",
        "groups_view",
        "agents_view",
        "staging_view",
        "casting_view",
        "casting_modify",
        "casting_create",
        "casting_delete",
        "sessions_view",
        "sessions_modify",
        "sessions_delete",
        "images_view",
        "images_modify",
        "images_create",
        "images_delete",
        "images_modify_resources",
        "webfilters_view",
        "system_view",
        "reports_view",
        "zones_view",
        "servers_view",
        "server_pools_view",
        "registries_view",
        "registries_modify",
        "registries_create",
        "registries_delete",
        "storage_providers_view"
      ]
    }
  }
}

variable "group_settings_catalog" {
  description = "Catalog of descriptions and value types for known group settings. Used to fill in metadata on group_settings rows generated by this module; no global rows are emitted from this catalog (the package seed file provides those)."
  type = map(object({
    description = string
    value       = string
    value_type  = string
    group_id    = optional(string, null)
  }))

  default = {
    allow_kasm_smart_card_passthrough = {
      description = "When true, users can passthrough a smart card device to the target machine."
      value       = "False"
      value_type  = "bool"
    }
    allow_2fa_self_enrollment = {
      description = "Allow users to self enroll two factor devices in the profile settings page when enabled."
      value       = "False"
      value_type  = "bool"
    }
    allow_kasm_audio = {
      description = "Allow audio streaming for a Kasm."
      value       = "False"
      value_type  = "bool"
    }
    allow_kasm_clipboard_down = {
      description = "Allows users to paste text from the Kasm to their local computer."
      value       = "False"
      value_type  = "bool"
    }
    allow_kasm_clipboard_seamless = {
      description = "Allows users to copy and paste text without using Kasm control panel."
      value       = "False"
      value_type  = "bool"
    }
    allow_kasm_clipboard_up = {
      description = "Allow users to paste from their local computer to the Kasm."
      value       = "False"
      value_type  = "bool"
    }
    allow_kasm_delete = {
      description = "If enabled, users are allowed to delete their running sessions."
      value       = "True"
      value_type  = "bool"
    }
    allow_kasm_force_delete = {
      description = "If enabled, users are allowed to force-delete sessions that are stuck in the deleting state."
      value       = "False"
      value_type  = "bool"
    }
    allow_kasm_downloads = {
      description = "Allow users to download files from a Kasm."
      value       = "False"
      value_type  = "bool"
    }
    allow_kasm_gamepad = {
      description = "Allow gamepad passthrough to a Kasm."
      value       = "False"
      value_type  = "bool"
    }
    allow_kasm_microphone = {
      description = "Allow microphone passthrough to a Kasm."
      value       = "False"
      value_type  = "bool"
    }
    allow_kasm_pause = {
      description = "If enabled, users are allowed to pause their running sessions."
      value       = "False"
      value_type  = "bool"
    }
    allow_kasm_printing = {
      description = "Allows users to print documents using their local printers."
      value       = "False"
      value_type  = "bool"
    }
    allow_kasm_rdp_client_file_transfer_clipboard = {
      description = "Allows users to copy and paste files via the clipboard in RDP Client sessions."
      value       = "False"
      value_type  = "bool"
    }
    allow_kasm_rdp_map_local_drives = {
      description = "When true, users can map drives from their client to the target RDP machine."
      value       = "False"
      value_type  = "bool"
    }
    allow_kasm_rdp_webauthn_passthrough = {
      description = "When true, webauthn requests on the RDP host are passed back to the client."
      value       = "False"
      value_type  = "bool"
    }
    allow_login_kasm_rdp = {
      description = "When true, users can connect to the Kasm URL using an RDP client and their Kasm credentials without a web browser. Requires at least one deployment zone to have direct RDP log in enabled as well."
      value       = "False"
      value_type  = "bool"
    }
    allow_kasm_sharing = {
      description = "Allow the user to share access to Kasms with other users."
      value       = "False"
      value_type  = "bool"
    }
    allow_kasm_stop = {
      description = "If enabled, users are allowed to stop their running sessions."
      value       = "False"
      value_type  = "bool"
    }
    allow_kasm_uploads = {
      description = "Allow users to upload files to a Kasm."
      value       = "False"
      value_type  = "bool"
    }
    allow_kasm_webcam = {
      description = "Allow webcam passthrough to a Kasm."
      value       = "False"
      value_type  = "bool"
    }
    allow_persistent_profile = {
      description = "Allow the use of persistent profiles if configured on the Kasm Image."
      value       = "False"
      value_type  = "bool"
    }
    "allow_totp_2fa" = {
      description = "Allows TOTP two-factor key authentication for group."
      value       = "True"
      value_type  = "bool"
    }
    allow_user_storage_mapping = {
      description = "Allow storage mappings defined on/by the user."
      value       = "False"
      value_type  = "bool"
    }
    "allow_webauthn_2fa" = {
      description = "Allows WebAuthn two-factor key authentication for group."
      value       = "True"
      value_type  = "bool"
    }
    allow_zone_selection = {
      description = "Allow the user to specify the deployment Zone for applicable Images."
      value       = "False"
      value_type  = "bool"
    }
    auto_add_local_users = {
      description = "When enabled, local users will automatically be added to this group when created and upon each authentication."
      value       = "False"
      value_type  = "bool"
    }
    auto_login_to_kasm = {
      description = "Sends users directly to kasm using default image after login"
      value       = "False"
      value_type  = "bool"
    }
    "control_panel.advanced_settings.show_game_mode" = {
      description = "Display game mode on Kasm session control panel"
      value       = "True"
      value_type  = "bool"
    }
    "control_panel.advanced_settings.show_ime_input_mode" = {
      description = "Display IME input mode on Kasm session control panel"
      value       = "True"
      value_type  = "bool"
    }
    "control_panel.advanced_settings.show_keyboard_controls" = {
      description = "Display show keyboard controls on Kasm session control panel"
      value       = "True"
      value_type  = "bool"
    }
    "control_panel.advanced_settings.show_pointer_lock" = {
      description = "Display pointer lock on Kasm session control panel"
      value       = "True"
      value_type  = "bool"
    }
    "control_panel.advanced_settings.show_prefer_local_cursor" = {
      description = "Display prefer local cursor option on Kasm session control panel"
      value       = "True"
      value_type  = "bool"
    }
    "control_panel.pwa_install_option" = {
      description = "Show the option to install individual Workspaces as a standalone PWA in the control panel."
      value       = "True"
      value_type  = "bool"
    }
    "control_panel.show_delete_session" = {
      description = "Display delete Kasm session option on the Kasm session control panel"
      value       = "True"
      value_type  = "bool"
    }
    "control_panel.show_display_manager" = {
      description = "Show the display manager, allowing users to add/remove multiple displays"
      value       = "True"
      value_type  = "bool"
    }
    "control_panel.show_fullscreen" = {
      description = "Display fullscreen option on Kasm session control panel"
      value       = "True"
      value_type  = "bool"
    }
    "control_panel.show_logout" = {
      description = "Display logout option on Kasm session control panel"
      value       = "True"
      value_type  = "bool"
    }
    "control_panel.show_return_to_workspaces" = {
      description = "Display return to workspaces option on the Kasm session  control panel"
      value       = "True"
      value_type  = "bool"
    }
    "control_panel.show_streaming_quality" = {
      description = "Display logout option on Kasm session control panel"
      value       = "True"
      value_type  = "bool"
    }
    dashboard_redirect = {
      description = "If configured, the user will be redirected to this URL instead of the main dashboard."
      value       = ""
      value_type  = "string"
    }
    default_image = {
      description = "Sets the Default image for the /go route. Will automatically provision this kasm image."
      value       = ""
      value_type  = "image"
    }
    default_ui_language = {
      description = "Set the default language of the application user interface for users of this group."
      value       = "none"
      value_type  = "language"
    }
    delete_anon_user_on_expiry_with_active_session = {
      description = "If enabled, anonymous users are deleted immediately upon expiration even if they have an active session. If disabled, deletion is deferred until all active sessions have ended."
      value       = "True"
      value_type  = "bool"
    }
    disabled_image_message = {
      description = "This message is displayed to the user when an images is currently disabled."
      value       = ""
      value_type  = "string"
    }
    display_ui_errors = {
      description = "Display detailed errors to the user if the UI experiences an unexpected error."
      value       = "False"
      value_type  = "bool"
    }
    enable_container_logging = {
      description = "If enabled, each workspace container will log to the database."
      value       = "True"
      value_type  = "bool"
    }
    enable_ui_server_logging = {
      description = "When enabled, the UI will send log messages to the server."
      value       = "True"
      value_type  = "bool"
    }
    enable_webp = {
      description = "Enable webp image compression for compatible browsers. This will increase server side processing requirements but cut bandwidth by 30 percent."
      value       = "False"
      value_type  = "bool"
    }
    expose_user_environment_vars = {
      description = "Expose KASM_USER and KASM_USER_ID environment variables inside the Kasm."
      value       = "False"
      value_type  = "bool"
    }
    idle_disconnect = {
      description = "Disconnect the Kasm connection if idle for this long. Time specified in minutes."
      value       = "20"
      value_type  = "float"
    }
    inject_ssh_keys = {
      description = "Automatically inject SSH public and private keys into Kasm sessions."
      value       = "False"
      value_type  = "bool"
    }
    kasm_audio_default_on = {
      description = "Default to audio enabled on Kasm start"
      value       = "False"
      value_type  = "bool"
    }
    kasm_ime_mode_default_on = {
      description = "Enable IME mode by default."
      value       = "False"
      value_type  = "bool"
    }
    kasmvnc_mode_preference = {
      description = "Manage available and active KasmVNC streaming codecs."
      value       = "{\"active\": [{\"id\": -1025, \"label\": \"JPEG/WEBP (Images)\"}, {\"id\": -1026, \"label\": \"H.264/AVC\"}, {\"id\": -1031, \"label\": \"H.265/HEVC\"}, {\"id\": -1036, \"label\": \"AV1\"}]}"
      value_type  = "json"
    }
    keepalive_expiration = {
      description = "The number of seconds a Kasm will stay alive unless a keeplive request is sent from the client."
      value       = "3600"
      value_type  = "int"
    }
    keepalive_expiration_action = {
      description = "Specify what action to take when the session keepalive expires for container-based sessions. Valid options are delete, stop, and pause. The selection only applies to container-based sessions. The default for other types is delete."
      value       = "delete"
      value_type  = "string"
    }
    keepalive_interval = {
      description = "When connected to a session, the client will send a keepalive request to the server at this interval (defined in seconds) to extend the expiration of the session."
      value       = "300"
      value_type  = "int"
    }
    lock_sharing_video_mode = {
      description = "Locks video quality to static resolution of 720p when sharing is enabled. Recomended for best performance."
      value       = "True"
      value_type  = "bool"
    }
    max_kasms_per_user = {
      description = "The maximum number of simultaneous Kasms a users is allowed to provision."
      value       = "5"
      value_type  = "int"
    }
    max_user_storage_mappings = {
      description = "The maximum number of user-based storage mappings allowed for each user."
      value       = "2"
      value_type  = "int"
    }
    metadata = {
      description = "Arbitrary metadata for the group."
      value       = "{}"
      value_type  = "json"
    }
    password_expires = {
      description = "The number of days a password is valid for, after which the user will be required to change their password. A value of 0 disables password expiration."
      value       = "0"
      value_type  = "int"
    }
    read_only_user_storage_mapping = {
      description = "Require that all user-based storage mappings are read-only."
      value       = "True"
      value_type  = "bool"
    }
    record_sessions = {
      description = "Create a session recording for all sessions created by users in this group."
      value       = "False"
      value_type  = "bool"
    }
    "require_2fa" = {
      description = "Require two factor authentication for group. Users will be prompted to set Key on next log on."
      value       = "False"
      value_type  = "bool"
    }
    require_subscription = {
      description = "When enabled, a user must be subscribed to a plan to utilize the system."
      value       = "False"
      value_type  = "bool"
    }
    run_config = {
      description = "Specify arbitrary docker run params."
      value       = "{}"
      value_type  = "json"
    }
    session_banner = {
      description = "Show a banner on the session."
      value       = ""
      value_type  = "border_value"
    }
    session_time_limit = {
      description = "If enabled, sessions are limited to the defined value in seconds."
      value       = "0"
      value_type  = "int"
    }
    shared_session_full_control = {
      description = "When enabled, all users that join a shared session will have the ability to control the session."
      value       = "False"
      value_type  = "bool"
    }
    show_disabled_images = {
      description = "When enabled, Images that have been disabled by the administrator will be visible to the user."
      value       = "False"
      value_type  = "bool"
    }
    staged_session_language_and_timezone_preference_override = {
      description = "Use a valid staged session that has a user/group timezone or language preference that does not match."
      value       = "False"
      value_type  = "bool"
    }
    usage_limit = {
      description = <<-EOT
      Enable usage limits for the group.
      Specify a Type, Interval and number of Hours to set limit.
      Type is either per_user or per_group.
      Interval is one of Daily, Weekly, Monthly, or Total.
      Hours is a positive number of hours for the limit cap.
      EOT
      value       = "{}"
      value_type  = "usage_limit"
    }
    volume_mapping = {
      description = <<-EOT
      Map a local server directory to kasm. The format is in json.
      Example: {"/data/departments/sales": {"bind": "/headless/documents/sales", "mode": "rw"}
      This example mounts a directory on the local server, /data/department/sales to the container
      at the location /shares/sales with read and write permissions.
      In order for the user in the Kasm to have write permissions on the mount the permissions
      on the server must allow read, write, execute for ALL users. This is because the
      user running inside the Kasm is not a valid user on the server.

      EOT
      value       = "{}"
      value_type  = "json"
    }
    web_filter_policy = {
      description = "Sets the Web Filter Policy to be applied."
      value       = ""
      value_type  = "filter_policy"
    }
  }
}

variable "server_pools" {
  description = "Provide settings for server pools if you want to pre-configure autoscaling"
  type = map(object({
    type = string
  }))
  default = {
    "Docker Agents" = {
      type = "Docker Agent"
    }
  }
}

variable "zone_config" {
  description = "Provide settings to automatically configure Zones and Zone settings"
  type = map(object({
    proxy_hostname               = string
    proxy_rdp_hostname           = string
    upstream_auth_address        = string
    zone_name                    = string
    allow_origin_domain          = optional(string, "$request_host$")
    enable_rdp_direct_login      = optional(bool, false)
    enable_rdp_https_gw          = optional(bool, true)
    enable_rdp_https_gw_dlp      = optional(bool, true)
    load_strategy                = optional(string, "most_kasms")
    prioritize_static_agents     = optional(bool, true)
    proxy_connections            = optional(bool, true)
    proxy_path                   = optional(string, "desktop")
    proxy_port                   = optional(number, 443)
    proxy_rdp_client_connections = optional(bool, true)
    proxy_rdp_port               = optional(number, 443)
    search_alternate_zones       = optional(bool, true)
    verify_rdp_client_ip         = optional(bool, true)
    # Seed id for the zone; empty gets a per-zone $${uuid:zone_id:<name>} placeholder. Pass the
    # package's own $${uuid:zone_id:1} to take over its built-in 'default' zone: merge_preseed.py
    # then matches the row by zone_id and these settings (zone_name included) overwrite it
    # instead of a second zone being appended.
    zone_id = optional(string, "")
  }))
  default = null
}

variable "autoscale_configs" {
  description = "Provide settings for Kasm autoscale initial setup"
  type = map(object({
    agent_cores_override                 = number
    agent_memory_override_gb             = number
    autoscale_type                       = string
    standby_cores                        = number
    standby_gpus                         = number
    standby_memory_mb                    = number
    connection_type                      = optional(string, "KasmVNC")
    agent_gpus_override                  = optional(number, 0)
    ad_computer_container_dn             = optional(string)
    ad_create_machine_record             = optional(bool, false)
    ad_recursive_machine_record_cleanup  = optional(bool, false)
    agent_installed                      = optional(bool, false)
    aggressive_scaling                   = optional(bool, true)
    aws_config_id                        = optional(string)
    aws_dns_config_id                    = optional(string)
    azure_config_id                      = optional(string)
    azure_dns_config_id                  = optional(string)
    base_domain_name                     = optional(string)
    connection_credential_type           = optional(string)
    connection_info                      = optional(map(any))
    connection_passphrase                = optional(string)
    connection_password                  = optional(string)
    connection_port                      = optional(number)
    connection_private_key               = optional(string)
    connection_sso_username_domain       = optional(string)
    connection_username                  = optional(string)
    digital_ocean_dns_config_id          = optional(string)
    digital_ocean_vm_config_id           = optional(string)
    downscale_backoff                    = optional(number, 3600)
    enabled                              = optional(bool, true)
    gcp_dns_config_id                    = optional(string)
    gcp_vm_config_id                     = optional(string)
    harvester_vm_config_id               = optional(string)
    hooks                                = optional(map(any))
    kubevirt_vm_config_id                = optional(string)
    last_provision                       = optional(string, "$${datetime:utcnow}")
    ldap_id                              = optional(string)
    max_simultaneous_sessions_per_server = optional(number, 1)
    max_simultaneous_users               = optional(number, 1)
    minimum_pool_standby_sessions        = optional(number, 0)
    oci_dns_config_id                    = optional(string)
    oci_vm_config_id                     = optional(string)
    openstack_vm_config_id               = optional(string)
    register_dns                         = optional(bool, false)
    request_downscale_at                 = optional(string, "$${datetime:utcnow}")
    require_checkin                      = optional(bool, false)
    reusable                             = optional(bool, false)
    use_user_private_key                 = optional(bool, true)
    vsphere_vm_config_id                 = optional(string)
    rotate_servers_in_days               = optional(number, 14)
    rotate_servers_pre_warm_minutes      = optional(number, 30)
    server_pool_id                       = optional(string, "Docker Agents")
    zone_id                              = string
  }))
  default = null
}

variable "aws_vm_configs" {
  description = "Provide settings for AWS VM Provider configuration"
  type = map(object({
    aws_ec2_instance_type      = string
    aws_region                 = string
    aws_access_key_id          = string
    aws_secret_access_key      = string
    aws_ec2_ami_id             = string
    aws_ec2_security_group_ids = list(string)
    aws_ec2_subnet_id          = string
    aws_ec2_iam                = string
    aws_ec2_private_key        = string
    aws_ec2_public_key         = string
    startup_script             = string
    max_instances              = optional(number, 10)
    aws_ec2_ebs_volume_type    = optional(string, "gp3")
    aws_ec2_ebs_volume_size_gb = optional(number, 150)
    aws_ec2_custom_tags        = optional(map(string), {})
    aws_ec2_config_override    = optional(map(any), {})
    retrieve_password          = optional(bool, false)
  }))
  default = {}
}

variable "dropped_columns" {
  description = "Seed keys to omit per section (autoscale_configs, aws_configs, zones) because the target Kasm release no longer has the column. Kasm's seed import builds ORM rows with Model(**row), so an unknown key aborts database initialisation. Kasm 1.20 dropped autoscale_configs.aggressive_scaling and autoscale_configs.hooks; the root module passes them for 1.20+ and nothing for earlier releases."
  type        = map(list(string))
  default     = {}
}
