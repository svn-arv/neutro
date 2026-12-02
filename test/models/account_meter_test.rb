require "test_helper"

class AccountMeterTest < ActiveSupport::TestCase
  setup { @account = Account.create!(name: "Acme", subdomain: "acme") }

  # Tokens are a monthly bill and questions are a daily rhythm, so the two land in
  # differently sized buckets. Storing the period makes an old row readable if a
  # metric's period ever changes.
  test "a metric decides how wide its bucket is" do
    assert_equal Date.current.beginning_of_month, AccountMeter.period_start_for("generation_tokens")
    assert_equal Date.current.beginning_of_month, AccountMeter.period_start_for("embedding_tokens")
    assert_equal Date.current, AccountMeter.period_start_for("questions")
  end

  test "recording twice in one period adds to a single row" do
    AccountMeter.record(account: @account, metric: "generation_tokens", by: 40)
    AccountMeter.record(account: @account, metric: "generation_tokens", by: 2)

    assert_equal 1, @account.meters.where(metric: "generation_tokens").count
    assert_equal 42, @account.meters.find_by(metric: "generation_tokens").value
  end

  test "two metrics are two rows, not two columns" do
    AccountMeter.record(account: @account, metric: "generation_tokens", by: 40)
    AccountMeter.record(account: @account, metric: "questions")

    assert_equal 2, @account.meters.count
    assert_equal 1, @account.meters.find_by(metric: "questions").value
  end

  # A typo would otherwise create a metric nothing reads and silently lose the count.
  test "a metric nothing defined is refused" do
    assert_raises(ArgumentError) { AccountMeter.record(account: @account, metric: "genration_tokens") }
    assert_not AccountMeter.new(account: @account, metric: "nonsense", period: "day",
                                period_start: Date.current).valid?
  end

  test "closing an organization takes its meters with it" do
    AccountMeter.record(account: @account, metric: "questions")

    assert_difference -> { AccountMeter.count }, -1 do
      @account.destroy!
    end
  end
end
