locals {
  organization = {
    id   = "zdvwcoilsncsxwvhynaz"
    slug = "zdvwcoilsncsxwvhynaz"
    name = "JAE"
  }

  projects = {
    "jobpulse" = {
      ref    = "mlpxkpkaiwryiawkllek"
      name   = "Job Pulse"
      region = "eu-west-1"

      api = {
        db_schema            = "public,graphql_public"
        db_extra_search_path = "public, extensions"
        max_rows             = 1000
      }

      database = {
        "cron.log_statement" = false
      }

      network = {
        restrictions = ["0.0.0.0/0", "::/0"]
      }

      ssl_enforcement = false

      auth = {
        site_url                         = "https://jobpulse.justanother.engineer/"
        uri_allow_list                   = "https://b76efb75.jobpulse-au3.pages.dev/**,https://jobpulse-au3.pages.dev/**,http://localhost:5173/**,https://jobpulse.justanother.engineer/**"
        disable_signup                   = true
        external_anonymous_users_enabled = false
        external_email_enabled           = false
        external_phone_enabled           = false
        external_google_enabled          = true
        external_google_client_id        = "864053410292-uogvoj5dttjo3q9hvpcracolltbj6jl4.apps.googleusercontent.com"
        mailer_autoconfirm               = true
        mfa_totp_enroll_enabled          = true
        mfa_totp_verify_enabled          = true
        refresh_token_rotation_enabled   = true
        security_captcha_enabled         = false
        security_manual_linking_enabled  = false
      }

      storage = {
        fileSizeLimit = 52428800
        features = {
          imageTransformation = { enabled = true }
          s3Protocol          = { enabled = true }
        }
      }
    }
  }
}
