defmodule Pinchflat.Plex.PathMapper do
  @moduledoc """
  Translates a path as Tubeless sees it into the path Plex stores for the same file.

  Tubeless and Plex often mount the same folder at different paths, for example
  `/downloads/music` here and `/media/music` in Plex. With the local prefix blank,
  the path is used unchanged.
  """

  @doc """
  Replaces `local_prefix` with `server_prefix` when `path` sits under `local_prefix`.
  Otherwise returns `path` unchanged.

      iex> to_plex("/downloads/music/Queen/a.mp3", "/downloads/music", "/media/music")
      "/media/music/Queen/a.mp3"
  """
  def to_plex(path, local_prefix, _server_prefix) when local_prefix in [nil, ""], do: path

  def to_plex(path, local_prefix, server_prefix) do
    local = String.trim_trailing(local_prefix, "/")
    server = String.trim_trailing(server_prefix || "", "/")

    cond do
      path == local -> server
      String.starts_with?(path, local <> "/") -> server <> String.replace_prefix(path, local, "")
      true -> path
    end
  end
end
