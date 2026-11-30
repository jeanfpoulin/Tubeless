defmodule Pinchflat.Plex.RefreshWorker do
  @moduledoc """
  Asks Plex to scan the folder a download was written to, so the new file appears in
  the library. Enqueued by `Pinchflat.Plex.Sync.kickoff_refresh/1`.
  """

  use Oban.Worker,
    queue: :default,
    tags: ["plex"]

  alias Pinchflat.Plex.Sync

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"path" => path}}) do
    Sync.refresh_directory(path)
  end
end
