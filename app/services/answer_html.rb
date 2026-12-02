# Renders markdown answers: parsed without raw HTML, sanitized against allow list, then citations linked.
class AnswerHtml
  TAGS = %w[p br strong em del code pre blockquote ul ol li h1 h2 h3 h4 a table thead tbody tr th td hr].freeze
  ATTRIBUTES = %w[href title].freeze

  OPTIONS = {
    render: { hardbreaks: true, unsafe: false },
    extension: { table: true, strikethrough: true, autolink: true }
  }.freeze

  # Citations inside code spans are array indexes, not sources.
  CODE_SPAN = /(<code[^>]*>.*?<\/code>|<pre[^>]*>.*?<\/pre>)/m
  # Models combine citations: "[1]", "[1, 2]", "[2,3]", "[4-5]" all appear.
  CITATION_NUMBERS = /\s*\d+(?:\s*[,\-–]\s*\d+)*\s*/
  # Some models use full-width 【】 brackets. Each pair matched whole prevents half-pairs from linking.
  CITATION = /(?:\[#{CITATION_NUMBERS}\]|【#{CITATION_NUMBERS}】)/
  NUMBER = /\d+/

  class << self
    # linked: false for older answers. Only the newest owns the evidence pane.
    def call(markdown, linked: true)
      html = Commonmarker.to_html(markdown.to_s, options: OPTIONS)
      clean = sanitizer.sanitize(html, tags: TAGS, attributes: ATTRIBUTES)
      (linked ? link_citations(clean) : clean).html_safe
    end

    private

    def link_citations(html)
      html.split(CODE_SPAN).map do |part|
        next part if part.start_with?("<code", "<pre")
        part.gsub(CITATION) { |group| linked_group(group) }
      end.join
    end

    # Lone [1] links whole. Lists keep punctuation and link each number.
    def linked_group(group)
      numbers = group.scan(NUMBER)
      return link(numbers.first, group) if numbers.one?

      group.gsub(NUMBER) { |n| link(n, n) }
    end

    def link(number, label)
      %(<a href="#source-#{number}" class="citation">#{label}</a>)
    end

    def sanitizer
      @sanitizer ||= Rails::HTML5::SafeListSanitizer.new
    end
  end
end
