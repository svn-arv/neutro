require "test_helper"

class SettingTest < ActiveSupport::TestCase
  test "chunking falls back to the values the corpus was built on" do
    assert_equal 512, Setting.chunk_max_tokens
    assert_equal 4, Setting.chunk_chars_per_token
  end

  # Zero divides by zero in Chunker.estimate_tokens and raises FloatDomainError on
  # every embed, deployment-wide. The whole point of the row is that someone edits it.
  test "a chunk size that would break embedding is refused" do
    [ 0, -1 ].each do |bad|
      assert_raises(ActiveRecord::RecordInvalid, "#{bad} tokens should be refused") { Setting.chunk_max_tokens = bad }
      assert_raises(ActiveRecord::RecordInvalid, "#{bad} chars should be refused") { Setting.chunk_chars_per_token = bad }
    end

    assert_equal 512, Setting.chunk_max_tokens
  end
end
