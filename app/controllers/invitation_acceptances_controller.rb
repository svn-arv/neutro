class InvitationAcceptancesController < ApplicationController
  before_action :remember_invitation
  before_action :authenticate_user!
  before_action :set_invitation

  def show
  end

  def create
    result = Actions::AcceptInvitation.call(invitation: @invitation, user: current_user)
    if result.errors.any?
      redirect_to accept_invitation_path(@invitation.token), alert: result.errors.full_messages.to_sentence
    else
      session.delete(:invitation_token)
      redirect_to tenant_root_url(subdomain: @invitation.account.subdomain), allow_other_host: true
    end
  end

  private

  # Stashed before auth so registration doesn't hand the visitor their own organization.
  def remember_invitation
    session[:invitation_token] = params[:token]
  end

  def set_invitation
    @invitation = Invitation.pending.find_by!(token: params[:token])
  end
end
