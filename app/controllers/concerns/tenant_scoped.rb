module TenantScoped
  extend ActiveSupport::Concern

  included do
    before_action :authenticate_user!
    before_action :set_current_account
    before_action :require_membership!
    helper_method :current_account, :current_membership, :admin?
  end

  private

  def set_current_account
    Current.user = current_user
    Current.account = Account.find_by(subdomain: request.subdomain)
    if Current.account.nil?
      redirect_to apex_root_url, alert: "That organization does not exist.", allow_other_host: true
    end
  end

  def require_membership!
    return if current_membership.present?
    redirect_to apex_root_url, alert: "You are not a member of this organization.", allow_other_host: true
  end

  def current_account
    Current.account
  end

  def current_membership
    @current_membership ||= current_user&.memberships&.find_by(account: current_account)
  end

  def admin?
    current_membership&.owner? || current_membership&.admin?
  end

  def apex_root_url
    root_url(subdomain: false)
  end
end
