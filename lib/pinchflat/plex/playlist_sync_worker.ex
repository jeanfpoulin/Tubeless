defmodule Pinchflat.Plex.PlaylistSyncWorker do
  @moduledoc """
  Mirrors one playlist source into a Plex playlist. Enqueued by
  `Pinchflat.Plex.Sync.kickoff_playlist_sync/1` after downloads.
  """

  use Oban.Worker,
    queue: :default,
    tags: ["plex", "sources"]

  require Logger

  alias Pinchflat.Repo
  alias Pinchflat.Sources.Source
  alias Pinchflat.Plex.Sync

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"source_id" => source_id}}) do
    case Repo.get(Source, source_id) do
      nil ->
        :ok

      source ->
        case Sync.sync_playlist(source) do
          {:ok, summary} ->
            Logger.info(
              "Plex playlist '#{source.custom_name}': #{summary.matched} matched, " <>
                "#{length(summary.unmatched)} not in Plex, +#{summary.added} -#{summary.removed}"
            )

            :ok

          {:error, reason} ->
            {:error, reason}
        end
    end
  end
end
