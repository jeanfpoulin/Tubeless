defmodule PinchflatWeb.MediaItems.UnavailableMediaController do
  use PinchflatWeb, :controller

  alias Pinchflat.Media

  @per_page 50

  def index(conn, params) do
    total = Media.list_unavailable_media(0, 0).total
    total_pages = max(ceil(total / @per_page), 1)
    page = params |> Map.get("page") |> parse_page() |> min(total_pages)
    result = Media.list_unavailable_media((page - 1) * @per_page, @per_page)

    render(conn, :index,
      items: result.items,
      total: total,
      page: page,
      total_pages: total_pages
    )
  end

  defp parse_page(nil), do: 1

  defp parse_page(value) do
    case Integer.parse(value) do
      {page, ""} when page >= 1 -> page
      _ -> 1
    end
  end
end
