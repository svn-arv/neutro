class AccountsController < ApplicationController
  before_action :authenticate_user!

  def index
    @accounts = current_user.accounts.order(:name)
  end

  def new
    @account = Account.new
  end

  def create
    @account = Actions::CreateAccountWithOwner.call(owner: current_user, **account_params)
    if @account.persisted?
      redirect_to tenant_root_url(subdomain: @account.subdomain), allow_other_host: true
    else
      render :new, status: :unprocessable_entity
    end
  end

  private

  def account_params
    params.require(:account).permit(:name, :subdomain).to_h.symbolize_keys
  end
end
