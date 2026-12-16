defmodule Pinchflat.Downloading.AlternativeMediaFinder do
  @moduledoc """
  Replaces a media item whose video is unavailable with a playable alternative.

  Some playlists (notably YouTube Music ones) contain entries whose video is
  removed or only playable on YouTube Music, so the regular YouTube watch page
  returns "Video unavailable". When the `replace_unavailable_media` setting is on,
  `replace/2` searches regular YouTube for the same song and, if it finds a
  suitable candidate:

    1. creates a new media item for the candidate in the same source (so it
       downloads through the normal path and gets the normal file name),
    2. marks the original item unavailable (`unavailable_reason` names the
       replacement) and stops retrying it.

  A candidate is only accepted when all of these hold:

    * its normalized title closely matches the original title,
    * its duration is within `@duration_tolerance_seconds` of the original (when
      the original duration is known; otherwise the titles must match exactly),
    * its video id is not already a media item in the same source,
    * yt-dlp can resolve its metadata (a cheap proxy for "playable").

  Searching regular YouTube (not the YouTube Music catalog) is deliberate: the
  download path uses yt-dlp against regular YouTube, so candidates from there are
  the ones it can actually fetch.
  """

  require Logger

  import Ecto.Query, warn: false

  alias Pinchflat.Repo
  alias Pinchflat.Media
  alias Pinchflat.Media.MediaItem
  alias Pinchflat.YtDlp.Media, as: YtDlpMedia
  alias Pinchflat.YtDlp.MediaCollection
  alias Pinchflat.Downloading.MediaDownloadWorker

  @search_size 10
  @duration_tolerance_seconds 3
  @min_title_similarity 0.8

  @doc """
  Attempts to replace an unavailable media item with a playable alternative.

  `reason` is the yt-dlp error message that made the original unavailable. It is
  recorded on the original item.

  Returns {:ok, %MediaItem{}} with the newly created replacement item, or :none
  when no suitable candidate was found.
  """
  def replace(%MediaItem{} = media_item, reason) do
    media_item = Repo.preload(media_item, :source)

    case find_candidate(media_item) do
      nil ->
        :none

      candidate ->
        {:ok, replacement} = create_replacement(media_item, candidate)
        mark_original_replaced(media_item, replacement, reason)

        Logger.info(
          "Replaced unavailable media item ##{media_item.id} (#{media_item.media_id}) " <>
            "with ##{replacement.id} (#{replacement.media_id})"
        )

        # The replacement is a regular item, so it downloads like any other. It is
        # enqueued with `replacement_allowed: false` so that, if it also turns out to
        # be unavailable, we don't start a chain of replacements.
        MediaDownloadWorker.kickoff_with_task(replacement, %{"replacement_allowed" => false})

        {:ok, replacement}
    end
  end

  @doc """
  Returns true if a yt-dlp search candidate is an acceptable replacement for the
  original media item. Pure (no I/O), so it can be unit tested directly.
  """
  def acceptable?(%YtDlpMedia{} = candidate, %MediaItem{} = original, existing_media_ids) do
    candidate.media_id != nil and
      candidate.media_id != original.media_id and
      candidate.media_id not in existing_media_ids and
      title_matches?(candidate.title, original.title) and
      duration_matches?(candidate.duration_seconds, original)
  end

  @doc """
  Normalizes a title for comparison: lowercases, removes "(...)" and "[...]"
  sections (e.g. "(Official Video)", "[Remix]"), and collapses punctuation and
  whitespace.
  """
  def normalize(nil), do: ""

  def normalize(text) do
    text
    |> String.downcase()
    |> String.replace(~r/\([^)]*\)/, " ")
    |> String.replace(~r/\[[^\]]*\]/, " ")
    |> String.replace("&", " and ")
    |> String.replace(~r/[^0-9a-z\s]/u, " ")
    |> String.replace(~r/\s+/, " ")
    |> String.trim()
  end

  defp find_candidate(%MediaItem{} = media_item) do
    query = normalize(media_item.title)

    if query == "" do
      nil
    else
      existing_media_ids = existing_media_ids(media_item.source)

      # Search results are fetched as a single yt-dlp invocation; ytsearch<N> is
      # yt-dlp's built-in YouTube search.
      case MediaCollection.get_media_attributes_for_collection("ytsearch#{@search_size}:#{query}") do
        {:ok, candidates} ->
          candidates
          |> Enum.reject(&is_nil/1)
          |> Enum.filter(&acceptable?(&1, media_item, existing_media_ids))
          |> Enum.sort_by(&duration_gap(&1, media_item))
          |> List.first()

        _ ->
          nil
      end
    end
  end

  defp existing_media_ids(source) do
    Repo.all(
      from(mi in MediaItem,
        where: mi.source_id == ^source.id,
        select: mi.media_id
      )
    )
  end

  defp title_matches?(candidate_title, original_title) do
    a = normalize(candidate_title)
    b = normalize(original_title)

    cond do
      a == "" or b == "" -> false
      a == b -> true
      # Official uploads often add the artist ("Artist - Song") or extra words.
      String.contains?(a, b) or String.contains?(b, a) -> true
      true -> String.jaro_distance(a, b) >= @min_title_similarity
    end
  end

  # With a known original duration, the candidate must be within tolerance. Without
  # one we can't check duration, so the title must match exactly to avoid picking a
  # different version of the song.
  defp duration_matches?(candidate_duration, %MediaItem{duration_seconds: original})
       when is_integer(original) and is_integer(candidate_duration) do
    abs(candidate_duration - original) <= @duration_tolerance_seconds
  end

  defp duration_matches?(_candidate_duration, %MediaItem{duration_seconds: nil, title: title}) do
    normalize(title) != ""
  end

  defp duration_matches?(_candidate_duration, _original), do: false

  defp duration_gap(%YtDlpMedia{duration_seconds: d}, %MediaItem{duration_seconds: original})
       when is_integer(d) and is_integer(original),
       do: abs(d - original)

  defp duration_gap(_candidate, _original), do: 0

  defp create_replacement(%MediaItem{} = original, %YtDlpMedia{} = candidate) do
    # Keep the playlist position so the replacement sorts where the original did.
    # Search results don't always carry an upload date, which media items require,
    # so fall back to the original's (it's the same song, uploaded again).
    candidate = %{
      candidate
      | playlist_index: original.playlist_index,
        uploaded_at: candidate.uploaded_at || original.uploaded_at
    }

    {:ok, _} = Media.create_media_item_from_backend_attrs(original.source, candidate)
  end

  defp mark_original_replaced(%MediaItem{} = original, %MediaItem{} = replacement, reason) do
    attrs = %{
      prevent_download: true,
      last_error: nil,
      unavailable_at: DateTime.utc_now(),
      unavailable_reason: "#{reason} (replaced by #{replacement.media_id})"
    }

    # Reload first: the caller already persisted last_error on this item, and the
    # in-memory struct still holds the old value (see MediaDownloadWorker).
    {:ok, _} = original |> Repo.reload() |> Media.update_media_item(attrs)
  end
end
