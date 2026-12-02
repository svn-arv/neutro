class SettingsController < ApplicationController
  include TenantScoped
  before_action :require_admin!, only: %i[update update_models]

  def show
    @models = AI::EmbeddingModels.all
    @chosen = current_account.embedding_model || AI::EmbeddingModels.default.id
    @rebuilding = current_account.documents_awaiting_rebuild
    @documents = current_account.documents.count
    @named_models = current_account.custom_generation_model_ids
  end

  def update
    queued = Actions::ReembedKnowledge.call(account: current_account, model: params.dig(:account, :embedding_model))
    redirect_to documents_path, notice: "Rebuilding search for #{helpers.pluralize(queued, 'document')}."
  rescue AI::EmbeddingModels::NotOffered => e
    redirect_to settings_path, alert: e.message
  end

  # Storing it would show a model the account may not use; AskKnowledge drops it.
  def update_models
    if current_account.ai_api_key.blank?
      return redirect_to settings_path, alert: "Naming your own model needs an upstream key of this organization's own."
    end

    submitted = params.dig(:account, :generation_models)
    # Empty box clears the list; missing box is different and must not clear silently.
    return redirect_to settings_path if submitted.nil?

    current_account.update!(ai_config: current_account.ai_config.merge("generation_models" => named_models(submitted)))
    redirect_to settings_path, notice: "Saved. New questions can be answered on these."
  end

  private

  # Typos with spaces reach select options and requests; upstream checks by asking, not a local copy.
  MODEL_ID = %r{\A[\w.:/-]{1,128}\z}

  # One per line: slashes and colons in ids make any narrow separator ambiguous. Blank lines end the input.
  def named_models(submitted)
    submitted.to_s.lines.filter_map { |line| line.strip.presence }.grep(MODEL_ID)
  end

  def require_admin!
    return if admin?
    redirect_to settings_path, alert: "Only owners and admins can change how answers are built."
  end
end
