require "test_helper"

class ChunkerTest < ActiveSupport::TestCase
  test "a document without headings is one chunk with an empty path" do
    chunks = Chunker.chunk("Just some prose.\n\nMore prose.")

    assert_equal 1, chunks.size
    assert_equal "", chunks.first.heading_path
    assert_match "Just some prose.", chunks.first.content
    assert_equal 0, chunks.first.position
  end

  test "splits on headings and records the heading path" do
    md = <<~MD
      # Engineering

      Team-level intro.

      ## Vouchers

      Vouchers expire after 30 days.
    MD

    chunks = Chunker.chunk(md)

    assert_equal 2, chunks.size
    assert_equal "Engineering", chunks[0].heading_path
    assert_match "Team-level intro.", chunks[0].content
    assert_equal "Engineering › Vouchers", chunks[1].heading_path
    assert_match "expire after 30 days", chunks[1].content
    assert_match "## Vouchers", chunks[1].content, "the heading line stays in the chunk for embedding context"
  end

  test "the path resets when a higher-level heading appears" do
    md = "# A\n\nbody a\n\n## B\n\nbody b\n\n# C\n\nbody c\n"

    chunks = Chunker.chunk(md)

    assert_equal [ "A", "A › B", "C" ], chunks.map(&:heading_path)
  end

  test "heading-only sections produce no chunks" do
    chunks = Chunker.chunk("# Empty\n\n# Full\n\ncontent here\n")

    assert_equal [ "Full" ], chunks.map(&:heading_path)
  end

  test "an oversized section splits on paragraph boundaries with one-paragraph overlap" do
    paragraphs = 8.times.map { |i| "Paragraph #{i} " + ("lorem ipsum dolor sit amet " * 30) }
    md = "# Big\n\n" + paragraphs.join("\n\n")

    chunks = Chunker.chunk(md)

    assert_operator chunks.size, :>, 1
    chunks.each { |c| assert_operator c.token_count, :<=, Chunker.max_tokens }
    assert_equal chunks.map(&:heading_path).uniq, [ "Big" ]

    first_tail = chunks[0].content.split(/\n{2,}/).last
    assert chunks[1].content.start_with?(first_tail), "second chunk must begin with the first chunk's last paragraph"

    assert_equal (0...chunks.size).to_a, chunks.map(&:position)
  end

  test "token counts are positive estimates" do
    chunk = Chunker.chunk("small text").first
    assert_operator chunk.token_count, :>, 0
  end

  test "a smaller ceiling splits the same section into more chunks" do
    md = "# Big\n\n" + 8.times.map { |i| "Paragraph #{i} " + ("lorem ipsum dolor sit amet " * 30) }.join("\n\n")

    at_512 = with_setting(:chunk_max_tokens, 512) { Chunker.chunk(md) }
    at_128 = with_setting(:chunk_max_tokens, 128) { Chunker.chunk(md) }

    assert_operator at_128.size, :>, at_512.size
    assert_operator at_128.map(&:token_count).max, :<, at_512.map(&:token_count).max
  end

  # The ceiling is a target, not a guarantee: split_oversized only breaks between
  # paragraphs, so a ceiling under the longest paragraph is quietly exceeded.
  test "a paragraph longer than the ceiling is never split mid-paragraph" do
    chunks = with_setting(:chunk_max_tokens, 50) { Chunker.chunk("lorem ipsum dolor sit amet " * 60) }

    assert_equal 1, chunks.size
    assert_operator chunks.first.token_count, :>, 50
  end

  # The estimate is characters over this divisor, so raising it reports fewer tokens
  # for the same text and lets more of it into one chunk.
  test "the characters-per-token divisor moves the token estimate" do
    text = "x" * 400

    assert_equal 100, with_setting(:chunk_chars_per_token, 4) { Chunker.chunk(text).first.token_count }
    assert_equal 50, with_setting(:chunk_chars_per_token, 8) { Chunker.chunk(text).first.token_count }
  end
end
