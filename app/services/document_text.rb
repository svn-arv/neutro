# Extracts text from uploads. Used by single uploads and zip imports. Everything
# downstream (chunker, embedding, search) only ever sees markdown.
class DocumentText
  Unsupported = Class.new(StandardError)

  EXTENSIONS = %w[.md .pdf].freeze

  class << self
    def supported?(filename)
      EXTENSIONS.include?(File.extname(filename).downcase)
    end

    def call(filename:, io:)
      case File.extname(filename).downcase
      when ".md" then markdown(io, filename)
      when ".pdf" then PdfExtractor.call(io, filename: filename)
      else raise Unsupported, "#{File.basename(filename)} is not a .md or .pdf file."
      end
    end

    private

    def markdown(io, filename)
      text = io.read.to_s.force_encoding(Encoding::UTF_8)
      raise Unsupported, "#{File.basename(filename)} is not readable text." unless text.valid_encoding?
      text
    end
  end
end
