module Actions
  # Pulls the connected folder once, so nothing schedules itself: new files reach the
  # corpus only after someone has seen them listed. Re-importing is how you re-sync.
  class ImportDriveFolder
    def self.call(connection:)
      client = Drive::Client.new(refresh_token: connection.refresh_token)

      client.list(connection.folder_id).select(&:importable?).filter_map do |file|
        import(client, connection, file)
      end
    end

    def self.import(client, connection, file)
      content = DocumentText.call(filename: file.source_filename, io: StringIO.new(client.content_for(file)))
      UploadDocument.call(account: connection.account, uploaded_by: connection.connected_by,
                          filename: file.source_filename, content: content)
    rescue DocumentText::Unsupported, PdfExtractor::Unreadable, Drive::Client::FileFailure => e
      # One file Drive will not hand over should not cost the rest of the folder.
      Rails.logger.warn("ImportDriveFolder skipped #{file.name}: #{e.message}")
      nil
    end
    private_class_method :import
  end
end
