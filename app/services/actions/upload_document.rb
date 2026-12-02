module Actions
  # Upserts by (account, filename); unchanged content is a no-op. Bulk re-imports
  # never trigger useless re-embedding.
  class UploadDocument
    def self.call(account:, uploaded_by:, filename:, content:)
      checksum = Digest::SHA256.hexdigest(content)
      document = account.documents.find_or_initialize_by(source_filename: filename)

      return document if document.persisted? && document.checksum == checksum

      document.version += 1 if document.persisted?
      document.assign_attributes(
        uploaded_by: document.uploaded_by || uploaded_by,
        title: derive_title(content, filename),
        body: content,
        checksum: checksum,
        # Set to the text's age, not the row's age, since this path runs on content changes.
        content_updated_at: Time.current,
        status: :pending
      )
      EmbedDocumentJob.perform_later(document) if document.save
      document
    end

    def self.derive_title(content, filename)
      heading = content[/^#\s+(.+)$/, 1]
      heading&.strip.presence || File.basename(filename, ".*")
    end
    private_class_method :derive_title
  end
end
