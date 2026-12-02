class ApplicationJob < ActiveJob::Base
  # Polynomial backoff: steady retry beat keeps busy upstream busy.
  UPSTREAM_ATTEMPTS = 5

  retry_on AI::Provider::TransientFailure, wait: :polynomially_longer, attempts: UPSTREAM_ATTEMPTS do |job, error|
    job.upstream_gave_up(error)
  end

  discard_on ActiveJob::DeserializationError

  # Attempts exhausted; subclasses must settle their row or error surfaces.
  def upstream_gave_up(error)
    raise error
  end
end
