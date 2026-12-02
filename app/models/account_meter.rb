class AccountMeter < ApplicationRecord
  belongs_to :account

  # Tokens are a monthly bill, questions a daily rhythm. Nothing here enforces a
  # ceiling: an account's own upstream key does that, this is for the usage page.
  PERIODS = { "embedding_tokens" => :month, "generation_tokens" => :month, "questions" => :day }.freeze

  validates :metric, inclusion: { in: PERIODS.keys }
  validates :period, :period_start, presence: true
  validates :period_start, uniqueness: { scope: %i[account_id metric] }

  def self.period_start_for(metric)
    case PERIODS.fetch(metric.to_s) { raise ArgumentError, "no metric named #{metric}" }
    in :month then Date.current.beginning_of_month
    in :day then Date.current
    end
  end

  def self.record(account:, metric:, by: 1)
    metric = metric.to_s
    row = account.meters.find_or_create_by!(metric: metric, period_start: period_start_for(metric)) do |meter|
      meter.period = PERIODS.fetch(metric).to_s
    end
    row.increment!(:value, by) if by.positive?
    row
  rescue ActiveRecord::RecordNotUnique
    retry
  end
end
