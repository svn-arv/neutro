module Users
  # Signup creates user and organization together; user without org is nonfunctional.
  class RegistrationsController < Devise::RegistrationsController
    helper_method :invited?

    def create
      build_resource(sign_up_params)

      if create_user_and_account
        sign_up(resource_name, resource)
        redirect_to after_registration_path, allow_other_host: true
      else
        clean_up_passwords(resource)
        set_minimum_password_length
        render :new, status: :unprocessable_entity
      end
    end

    private

    # One transaction: refused subdomain must not leave user with no org.
    def create_user_and_account
      ActiveRecord::Base.transaction do
        raise ActiveRecord::Rollback unless resource.save
        next true if invited?

        @account = Actions::CreateAccountWithOwner.call(owner: resource, **account_params)
        unless @account.persisted?
          @account.errors.full_messages.each { |message| resource.errors.add(:base, message) }
          raise ActiveRecord::Rollback
        end

        true
      end
    end

    # Invite signup joins team, not founds one; check token to prevent stale reuse.
    def invited?
      token = session[:invitation_token]
      token.present? && Invitation.pending.exists?(token: token)
    end

    def account_params
      params.fetch(:account, ActionController::Parameters.new)
            .permit(:name, :subdomain).to_h.symbolize_keys
            .reverse_merge(name: nil, subdomain: nil)
    end

    def after_registration_path
      return after_sign_up_path_for(resource) if @account.nil?

      tenant_root_url(subdomain: @account.subdomain)
    end
  end
end
