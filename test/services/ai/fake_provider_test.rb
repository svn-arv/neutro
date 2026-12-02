require "test_helper"

module AI
  class FakeProviderTest < ActiveSupport::TestCase
    setup { @provider = AI::FakeProvider.new }

    test "reports the pinned embedding dimension" do
      assert_equal 1024, @provider.embedding_dimensions
    end

    test "embeds each text as a deterministic unit vector with usage" do
      result = @provider.embed([ "voucher logic", "voucher logic", "payroll rules" ])

      first, second, third = result.vectors
      assert_equal 1024, first.size
      assert_equal first, second, "same text must embed identically"
      assert_not_equal first, third
      assert_in_delta 1.0, Math.sqrt(first.sum { |x| x * x }), 0.001
      assert_operator result.total_tokens, :>, 0
    end

    test "generates a deterministic cited answer with usage" do
      chunks = [ source_chunk("Voucher expiry is 30 days."), source_chunk("Codes are single-use.") ]

      generation = @provider.generate("what is the expiry?", chunks)

      assert_match "[1]", generation.text
      assert_match "[2]", generation.text
      assert_equal generation.text, @provider.generate("what is the expiry?", chunks).text
      assert_operator generation.total_tokens, :>, 0
    end
  end
end
