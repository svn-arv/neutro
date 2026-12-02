class SearchesController < ApplicationController
  include TenantScoped

  def show
    @query = params[:q].to_s.strip
    @results = @query.present? ? Actions::SearchKnowledge.call(account: current_account, query: @query) : []
  end
end
