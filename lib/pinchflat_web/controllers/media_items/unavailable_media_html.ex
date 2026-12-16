defmodule PinchflatWeb.MediaItems.UnavailableMediaHTML do
  use PinchflatWeb, :html

  embed_templates "unavailable_media_html/*"

  @doc """
  True when the item was marked unavailable because an alternative video replaced it.
  `AlternativeMediaFinder` writes "(replaced by <id>)" into the reason.
  """
  def replaced?(%{unavailable_reason: reason}) when is_binary(reason), do: String.contains?(reason, "replaced by")
  def replaced?(_media_item), do: false

  def status_label(media_item) do
    if replaced?(media_item), do: "Replaced", else: "Skipped"
  end

  def status_class(media_item) do
    if replaced?(media_item), do: "text-success", else: "text-warning"
  end

  def reason_text(%{unavailable_reason: reason}) when is_binary(reason) and reason != "", do: reason
  def reason_text(_media_item), do: "No reason recorded"
end
