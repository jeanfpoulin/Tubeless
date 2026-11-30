defmodule Pinchflat.Plex.SourceSyncWorker do
  @moduledoc """
  Runs a manual "Sync to Plex" for one source, or for every source. Enqueued by
  `Pinchflat.Plex.Sync.sync_source_now/1` and `sync_all_now/0`.

  It scans each folder holding the source's downloads and mirrors playlist sources.
  The work happens inside this one job, rather than as a job per folder, so the button
  writes to the database once. Queuing one job per folder made the request compete with
  the scans for SQLite's write lock and fail with "Database busy".
  """

  use Oban.Worker,
    queue: :default,
    max_attempts: 3,
    tags: ["plex"]

  alias Pinchflat.Repo
  alias Pinchflat.Sources.Source
  alias Pinchflat.Plex.Sync

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"source_id" => source_id}}) do
    case Repo.get(Source, source_id) do
      nil -> :ok
      source -> Sync.run_source_sync(source)
    end
  end

  def perform(%Oban.Job{args: %{"all" => true}}) do
    Repo.all(Source)
    |> Enum.map(&Sync.run_source_sync/1)
    |> Enum.find(:ok, &match?({:error, _}, &1))
  end
end
