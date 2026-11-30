defmodule Pinchflat.Plex.Sync do
  @moduledoc """
  Keeps a Plex server in step with Tubeless:

    * after a download, asks Plex to scan that folder so the file shows up in the library
    * for playlist sources, mirrors the source's downloaded items, in order, into a
      Plex playlist of the same name

  Tracks are matched to Plex by file path. The path Tubeless stored is translated with
  `Pinchflat.Plex.PathMapper` and looked up in an index built from Plex's own file
  paths. That is an exact match, unlike the fuzzy title search in the old
  `plex_import.py` script.

  Nothing is sent to Plex unless the integration is enabled with a URL and token.
  """

  import Ecto.Query, warn: false

  alias Pinchflat.Repo
  alias Pinchflat.Settings
  alias Pinchflat.Media.MediaItem
  alias Pinchflat.Sources.Source
  alias Pinchflat.Plex.API
  alias Pinchflat.Plex.PathMapper
  alias Pinchflat.Plex.SyncPlan
  alias Pinchflat.Plex.PlaylistSyncWorker
  alias Pinchflat.Plex.RefreshWorker

  # Coalesces bursts of downloads into one run. Same idea as PodcastExportWorker.
  @debounce_seconds 30
  @unique [period: :infinity, states: [:available, :scheduled, :retryable]]

  @doc "True when the Plex integration is switched on and has a URL and token."
  def enabled? do
    Settings.get!(:plex_enabled) == true and present?(Settings.get!(:plex_url)) and present?(Settings.get!(:plex_token))
  end

  @doc """
  Queues a debounced library scan of the folder holding this media item's file.
  No-op when the integration is off.
  """
  def kickoff_refresh(%MediaItem{media_filepath: path}) when is_binary(path) do
    if enabled?() do
      %{path: Path.dirname(path)}
      |> RefreshWorker.new(schedule_in: @debounce_seconds, unique: @unique)
      |> Oban.insert()
    else
      :ok
    end
  end

  def kickoff_refresh(_media_item), do: :ok

  @doc """
  Queues a debounced playlist sync for a playlist source. No-op unless the integration
  is on, playlist sync is enabled, and the source is a playlist.
  """
  def kickoff_playlist_sync(%Source{collection_type: :playlist, id: source_id}) do
    if enabled?() and Settings.get!(:plex_sync_playlists) == true do
      %{source_id: source_id}
      |> PlaylistSyncWorker.new(schedule_in: @debounce_seconds, unique: @unique)
      |> Oban.insert()
    else
      :ok
    end
  end

  def kickoff_playlist_sync(_source), do: :ok

  @doc """
  Checks that the configured Plex server answers. Used by the Settings Test button.

  Returns :ok | {:error, String.t()}
  """
  def test_connection do
    cond do
      not present?(Settings.get!(:plex_url)) -> {:error, "Set the Plex URL first"}
      not present?(Settings.get!(:plex_token)) -> {:error, "Set the Plex token first"}
      true -> with {:ok, _id} <- API.machine_identifier(conn()), do: :ok
    end
  end

  @doc """
  Asks Plex to scan `directory` in every music section. Plex ignores paths outside a
  section, so scanning all of them is safe.

  Returns :ok | {:error, String.t()}
  """
  def refresh_directory(directory) do
    plex_dir = PathMapper.to_plex(directory, local_path(), server_path())

    with {:ok, section_keys} <- API.music_section_keys(conn()) do
      Enum.reduce_while(section_keys, :ok, fn key, :ok ->
        case API.refresh_path(conn(), key, plex_dir) do
          :ok -> {:cont, :ok}
          error -> {:halt, error}
        end
      end)
    end
  end

  @doc """
  Mirrors a playlist source's downloaded items into a Plex playlist named after the source.

  Items are ordered by `playlist_index`. Items that are unavailable or culled are left out,
  and a replacement item (see `replace_unavailable_media`) takes its original's place.
  Items Plex has not scanned yet are counted as unmatched.

  Returns {:ok, %{matched: n, unmatched: [title], added: n, removed: n}} | {:error, String.t()}
  """
  def sync_playlist(%Source{} = source) do
    c = conn()

    with {:ok, machine_id} <- API.machine_identifier(c),
         {:ok, section_keys} <- API.music_section_keys(c),
         {:ok, index} <- build_index(c, section_keys) do
      items = downloaded_items(source)
      pairs = Enum.map(items, &{&1.title, PathMapper.to_plex(&1.media_filepath, local_path(), server_path())})
      {keys, unmatched} = SyncPlan.resolve(pairs, index)

      with {:ok, playlist_key} <- ensure_playlist(c, machine_id, source.custom_name, keys),
           {:ok, changes} <- apply_changes(c, machine_id, playlist_key, keys) do
        {:ok, Map.merge(changes, %{matched: length(keys), unmatched: unmatched})}
      end
    end
  end

  # Maps each Plex file path to its ratingKey, across every music section. The first section wins if
  # the same file appears twice.
  defp build_index(c, section_keys) do
    Enum.reduce_while(section_keys, {:ok, %{}}, fn key, {:ok, acc} ->
      case API.list_tracks(c, key) do
        {:ok, tracks} ->
          acc = Enum.reduce(tracks, acc, fn track, acc -> add_files(acc, track) end)
          {:cont, {:ok, acc}}

        error ->
          {:halt, error}
      end
    end)
  end

  defp add_files(acc, %{rating_key: key, files: files}) do
    Enum.reduce(files, acc, fn file, acc -> Map.put_new(acc, file, key) end)
  end

  defp ensure_playlist(c, machine_id, title, keys) do
    case API.find_playlist_key(c, title) do
      {:ok, nil} when keys == [] -> {:ok, nil}
      {:ok, nil} -> API.create_playlist(c, machine_id, title, keys)
      {:ok, key} -> {:ok, key}
      error -> error
    end
  end

  defp apply_changes(_c, _machine_id, nil, _keys), do: {:ok, %{added: 0, removed: 0}}

  defp apply_changes(c, machine_id, playlist_key, keys) do
    with {:ok, current} <- API.playlist_items(c, playlist_key) do
      %{add: add, remove: remove} = SyncPlan.diff(keys, current, Settings.get!(:plex_remove_stale) == true)

      with :ok <- API.add_items(c, machine_id, playlist_key, add),
           :ok <- API.remove_items(c, playlist_key, remove) do
        {:ok, %{added: length(add), removed: length(remove)}}
      end
    end
  end

  defp downloaded_items(%Source{id: source_id}) do
    Repo.all(
      from(mi in MediaItem,
        where:
          mi.source_id == ^source_id and not is_nil(mi.media_filepath) and is_nil(mi.unavailable_at) and
            is_nil(mi.culled_at),
        order_by: [asc: mi.playlist_index, asc: mi.id],
        select: %{title: mi.title, media_filepath: mi.media_filepath}
      )
    )
  end

  defp conn, do: %{url: Settings.get!(:plex_url), token: Settings.get!(:plex_token)}
  defp local_path, do: Settings.get!(:plex_local_path)
  defp server_path, do: Settings.get!(:plex_server_path)

  defp present?(value), do: is_binary(value) and String.trim(value) != ""
end
