class UnansweredQuestionsController < ApplicationController
  include TenantScoped
  # Query privacy: the org's questions are an
  # admin's to read, and a teammate's are nobody else's.
  before_action :require_admin!

  def index
    @unanswered_questions = current_account.queries.gaps.to_a
  end

  private

  def require_admin!
    return if admin?
    redirect_to root_path, alert: "Only owners and admins can see what the docs do not answer."
  end
end
