module Users
  class OmniauthCallbacksController < Devise::OmniauthCallbacksController
    # One message for all refusals; naming them reveals registered addresses.
    REFUSED = "We could not sign you in with that Google account. If you already " \
              "have an account with that address, sign in with your password.".freeze

    def google_oauth2
      user = User.from_google(request.env["omniauth.auth"])
      return redirect_to new_user_session_path, alert: REFUSED if user.nil?

      sign_in_and_redirect user, event: :authentication
    end

    def failure
      redirect_to new_user_session_path, alert: "Google sign-in did not finish."
    end

    private

    # Google sign-up has no org fields; founder goes straight to creating one.
    # Invitation overrides: joining team, not starting one.
    def after_sign_in_path_for(resource)
      stored_location_for(resource) || (resource.accounts.any? ? root_path : new_account_path)
    end
  end
end
