defmodule Pinchflat.Plex.API do
  @moduledoc """
  The Plex library and playlist operations Tubeless needs, built on
  `Pinchflat.Plex.Client`.

  A `conn` is `%{url: base_url, token: token}`, built from the Plex settings.
  Every function returns {:ok, value} | {:error, reason}, or :ok where there is no value.
  """

  alias Pinchflat.Plex.Client

  @track_type 10
  @page_size 500
  # Plex takes many items per request; batching keeps URIs a manageable size.
  @batch_size 100

  @doc "The machine identifier of the server, needed to build playlist item URIs."
  def machine_identifier(conn) do
    with {:ok, body} <- call(conn, :get, "/", []) do
      case get_in(body, ["MediaContainer", "machineIdentifier"]) do
        nil -> {:error, "Plex did not report a machine identifier"}
        id -> {:ok, id}
      end
    end
  end

  @doc "Keys of every music (artist-type) library section."
  def music_section_keys(conn) do
    with {:ok, body} <- call(conn, :get, "/library/sections", []) do
      keys =
        body
        |> directories()
        |> Enum.filter(&(&1["type"] == "artist"))
        |> Enum.map(& &1["key"])
        |> Enum.reject(&is_nil/1)

      {:ok, keys}
    end
  end

  @doc "Asks Plex to scan one folder within a section, not the whole library."
  def refresh_path(conn, section_key, path) do
    with {:ok, _body} <- call(conn, :get, "/library/sections/#{section_key}/refresh", path: path), do: :ok
  end

  @doc """
  Every track in a section with the file path(s) Plex stores for it.

  Returns {:ok, [%{rating_key: String.t(), files: [String.t()]}]}.
  """
  def list_tracks(conn, section_key), do: list_tracks(conn, section_key, 0, [])

  defp list_tracks(conn, section_key, offset, acc) do
    params = [type: @track_type, "X-Plex-Container-Start": offset, "X-Plex-Container-Size": @page_size]

    with {:ok, body} <- call(conn, :get, "/library/sections/#{section_key}/all", params) do
      container = body["MediaContainer"] || %{}
      tracks = container |> Map.get("Metadata", []) |> Enum.map(&track_from/1)
      acc = [tracks | acc]
      total = Map.get(container, "totalSize", 0)
      next = offset + @page_size

      if tracks == [] or next >= total,
        do: {:ok, acc |> Enum.reverse() |> List.flatten()},
        else: list_tracks(conn, section_key, next, acc)
    end
  end

  defp track_from(metadata) do
    files =
      for media <- metadata["Media"] || [],
          part <- media["Part"] || [],
          file = part["file"],
          not is_nil(file),
          do: file

    %{rating_key: to_string(metadata["ratingKey"]), files: files}
  end

  @doc "The ratingKey of an audio playlist with this exact title, or nil."
  def find_playlist_key(conn, title) do
    with {:ok, body} <- call(conn, :get, "/playlists", []) do
      match =
        body
        |> metadata()
        |> Enum.find(fn m -> m["title"] == title and Map.get(m, "playlistType", "audio") == "audio" end)

      {:ok, match && to_string(match["ratingKey"])}
    end
  end

  @doc "The items in a playlist as [%{rating_key, item_id}]. item_id is what Plex needs for removal."
  def playlist_items(conn, playlist_key) do
    with {:ok, body} <- call(conn, :get, "/playlists/#{playlist_key}/items", []) do
      items =
        body
        |> metadata()
        |> Enum.map(&%{rating_key: to_string(&1["ratingKey"]), item_id: to_string(&1["playlistItemID"])})

      {:ok, items}
    end
  end

  @doc "Creates an audio playlist holding the given ratingKeys. Returns {:ok, playlist_key}."
  def create_playlist(conn, machine_id, title, rating_keys) do
    {first, rest} = Enum.split(rating_keys, @batch_size)
    params = [type: "audio", title: title, smart: 0, uri: build_uri(machine_id, first)]

    with {:ok, body} <- call(conn, :post, "/playlists", params) do
      case metadata(body) do
        [created | _] ->
          key = to_string(created["ratingKey"])

          with :ok <- add_items(conn, machine_id, key, rest), do: {:ok, key}

        [] ->
          {:error, "Plex did not return the new playlist"}
      end
    end
  end

  @doc "Appends ratingKeys to a playlist, in batches."
  def add_items(conn, machine_id, playlist_key, rating_keys) do
    rating_keys
    |> Enum.chunk_every(@batch_size)
    |> Enum.reduce_while(:ok, fn batch, :ok ->
      case call(conn, :put, "/playlists/#{playlist_key}/items", uri: build_uri(machine_id, batch)) do
        {:ok, _} -> {:cont, :ok}
        error -> {:halt, error}
      end
    end)
  end

  @doc "Removes playlist entries by their playlist item ids."
  def remove_items(conn, playlist_key, item_ids) do
    Enum.reduce_while(item_ids, :ok, fn item_id, :ok ->
      case call(conn, :delete, "/playlists/#{playlist_key}/items/#{item_id}", []) do
        {:ok, _} -> {:cont, :ok}
        error -> {:halt, error}
      end
    end)
  end

  @doc "The `server://` URI Plex expects when adding library tracks to a playlist."
  def build_uri(machine_id, rating_keys) do
    "server://#{machine_id}/com.plexapp.plugins.library/library/metadata/#{Enum.join(rating_keys, ",")}"
  end

  defp call(conn, method, path, params) do
    Client.impl().request(method, conn.url, path, params, conn.token)
  end

  defp directories(body), do: get_in(body, ["MediaContainer", "Directory"]) || []
  defp metadata(body), do: get_in(body, ["MediaContainer", "Metadata"]) || []
end
