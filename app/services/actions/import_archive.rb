module Actions
  class ImportArchive
    def self.call(account:, uploaded_by:, io:)
      documents = []
      Zip::File.open_buffer(io) do |zip|
        zip.each do |entry|
          next unless importable?(entry)
          documents << UploadDocument.call(
            account: account,
            uploaded_by: uploaded_by,
            filename: entry.name,
            content: DocumentText.call(filename: entry.name, io: entry.get_input_stream)
          )
        rescue DocumentText::Unsupported, PdfExtractor::Unreadable => e
          # One unreadable file should not abandon the rest of the archive.
          Rails.logger.warn("ImportArchive skipped #{entry.name}: #{e.message}")
        end
      end
      documents
    end

    def self.importable?(entry)
      entry.file? &&
        DocumentText.supported?(entry.name) &&
        !entry.name.start_with?("__MACOSX/") &&
        !File.basename(entry.name).start_with?(".")
    end
    private_class_method :importable?
  end
end
