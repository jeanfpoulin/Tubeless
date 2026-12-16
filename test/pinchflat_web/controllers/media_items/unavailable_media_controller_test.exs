defmodule PinchflatWeb.MediaItems.UnavailableMediaControllerTest do
  use PinchflatWeb.ConnCase

  import Pinchflat.MediaFixtures
  import Pinchflat.SourcesFixtures

  # Seconds-old timestamps keep the newest-first order predictable
  defp marked_unavailable(minutes_ago) do
    DateTime.utc_now() |> DateTime.add(-minutes_ago * 60) |> DateTime.truncate(:second)
  end

  describe "index" do
    test "lists unavailable items and leaves out the rest", %{conn: conn} do
      source = source_fixture()

      media_item_fixture(%{
        source_id: source.id,
        title: "Gone Song",
        unavailable_at: marked_unavailable(1),
        unavailable_reason: "Video unavailable"
      })

      media_item_fixture(%{source_id: source.id, title: "Still Here"})

      html = conn |> get(~p"/unavailable") |> html_response(200)

      assert html =~ "Gone Song"
      refute html =~ "Still Here"
    end

    test "labels a video replaced by an alternative as Replaced", %{conn: conn} do
      source = source_fixture()

      media_item_fixture(%{
        source_id: source.id,
        title: "Swapped Song",
        unavailable_at: marked_unavailable(1),
        unavailable_reason: "Video unavailable (replaced by aaaaaaaaaaa)"
      })

      html = conn |> get(~p"/unavailable") |> html_response(200)

      assert html =~ ~r/>\s*Replaced\s*<\/td>/
    end

    test "labels a video that was only skipped as Skipped", %{conn: conn} do
      source = source_fixture()

      media_item_fixture(%{
        source_id: source.id,
        title: "Skipped Song",
        unavailable_at: marked_unavailable(1),
        unavailable_reason: "Members only"
      })

      html = conn |> get(~p"/unavailable") |> html_response(200)

      assert html =~ ~r/>\s*Skipped\s*<\/td>/
    end

    test "shows an empty state when nothing is unavailable", %{conn: conn} do
      html = conn |> get(~p"/unavailable") |> html_response(200)

      assert html =~ "No unavailable videos"
    end

    test "pages through the list, newest first", %{conn: conn} do
      source = source_fixture()

      for i <- 1..51 do
        media_item_fixture(%{
          source_id: source.id,
          title: "Track-#{i}",
          unavailable_at: marked_unavailable(i),
          unavailable_reason: "Video unavailable"
        })
      end

      first_page = conn |> get(~p"/unavailable") |> html_response(200)
      assert first_page =~ "Page 1 of 2"
      assert first_page =~ ~r/Track-1\s*</
      refute first_page =~ "Track-51"

      second_page = conn |> get(~p"/unavailable?page=2") |> html_response(200)
      assert second_page =~ "Track-51"
      refute second_page =~ ~r/Track-1\s*</
    end
  end
end
