# One sign-in spans the apex and every org subdomain (the desktop shell signs
# in once on the login host, then follows redirects to the org).
Rails.application.config.session_store :cookie_store, key: "_neutro_session", domain: :all
