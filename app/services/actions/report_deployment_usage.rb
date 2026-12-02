module Actions
  # Every page is subdomain-scoped. This is that view as a report, not a page,
  # because cross-tenant viewing needs a role that outranks membership.
  class ReportDeploymentUsage
    Row = Data.define(:subdomain, :status, :note, :questions_today, :embedding_tokens, :generation_tokens, :own_key)
    Report = Data.define(:rows, :shared_key_questions_today, :period_start)

    def self.call
      period_start = Date.current.beginning_of_month
      rows = build_rows(period_start).sort_by { |row| [ -row.questions_today, row.subdomain ] }

      Report.new(rows: rows, period_start: period_start,
                 # Only accounts still on the deployment's key. Once every account is
                 # provisioned one of its own this reaches zero and can go.
                 shared_key_questions_today: rows.reject(&:own_key).sum(&:questions_today))
    end

    def self.build_rows(period_start)
      questions = AccountMeter.where(metric: "questions", period_start: Date.current)
                              .pluck(:account_id, :value).to_h
      tokens = AccountMeter.where(metric: %w[embedding_tokens generation_tokens], period_start: period_start)
                           .pluck(:account_id, :metric, :value)
                           .each_with_object(Hash.new { |hash, id| hash[id] = Hash.new(0) }) do |(id, metric, value), out|
                             out[id][metric] = value
                           end
      # Presence, without decrypting every key: the column is NULL when unset,
      # whatever the ciphertext of a set one looks like.
      own_keys = Account.where.not(ai_api_key: nil).pluck(:id).to_set

      # Nothing else in the app can see a restriction: it is set from a console,
      # and the account is only told that asking is off. This is where it shows.
      Account.pluck(:id, :subdomain, :status, :note).map do |id, subdomain, status, note|
        counted = tokens[id]
        Row.new(subdomain: subdomain, status: status, note: note,
                questions_today: questions.fetch(id, 0),
                embedding_tokens: counted["embedding_tokens"], generation_tokens: counted["generation_tokens"],
                own_key: own_keys.include?(id))
      end
    end
    private_class_method :build_rows
  end
end
