defmodule Pinchflat.Plex.SyncPlan do
  @moduledoc """
  Pure logic for mirroring a source's download order into a Plex playlist. No I/O,
  so it can be unit tested directly.
  """

  @doc """
  Resolves ordered `{title, plex_path}` pairs to Plex ratingKeys using `index`,
  a map of Plex file path to ratingKey.

  Returns {rating_keys, unmatched_titles}. Keys keep the source order and are de-duplicated.
  """
  def resolve(items, index) do
    {keys, unmatched} =
      Enum.reduce(items, {[], []}, fn {title, plex_path}, {keys, unmatched} ->
        case Map.get(index, plex_path) do
          nil -> {keys, [title | unmatched]}
          rating_key -> {[rating_key | keys], unmatched}
        end
      end)

    {keys |> Enum.reverse() |> Enum.uniq(), Enum.reverse(unmatched)}
  end

  @doc """
  Compares the wanted ratingKeys with what a playlist currently holds.

  Returns %{add: [rating_key], remove: [playlist_item_id]}. Removals are only
  planned when `remove_stale?` is true.
  """
  def diff(desired, current, remove_stale?) do
    current_keys = MapSet.new(current, & &1.rating_key)
    desired_set = MapSet.new(desired)

    add = Enum.reject(desired, &MapSet.member?(current_keys, &1))

    remove =
      if remove_stale? do
        for %{rating_key: key, item_id: item_id} <- current, not MapSet.member?(desired_set, key), do: item_id
      else
        []
      end

    %{add: add, remove: remove}
  end
end
