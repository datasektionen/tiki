defmodule Tiki.Workers.AnonymizeFormsWorker do
  @moduledoc """
  Anonymises the form answers of every event that is past its
  `Tiki.Forms.anonymization_date/1`. Runs daily (see the Oban cron config). Safe to
  run again: responses that are already anonymised are skipped, and answers filled
  in after an earlier run are anonymised by the next one.
  """
  use Oban.Worker, queue: :default, max_attempts: 3

  @impl Oban.Worker
  def perform(_job) do
    Enum.each(Tiki.Forms.events_to_anonymize(), &Tiki.Forms.anonymize_responses/1)
  end
end
