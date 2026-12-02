class EmbedDocumentJob < ApplicationJob
  queue_as :default

  def perform(document)
    Actions::EmbedDocument.call(document: document)
  end

  # Pending document appears processing; old chunks stay, search works on last good version.
  def upstream_gave_up(error)
    document = arguments.first
    Rails.logger.error("EmbedDocumentJob gave up on document ##{document.id}: #{error.class}: #{error.message}")
    document.update!(status: :failed)
  end
end
