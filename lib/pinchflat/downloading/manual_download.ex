defmodule Pinchflat.Downloading.ManualDownload do
  @moduledoc """
  Adds a single YouTube video to a source from a pasted link, then queues it for download.

  Accepts watch links from youtube.com, music.youtube.com, m.youtube.com and youtu.be,
  plus Shorts, live and embed links. The video ID is read from the link, so extra
  parameters such as playlist IDs are ignored. A bare 11-character video ID also works.

  The video's metadata is looked up with yt-dlp and stored on the source like any other
  indexed item. The item is then queued the same way a pending item is.
  """

  require Logger

  alias Pinchflat.Repo
  alias Pinchflat.Media
  alias Pinchflat.Media.MediaItem
  alias Pinchflat.Sources
  alias Pinchflat.Sources.Source
  alias Pinchflat.YtDlp.Media, as: YtDlpMedia
  alias Pinchflat.Downloading.DownloadingHelpers
  alias Pinchflat.Downloading.DownloadOptionBuilder

  @video_id_pattern ~r/\A[A-Za-z0-9_-]{11}\z/
  @youtube_path_kinds ~w(shorts live embed)

  @doc """
  Pulls the YouTube video ID out of a pasted link or bare ID.

  Returns {:ok, video_id} | :error
  """
  def video_id_from_input(input) when is_binary(input) do
    input = String.trim(input)

    if Regex.match?(@video_id_pattern, input) do
      {:ok, input}
    else
      url = if String.contains?(input, "://"), do: input, else: "https://" <> input
      video_id_from_url(URI.parse(url))
    end
  end

  def video_id_from_input(_input), do: :error

  @doc """
  Adds the video behind `input` to `source` and queues its download.

  Returns:
    * {:ok, %MediaItem{}, :queued} when the download was queued
    * {:ok, %MediaItem{}, :already_downloaded} when the video is already on disk
    * {:error, message} with a message suitable for showing to the user
  """
  def add(%Source{} = source, input) do
    # The download options are built from the source's media profile
    source = Repo.preload(source, :media_profile)

    with {:ok, video_id} <- parse_input(input),
         :ok <- ensure_downloads_enabled(source),
         {:ok, attrs} <- fetch_attributes(source, video_id),
         {:ok, media_item} <- save_media_item(source, attrs) do
      queue_download(media_item)
    end
  end

  defp parse_input(input) do
    case video_id_from_input(input) do
      {:ok, video_id} -> {:ok, video_id}
      :error -> {:error, "That doesn't look like a YouTube video link."}
    end
  end

  defp ensure_downloads_enabled(%Source{download_media: true}), do: :ok

  defp ensure_downloads_enabled(%Source{}) do
    {:error, "Turn on downloading for this source before adding videos to its queue."}
  end

  defp fetch_attributes(source, video_id) do
    url = "https://www.youtube.com/watch?v=#{video_id}"

    command_opts =
      [output: DownloadOptionBuilder.build_output_path_for(source)] ++
        DownloadOptionBuilder.build_quality_options_for(source)

    addl_opts = [use_cookies: Sources.use_cookies?(source, :metadata)]

    case YtDlpMedia.get_media_attributes(url, command_opts, addl_opts) do
      {:ok, %YtDlpMedia{} = attrs} ->
        {:ok, attrs}

      error ->
        Logger.warning("Manual download lookup failed for #{video_id}: #{inspect(error)}")
        {:error, "Couldn't look up that video. Check the link and try again."}
    end
  end

  defp save_media_item(source, attrs) do
    case Media.create_media_item_from_backend_attrs(source, attrs) do
      # The upsert's returned struct doesn't include columns it didn't set (such as a
      # file path from an earlier download), so read the stored row back
      {:ok, media_item} -> {:ok, Repo.reload!(media_item)}
      {:error, _changeset} -> {:error, "That video couldn't be saved to this source."}
    end
  end

  defp queue_download(%MediaItem{media_filepath: filepath} = media_item) when not is_nil(filepath) do
    {:ok, media_item, :already_downloaded}
  end

  defp queue_download(%MediaItem{} = media_item) do
    case DownloadingHelpers.kickoff_download_if_pending(media_item) do
      {:ok, _task} ->
        {:ok, media_item, :queued}

      # With no file on disk, the usual reason an item can't queue is that it is skipped
      # (prevented, culled, unavailable, or filtered out by the profile).
      {:error, :should_not_download} ->
        {:error, "\"#{media_item.title}\" is skipped for this source, so it can't be queued."}

      {:error, _reason} ->
        {:error, "That video is already queued."}
    end
  end

  defp video_id_from_url(%URI{host: host} = uri) when is_binary(host) do
    host = String.downcase(host)
    segments = String.split(uri.path || "", "/", trim: true)

    cond do
      host == "youtu.be" -> validate_id(List.first(segments))
      youtube_host?(host) -> youtube_path_id(segments, uri.query)
      true -> :error
    end
  end

  defp video_id_from_url(_uri), do: :error

  defp youtube_host?(host), do: host == "youtube.com" or String.ends_with?(host, ".youtube.com")

  defp youtube_path_id(["watch"], query) do
    case decode_query(query) do
      %{"v" => video_id} -> validate_id(video_id)
      _ -> :error
    end
  end

  defp youtube_path_id([kind, video_id | _], _query) when kind in @youtube_path_kinds, do: validate_id(video_id)
  defp youtube_path_id(_segments, _query), do: :error

  defp decode_query(nil), do: %{}

  defp decode_query(query) do
    URI.decode_query(query)
  rescue
    ArgumentError -> %{}
  end

  defp validate_id(video_id) when is_binary(video_id) do
    if Regex.match?(@video_id_pattern, video_id), do: {:ok, video_id}, else: :error
  end

  defp validate_id(_video_id), do: :error
end
