# Usage: bin/rails neutro:usage
#
# The one view that crosses accounts. Every page in the app is subdomain-scoped,
# so nothing in the browser can say which account spent the day the free pool
# shares.
namespace :neutro do
  desc "Questions and metered tokens per account, across the whole deployment"
  task usage: :environment do
    report = Actions::ReportDeploymentUsage.call

    puts "Questions on the deployment key today (#{Date.current}): #{report.shared_key_questions_today} request(s)"
    puts "Tokens are the month from #{report.period_start}."
    puts
    puts format("%-24s %-11s %9s %15s %15s  %s", "ACCOUNT", "STATUS", "QUESTIONS", "EMBED TOKENS", "GEN TOKENS", "KEY")
    report.rows.each do |row|
      puts format("%-24s %-11s %9d %15s %15s  %s", row.subdomain, row.status, row.questions_today,
                  row.embedding_tokens.to_fs(:delimited), row.generation_tokens.to_fs(:delimited),
                  row.own_key ? "own" : "shared")
      # On its own line rather than in a column: a note is a sentence someone
      # wrote, and a column wide enough to hold one would push the table apart.
      puts "  note: #{row.note}" if row.note.present?
    end
  end
end
