module Actions
  # Fills in answer asynchronously in a job so it appears before retrieval/generation.
  class AnswerQuestion
    EXCERPT_LENGTH = 320

    # Characters not milliseconds, so write frequency scales with content not speed.
    FLUSH_EVERY = 120

    # Raised out of the streaming block, which is the only place a stop can be
    # noticed while the model is still writing.
    Stopped = Class.new(StandardError)

    def self.call(answer:, provider: nil)
      return answer unless answer.pending?

      conversation = answer.conversation
      flushed = 0
      begin
        result = AskKnowledge.call(account: answer.account, conversation: conversation,
                                   question: question_for(answer), provider: provider) do |text|
          next if text.length - flushed < FLUSH_EVERY
          raise Stopped if answer.reload.stopped?

          answer.update_column(:content, text)
          answer.broadcast_progress
          flushed = text.length
        end
      rescue Stopped
        # Clear partial text; a stopped exchange records no answer.
        answer.update!(content: nil)
        return answer
      end

      # Record query before honoring stop; coverage matters to gap log regardless.
      # Separate rescue so logging failure doesn't discard the generated text.
      begin
        query = RecordQuery.call(account: answer.account, user: answer.user, question: result.question,
                                 retrieval_confidence: result.nearest_distance,
                                 answered: result.answered)
        # update_column skips callbacks; answer is mid-flight and pending.
        answer.update_column(:query_id, query.id)
      rescue StandardError => e
        Rails.logger.error("RecordQuery failed for chat_message ##{answer.id}: #{e.class}: #{e.message}")
      end

      # Check after generation (the long part); last moment to honor a stop.
      if answer.reload.stopped?
        answer.update!(content: nil)
        return answer
      end

      # Keep sources even when capped/restricted; retrieval ran and cost nothing.
      if result.restricted || result.capped
        answer.update!(status: result.restricted ? :restricted : :capped,
                       sources: result.chunks.map { |chunk| source_for(chunk) })
        return answer
      end

      answer.update!(
        status: result.answered ? :answered : :declined,
        # Empty when gate declined before generation. Model refusals are kept
        # because they can cite the sources, unlike a bare no.
        content: result.answer.presence,
        sources: result.chunks.map { |chunk| source_for(chunk) }
      )
      answer
    rescue AI::Provider::TransientFailure
      # Re-raise so job can retry; settling the row would leave nothing to retry.
      raise
    rescue StandardError => e
      Rails.logger.error("AnswerQuestion failed for chat_message ##{answer.id}: #{e.class}: #{e.message}")
      # The question stays. Losing it as well would take the reader's own words
      # away over a fault that was never theirs.
      answer.update!(status: :failed) if answer.reload.pending?
      answer
    end

    def self.question_for(answer)
      ChatMessage.thread_for(conversation: answer.conversation)
                 .where(role: :question).where("created_at <= ?", answer.created_at)
                 .last&.content
    end
    private_class_method :question_for

    # Denormalized on purpose: chunk rows are replaced on every re-embed, so a
    # transcript that pointed at them would rot. This is what the reader saw.
    def self.source_for(chunk)
      {
        "document_id" => chunk.document_id,
        "title" => chunk.document.title,
        "heading_path" => chunk.heading_path,
        "excerpt" => chunk.content.to_s.truncate(EXCERPT_LENGTH, separator: " ")
      }
    end
    private_class_method :source_for
  end
end
