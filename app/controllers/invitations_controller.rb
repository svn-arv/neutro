class InvitationsController < ApplicationController
  include TenantScoped
  # The roster is readable by anyone in the org; only inviting is privileged.
  before_action :require_admin!, only: %i[new create]

  def index
    @memberships = current_account.memberships.includes(:user).order(:created_at)
    @invitations = current_account.invitations.pending.order(created_at: :desc) if admin?
  end

  def new
    @invitation = Invitation.new
  end

  def create
    @invitation = Actions::InviteMember.call(account: current_account, invited_by: current_user, **invitation_params)
    if @invitation.persisted?
      redirect_to invitations_path, notice: "Invitation sent."
    else
      render :new, status: :unprocessable_entity
    end
  end

  private

  def require_admin!
    return if admin?
    redirect_to root_path, alert: "Only owners and admins can manage invitations."
  end

  def invitation_params
    params.require(:invitation).permit(:email, :role).to_h.symbolize_keys
  end
end
