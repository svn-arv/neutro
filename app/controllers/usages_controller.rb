class UsagesController < ApplicationController
  include TenantScoped

  def show
    @period_start = Date.current.beginning_of_month
    @documents_count = current_account.documents.count
    @chunks_count = current_account.document_chunks.count
    # Daily, unlike everything above it, so it is shown apart from the monthly grid.
    @questions_today = current_account.metered("questions")
  end
end
