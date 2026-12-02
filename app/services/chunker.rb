# Chunks markdown along headings; citations read as "Engineering › Vouchers" not byte offsets.
class Chunker
  Chunk = Data.define(:content, :heading_path, :position, :token_count)

  HEADING = /\A(\#{1,6})\s+(.+?)\s*\z/
  PATH_SEPARATOR = " › ".freeze

  class << self
    # Read per call rather than memoized: an operator editing the row has to reach the
    # next embed, and a rebuild runs in the same process that was already running.
    def max_tokens = Setting.chunk_max_tokens
    def chars_per_token = Setting.chunk_chars_per_token

    def chunk(markdown)
      pieces = sections(markdown).flat_map { |section| split_oversized(section) }
      pieces.each_with_index.map do |(path, content), position|
        Chunk.new(content: content, heading_path: path, position: position, token_count: estimate_tokens(content))
      end
    end

    private

    # Returns [[heading_path, content], ...] per heading section with body.
    def sections(markdown)
      out = []
      stack = []
      heading_line = nil
      body = +""

      flush = lambda do
        text = body.strip
        out << [ stack.join(PATH_SEPARATOR), [ heading_line, text ].compact.join("\n\n") ] if text.present?
        body = +""
      end

      markdown.each_line do |line|
        if (match = line.match(HEADING))
          flush.call
          stack = stack.first(match[1].length - 1)
          stack << match[2]
          heading_line = line.strip
        else
          body << line
        end
      end
      flush.call
      out
    end

    def split_oversized((path, content))
      return [ [ path, content ] ] if estimate_tokens(content) <= max_tokens

      chunks = []
      buffer = []
      content.split(/\n{2,}/).each do |paragraph|
        candidate = (buffer + [ paragraph ]).join("\n\n")
        if buffer.any? && estimate_tokens(candidate) > max_tokens
          chunks << [ path, buffer.join("\n\n") ]
          buffer = [ buffer.last, paragraph ]
        else
          buffer << paragraph
        end
      end
      chunks << [ path, buffer.join("\n\n") ] if buffer.any?
      chunks
    end

    def estimate_tokens(text)
      (text.length / chars_per_token.to_f).ceil
    end
  end
end
