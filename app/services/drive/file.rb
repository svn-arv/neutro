module Drive
  # One file resource from the Drive API. Google's own noun, so ::File is
  # qualified everywhere below to reach Ruby's.
  class File
    DOCUMENT = "application/vnd.google-apps.document".freeze
    FOLDER = "application/vnd.google-apps.folder".freeze
    MARKDOWN = "text/markdown".freeze

    KINDS = {
      DOCUMENT => "Google Doc",
      FOLDER => "Folder",
      MARKDOWN => "Markdown",
      "application/pdf" => "PDF",
      "application/vnd.google-apps.spreadsheet" => "Spreadsheet",
      "application/vnd.google-apps.presentation" => "Slides"
    }.freeze

    attr_reader :id, :name, :mime_type

    def initialize(attributes)
      @id = attributes["id"]
      @name = attributes["name"].to_s
      @mime_type = attributes["mimeType"].to_s
    end

    # Drive reports .md files as text/markdown or text/plain depending on how they
    # were uploaded, so the name decides and DocumentText stays the only authority.
    def importable?
      return false if folder?
      document? || DocumentText.supported?(name)
    end

    def kind = KINDS.fetch(mime_type, "Other")

    def document? = mime_type == DOCUMENT

    def folder? = mime_type == FOLDER

    def export_mime_type
      MARKDOWN if document?
    end

    def source_filename = "drive/#{id}/#{document? ? markdown_name : name}"

    private

    def markdown_name = name.end_with?(".md") ? name : "#{name}.md"
  end
end
