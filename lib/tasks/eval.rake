# Usage: bin/rails neutro:golden_corpus && bin/rails "neutro:eval[golden]"
# Or point eval at a real account to gauge that deployment: neutro:eval[acme]
#
# eval generates an answer for every question that clears the confidence gate,
# because coverage cannot be read off a distance. On the committed
# corpus that was 18.6k generation tokens per run, measured 2026-08-12.
#
# Naming a model scores that candidate rather than the adapter's pin, which is
# how a model earns its place in AI::GenerationModels:
#   bin/rails "neutro:eval[golden,anthropic/claude-haiku-4.5]"
namespace :neutro do
  desc "Load db/golden_corpus into its own account (default subdomain: golden)"
  task :golden_corpus, [ :subdomain ] => :environment do |_t, args|
    subdomain = args[:subdomain].presence || "golden"
    documents = Actions::SeedGoldenCorpus.call(subdomain: subdomain)

    puts "Seeded #{documents.size} documents into #{subdomain}"
    puts "Embedding runs in the background; wait for it before scoring."
  end

  desc "Score retrieval and coverage for an account against config/golden_set.yml"
  task :eval, [ :subdomain, :model ] => :environment do |_t, args|
    account = Account.find_by!(subdomain: args.fetch(:subdomain))
    entries = YAML.load_file(Rails.root.join("config/golden_set.yml"))
    model = args[:model].presence

    report = Actions::EvaluateGoldenSet.call(account: account, entries: entries, model: model)

    puts "Model: #{model || "the adapter's pin"}"
    puts "Golden set: #{report.hits}/#{report.total} hit (#{(report.hit_rate * 100).round(1)}%)"
    puts "Ranked first: #{report.top_hits}/#{report.total}, MRR #{report.mrr.round(3)}"
    report.misses.each { |m| puts "  MISS: #{m["question"].inspect} expected #{m["expected"].join(", ")}" }

    # Refusing an answerable question and answering an unanswerable one are
    # different faults, on different layers, so they are never added together.
    # A false gap sits on retrieval that already found the right document.
    # Counted out of what was scored, not out of what was asked. A capped question
    # is neither right nor wrong, and putting it on the correct side would report a
    # perfect score for a run that generated nothing.
    puts "Covered: #{report.covered}/#{report.covered + report.false_gaps.size} answered"
    report.false_gaps.each { |entry| puts "  FALSE GAP: #{entry["question"].inspect}" }

    # Only the entries someone wrote a fact for. A set carrying none says nothing
    # here rather than reporting a perfect score for questions nobody checked.
    if report.verified.positive? || report.wrong_answers.any?
      puts "Correct: #{report.verified}/#{report.verified + report.wrong_answers.size} carried the fact they were checked for"
      report.wrong_answers.each do |entry|
        puts "  WRONG: #{entry["question"].inspect} missing #{entry["missing"].join(", ")}"
        puts "    said: #{entry["answer"].to_s.squish.truncate(160)}"
      end
    end

    if report.negatives.positive?
      puts "Unanswerable: #{report.declined}/#{report.declined + report.false_answers.size} correctly declined"
      report.false_answers.each do |entry|
        puts "  ANSWERED ANYWAY: #{entry["question"].inspect} at distance #{entry["distance"].round(3)}"
      end
    end

    # Kept because the ceiling still decides what is worth generating for, and
    # because these two distances are the record of why it cannot decide coverage:
    # the nearest unanswerable sits closer than the farthest answerable.
    puts "Gate: ceiling #{Actions::AskKnowledge::CONFIDENCE_DISTANCE_CEILING} decides what to generate for, " \
         "not coverage. Farthest answerable #{report.farthest_positive&.round(3)}, " \
         "nearest unanswerable #{report.nearest_negative&.round(3)}"

    if report.capped.positive?
      puts "WARNING: #{report.capped} question(s) ran out of allowance and were scored for retrieval only."
    end

    if AI::Provider.for(account).is_a?(AI::FakeProvider)
      puts "Note: none of the above means anything on the fake provider. It puts any two distinct"
      puts "strings near-orthogonal, so the gate declines everything and every answerable question"
      puts "reads as a false gap."
    end
  end
end
