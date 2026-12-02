class Query < ApplicationRecord
  belongs_to :account

  belongs_to :user, optional: true

  validates :question, presence: true

  # Ranks unanswered questions by frequency (grouped on normalized text).
  # answered=false only when corpus fell short, not when capped.
  def shortfall
    # First, because it is the only one a person decided. Retrieval failing and a
    # reader saying the answer was wrong are different investigations.
    return :marked_unhelpful if marked_unhelpful
    return :nothing_retrieved if nearest_chunk_distance.nil?
    return :nothing_close if nearest_chunk_distance > Actions::AskKnowledge::CONFIDENCE_DISTANCE_CEILING

    :not_covered
  end

  def self.gaps
    where(answered: false).or(where(helpful: false))
      .group(Arel.sql("lower(btrim(question))"))
      .order(Arel.sql("count(*) DESC, max(created_at) DESC"))
      .select(Arel.sql(<<~SQL.squish))
        min(btrim(question)) AS question,
        count(*) AS times_asked,
        max(created_at) AS last_asked_at,
        min(retrieval_confidence) AS nearest_chunk_distance,
        bool_or(NOT helpful) AS marked_unhelpful
      SQL
  end
end
