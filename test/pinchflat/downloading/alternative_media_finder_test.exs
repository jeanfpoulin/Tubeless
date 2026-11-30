defmodule Pinchflat.Downloading.AlternativeMediaFinderTest do
  use Pinchflat.DataCase

  import Pinchflat.MediaFixtures

  alias Pinchflat.YtDlp.Media, as: YtDlpMedia
  alias Pinchflat.Downloading.AlternativeMediaFinder

  setup do
    media_item =
      media_item_fixture(%{
        media_id: "ccccccccccc",
        title: "Test Song",
        duration_seconds: 200
      })

    {:ok, %{media_item: media_item}}
  end

  defp candidate(attrs) do
    struct(YtDlpMedia, Map.merge(%{media_id: "aaaaaaaaaaa", title: "Test Song", duration_seconds: 200}, attrs))
  end

  defp search_line(attrs) do
    attrs
    |> Map.merge(%{"original_url" => "https://www.youtube.com/watch?v=#{attrs["id"]}"})
    |> Phoenix.json_library().encode!()
  end

  describe "normalize/1" do
    test "drops parentheticals, brackets and punctuation" do
      assert AlternativeMediaFinder.normalize("Test Song (Official Video) [Remix]!") == "test song"
    end

    test "treats nil as empty" do
      assert AlternativeMediaFinder.normalize(nil) == ""
    end
  end

  describe "acceptable?/3" do
    test "accepts a matching title and duration", %{media_item: media_item} do
      assert AlternativeMediaFinder.acceptable?(candidate(%{}), media_item, [])
    end

    test "accepts an artist-prefixed title that contains the original", %{media_item: media_item} do
      assert AlternativeMediaFinder.acceptable?(candidate(%{title: "Some Artist - Test Song"}), media_item, [])
    end

    test "rejects a different duration", %{media_item: media_item} do
      refute AlternativeMediaFinder.acceptable?(candidate(%{duration_seconds: 260}), media_item, [])
    end

    test "rejects a different title", %{media_item: media_item} do
      refute AlternativeMediaFinder.acceptable?(candidate(%{title: "Completely Other Thing"}), media_item, [])
    end

    test "rejects a video already in the source", %{media_item: media_item} do
      refute AlternativeMediaFinder.acceptable?(candidate(%{}), media_item, ["aaaaaaaaaaa"])
    end

    test "rejects the original video itself", %{media_item: media_item} do
      refute AlternativeMediaFinder.acceptable?(candidate(%{media_id: "ccccccccccc"}), media_item, [])
    end
  end

  describe "replace/2" do
    test "creates a replacement and marks the original as replaced", %{media_item: media_item} do
      expect(YtDlpRunnerMock, :run, fn _url, :get_media_attributes_for_collection, _opts, _ot, _addl ->
        {:ok,
         Enum.join(
           [
             search_line(%{"id" => "bbbbbbbbbbb", "title" => "Test Song", "duration" => 260}),
             search_line(%{"id" => "aaaaaaaaaaa", "title" => "Test Song (Official Audio)", "duration" => 201})
           ],
           "\n"
         )}
      end)

      assert {:ok, replacement} = AlternativeMediaFinder.replace(media_item, "Video unavailable")

      assert replacement.media_id == "aaaaaaaaaaa"
      assert replacement.source_id == media_item.source_id

      original = Repo.reload(media_item)
      assert original.prevent_download == true
      assert original.unavailable_at != nil
      assert original.unavailable_reason == "Video unavailable (replaced by aaaaaaaaaaa)"
    end

    test "returns :none and leaves the original alone when nothing matches", %{media_item: media_item} do
      expect(YtDlpRunnerMock, :run, fn _url, :get_media_attributes_for_collection, _opts, _ot, _addl ->
        {:ok, search_line(%{"id" => "bbbbbbbbbbb", "title" => "Test Song", "duration" => 500})}
      end)

      assert :none = AlternativeMediaFinder.replace(media_item, "Video unavailable")

      original = Repo.reload(media_item)
      assert original.unavailable_at == nil
      assert original.prevent_download == false
      refute Repo.get_by(Pinchflat.Media.MediaItem, source_id: media_item.source_id, media_id: "aaaaaaaaaaa")
    end
  end
end
