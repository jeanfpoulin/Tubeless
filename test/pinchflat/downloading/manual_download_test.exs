defmodule Pinchflat.Downloading.ManualDownloadTest do
  use Pinchflat.DataCase

  import Mox
  import Pinchflat.MediaFixtures
  import Pinchflat.SourcesFixtures

  alias Pinchflat.Downloading.ManualDownload
  alias Pinchflat.Downloading.MediaDownloadWorker

  setup :verify_on_exit!

  @video_id "aaaaaaaaaaa"

  defp attributes_json(video_id) do
    Phoenix.json_library().encode!(%{
      id: video_id,
      title: "Fake Song",
      description: "A description",
      original_url: "https://www.youtube.com/watch?v=#{video_id}",
      live_status: "not_live",
      aspect_ratio: 1.67,
      duration: 200.0,
      upload_date: "20210101",
      timestamp: 1_600_000_000
    })
  end

  describe "video_id_from_input/1" do
    test "reads the ID from a YouTube Music watch link" do
      assert {:ok, @video_id} = ManualDownload.video_id_from_input("https://music.youtube.com/watch?v=#{@video_id}")
    end

    test "ignores extra parameters such as a playlist" do
      input = "https://music.youtube.com/watch?v=#{@video_id}&list=PLxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx&si=abc"
      assert {:ok, @video_id} = ManualDownload.video_id_from_input(input)
    end

    test "reads the ID from youtu.be, Shorts, live, and embed links" do
      assert {:ok, @video_id} = ManualDownload.video_id_from_input("https://youtu.be/#{@video_id}")
      assert {:ok, @video_id} = ManualDownload.video_id_from_input("https://www.youtube.com/shorts/#{@video_id}")
      assert {:ok, @video_id} = ManualDownload.video_id_from_input("https://www.youtube.com/live/#{@video_id}")
      assert {:ok, @video_id} = ManualDownload.video_id_from_input("https://www.youtube.com/embed/#{@video_id}")
    end

    test "accepts a link pasted without a scheme and a bare video ID" do
      assert {:ok, @video_id} = ManualDownload.video_id_from_input("music.youtube.com/watch?v=#{@video_id}")
      assert {:ok, @video_id} = ManualDownload.video_id_from_input("  #{@video_id}  ")
    end

    test "rejects links to other sites and to other YouTube pages" do
      assert :error = ManualDownload.video_id_from_input("https://example.com/watch?v=#{@video_id}")
      assert :error = ManualDownload.video_id_from_input("https://notyoutube.com/watch?v=#{@video_id}")
      assert :error = ManualDownload.video_id_from_input("https://www.youtube.com/@some-fake-channel")
    end

    test "rejects malformed IDs and junk input" do
      assert :error = ManualDownload.video_id_from_input("https://www.youtube.com/watch?v=short")
      assert :error = ManualDownload.video_id_from_input("https://www.youtube.com/watch?v=%ZZ")
      assert :error = ManualDownload.video_id_from_input("")
      assert :error = ManualDownload.video_id_from_input(nil)
    end
  end

  describe "add/2" do
    test "stores the video on the source and queues its download" do
      source = source_fixture(%{download_media: true})

      expect(YtDlpRunnerMock, :run, fn _url, :get_media_attributes, _opts, _ot, _addl ->
        {:ok, attributes_json(@video_id)}
      end)

      assert {:ok, media_item, :queued} = ManualDownload.add(source, "https://music.youtube.com/watch?v=#{@video_id}")
      assert media_item.media_id == @video_id
      assert media_item.source_id == source.id
      assert [_] = all_enqueued(worker: MediaDownloadWorker)
    end

    test "reports a video that is already downloaded without queuing it again" do
      source = source_fixture(%{download_media: true})

      media_item_fixture(%{
        source_id: source.id,
        media_id: @video_id,
        media_filepath: "/downloads/music/Queen/Song.mp3"
      })

      expect(YtDlpRunnerMock, :run, fn _url, :get_media_attributes, _opts, _ot, _addl ->
        {:ok, attributes_json(@video_id)}
      end)

      assert {:ok, _media_item, :already_downloaded} = ManualDownload.add(source, @video_id)
      assert [] = all_enqueued(worker: MediaDownloadWorker)
    end

    test "refuses sources that don't download media" do
      source = source_fixture(%{download_media: false})

      assert {:error, message} = ManualDownload.add(source, @video_id)
      assert message =~ "Turn on downloading"
      assert [] = all_enqueued(worker: MediaDownloadWorker)
    end

    test "returns a friendly error when the lookup fails" do
      source = source_fixture(%{download_media: true})

      expect(YtDlpRunnerMock, :run, fn _url, :get_media_attributes, _opts, _ot, _addl ->
        {:error, "Video unavailable", 1}
      end)

      assert {:error, "Couldn't look up that video. Check the link and try again."} =
               ManualDownload.add(source, @video_id)
    end

    test "rejects input that isn't a YouTube link" do
      source = source_fixture(%{download_media: true})

      assert {:error, "That doesn't look like a YouTube video link."} = ManualDownload.add(source, "not a link")
    end
  end
end
