defmodule Pinchflat.Repo.Migrations.AddPruneTimestampIndexesToObanJobs do
  use Ecto.Migration

  # The Oban Pruner deletes terminal jobs (completed/cancelled/discarded) older
  # than `max_age`, filtering on the corresponding timestamp column. Oban's
  # Lite-engine index only covers (state, queue, priority, scheduled_at, id), so
  # on a large `oban_jobs` table the prune degrades into a full-table scan that
  # holds the write lock for seconds on every run. These indexes let each branch
  # of the prune query seek straight to the timestamp instead.
  def change do
    create index(:oban_jobs, [:completed_at], name: "oban_jobs_completed_at_index")
    create index(:oban_jobs, [:cancelled_at], name: "oban_jobs_cancelled_at_index")
    create index(:oban_jobs, [:discarded_at], name: "oban_jobs_discarded_at_index")
  end
end
