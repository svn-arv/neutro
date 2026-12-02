require "pdf/reader"

# Converts PDF to markdown. Pages become "## Page N" headings so citations read
# "Handbook › Page 2" through the heading-aware chunker.
class PdfExtractor
  Unreadable = Class.new(StandardError)

  class << self
    def call(io, filename:)
      # PDF::Reader requires seekable streams; uploaded files and zip entries are
      # not, so normalize to in-memory bytes.
      reader = PDF::Reader.new(StringIO.new(io.read.to_s.b))
      pages = reader.pages.map { |page| page.text.to_s.strip }
      raise Unreadable, "#{filename} has no text layer (a scan needs OCR first)" if pages.all?(&:blank?)

      compose(title: reader.info[:Title].presence, pages: pages, filename: filename)
    rescue PDF::Reader::MalformedPDFError, PDF::Reader::UnsupportedFeatureError, ArgumentError => e
      raise Unreadable, "#{filename} could not be read as a PDF: #{e.message}"
    end

    def compose(title:, pages:, filename:)
      body = pages.each_with_index.filter_map do |text, i|
        next if text.blank?
        "## Page #{i + 1}\n\n#{neutralize_headings(text)}"
      end

      "# #{title.presence || File.basename(filename, '.*')}\n\n#{body.join("\n\n")}\n"
    end

    private

    # Escapes # at line start so prose headings don't corrupt citation paths in
    # downstream chunks.
    def neutralize_headings(text)
      text.gsub(/^(\s*)#+ */) { "#{$1}" }
    end
  end
end
