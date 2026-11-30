defmodule Pinchflat.Plex.SyncTest do
  use Pinchflat.DataCase

  import Mox
  import Pinchflat.MediaFixtures
  import Pinchflat.SourcesFixtures

  alias Pinchflat.Settings
  alias Pinchflat.Plex.Sync
  alias Pinchflat.Plex.RefreshWorker
  alias Pinchflat.Plex.PlaylistSyncWorker
  alias Pinchflat.Plex.SourceSyncWorker

  setup :verify_on_exit!

  setup do
    # Settings.set/1 takes one key/value pair at a time
    [
      plex_enabled: true,
      plex_url: "http://plex.test:32400",
      plex_token: "test-token",
      plex_local_path: "/downloads/music",
      plex_server_path: "/media/music"
    ]
    |> Enum.each(&Settings.set([&1]))

    :ok
  end

  # A Plex server with one music section holding `tracks` (a list of Plex file paths,
  # each becoming its own track), and no playlists yet. Playlist endpoints are answered
  # by `playlist_handler`, a function that receives the method, path and params.
  defp stub_plex(tracks, playlist_handler) do
    track_metadata =
      tracks
      |> Enum.with_index(101)
      |> Enum.map(fn {file, rating_key} ->
        %{"ratingKey" => rating_key, "Media" => [%{"Part" => [%{"file" => file}]}]}
      end)

    stub(PlexClientMock, :request, fn method, _url, path, params, _token ->
      case {method, path} do
        {:get, "/"} ->
          {:ok, %{"MediaContainer" => %{"machineIdentifier" => "machine-1"}}}

        {:get, "/library/sections"} ->
          {:ok, %{"MediaContainer" => %{"Directory" => [%{"type" => "artist", "key" => "1"}]}}}

        {:get, "/library/sections/1/all"} ->
          {:ok, %{"MediaContainer" => %{"totalSize" => length(track_metadata), "Metadata" => track_metadata}}}

        _ ->
          playlist_handler.(method, path, params)
      end
    end)
  end

  describe "kickoff_refresh/1" do
    test "does nothing when Plex is disabled" do
      Settings.set(plex_enabled: false)
      media_item = media_item_fixture(%{media_filepath: "/downloads/music/Queen/Song.mp3"})

      assert :ok = Sync.kickoff_refresh(media_item)
      assert [] = all_enqueued(worker: RefreshWorker)
    end

    test "queues a refresh for the folder holding the file" do
      media_item = media_item_fixture(%{media_filepath: "/downloads/music/Queen/Song.mp3"})

      assert {:ok, _} = Sync.kickoff_refresh(media_item)
      assert [job] = all_enqueued(worker: RefreshWorker)
      assert job.args == %{"path" => "/downloads/music/Queen"}
    end
  end

  describe "kickoff_playlist_sync/1" do
    test "queues playlist sources when playlist sync is on" do
      Settings.set(plex_sync_playlists: true)
      source = source_fixture(%{collection_type: :playlist, custom_name: "Test Playlist"})

      assert {:ok, _} = Sync.kickoff_playlist_sync(source)
      assert [_] = all_enqueued(worker: PlaylistSyncWorker)
    end

    test "ignores channels" do
      Settings.set(plex_sync_playlists: true)
      source = source_fixture(%{collection_type: :channel})

      assert :ok = Sync.kickoff_playlist_sync(source)
      assert [] = all_enqueued(worker: PlaylistSyncWorker)
    end
  end

  describe "refresh_directory/1" do
    test "asks Plex to scan the mapped folder in each music section" do
      expect(PlexClientMock, :request, fn :get, _url, "/library/sections", _params, _token ->
        {:ok, %{"MediaContainer" => %{"Directory" => [%{"type" => "artist", "key" => "1"}]}}}
      end)

      expect(PlexClientMock, :request, fn :get, _url, "/library/sections/1/refresh", params, _token ->
        assert Keyword.get(params, :path) == "/media/music/Queen"
        {:ok, %{}}
      end)

      assert :ok = Sync.refresh_directory("/downloads/music/Queen")
    end
  end

  describe "sync_playlist/1" do
    test "creates the Plex playlist from the downloaded items" do
      source = source_fixture(%{collection_type: :playlist, custom_name: "Test Playlist"})

      media_item_fixture(%{
        source_id: source.id,
        title: "Song",
        media_filepath: "/downloads/music/Queen/Song.mp3",
        playlist_index: 1
      })

      stub_plex(["/media/music/Queen/Song.mp3"], fn
        :get, "/playlists", _params ->
          {:ok, %{"MediaContainer" => %{"Metadata" => []}}}

        :post, "/playlists", params ->
          assert Keyword.get(params, :title) == "Test Playlist"
          assert Keyword.get(params, :uri) =~ "metadata/101"
          {:ok, %{"MediaContainer" => %{"Metadata" => [%{"ratingKey" => 555}]}}}

        :get, "/playlists/555/items", _params ->
          {:ok, %{"MediaContainer" => %{"Metadata" => [%{"ratingKey" => 101, "playlistItemID" => 9}]}}}
      end)

      assert {:ok, summary} = Sync.sync_playlist(source)
      assert summary.matched == 1
      assert summary.unmatched == []
      assert summary.added == 0
      assert summary.removed == 0
    end

    test "reports downloads Plex has not scanned yet as unmatched" do
      source = source_fixture(%{collection_type: :playlist, custom_name: "Test Playlist"})

      media_item_fixture(%{
        source_id: source.id,
        title: "Not Scanned Yet",
        media_filepath: "/downloads/music/Queen/Other.mp3",
        playlist_index: 1
      })

      # The library only has a different file, so nothing matches and no playlist is created
      stub_plex(["/media/music/Queen/Song.mp3"], fn
        :get, "/playlists", _params -> {:ok, %{"MediaContainer" => %{"Metadata" => []}}}
      end)

      assert {:ok, summary} = Sync.sync_playlist(source)
      assert summary.matched == 0
      assert summary.unmatched == ["Not Scanned Yet"]
    end
  end

  describe "sync_source_now/1" do
    test "queues one background job for the source" do
      source = source_fixture(%{collection_type: :channel})

      assert {:ok, %{folders: 0, playlist: false}} = Sync.sync_source_now(source)
      assert [job] = all_enqueued(worker: SourceSyncWorker)
      assert job.args == %{"source_id" => source.id}
    end

    test "reports the playlist as part of the sync when playlist sync is on" do
      Settings.set(plex_sync_playlists: true)
      source = source_fixture(%{collection_type: :playlist})

      assert {:ok, %{playlist: true}} = Sync.sync_source_now(source)
    end

    test "leaves the playlist out when playlist sync is off" do
      source = source_fixture(%{collection_type: :playlist})

      assert {:ok, %{playlist: false}} = Sync.sync_source_now(source)
    end

    test "refuses when Plex is disabled" do
      Settings.set(plex_enabled: false)
      source = source_fixture(%{collection_type: :channel})

      assert {:error, "Turn on the Plex integration first"} = Sync.sync_source_now(source)
      assert [] = all_enqueued(worker: SourceSyncWorker)
    end
  end

  describe "sync_all_now/0" do
    test "queues one job that covers every source" do
      _channel = source_fixture(%{collection_type: :channel})
      _playlist = source_fixture(%{collection_type: :playlist})

      assert {:ok, 2} = Sync.sync_all_now()
      assert [job] = all_enqueued(worker: SourceSyncWorker)
      assert job.args == %{"all" => true}
    end

    test "refuses when Plex is disabled" do
      Settings.set(plex_enabled: false)

      assert {:error, _} = Sync.sync_all_now()
      assert [] = all_enqueued(worker: SourceSyncWorker)
    end
  end

  describe "run_source_sync/1" do
    test "scans each folder holding the source's downloads" do
      source = source_fixture(%{collection_type: :channel})
      media_item_fixture(%{source_id: source.id, media_filepath: "/downloads/music/Queen/Song.mp3"})
      media_item_fixture(%{source_id: source.id, media_filepath: "/downloads/music/Devo/Whip.m4a"})

      stub(PlexClientMock, :request, fn
        :get, _url, "/library/sections", _params, _token ->
          {:ok, %{"MediaContainer" => %{"Directory" => [%{"type" => "artist", "key" => "1"}]}}}

        :get, _url, "/library/sections/1/refresh", params, _token ->
          send(self(), {:scanned, Keyword.get(params, :path)})
          {:ok, %{}}
      end)

      assert :ok = Sync.run_source_sync(source)
      assert_received {:scanned, "/media/music/Queen"}
      assert_received {:scanned, "/media/music/Devo"}
    end
  end
end
