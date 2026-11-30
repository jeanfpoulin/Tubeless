defmodule Pinchflat.Plex.SyncPlanTest do
  use ExUnit.Case, async: true

  alias Pinchflat.Plex.SyncPlan

  describe "resolve/2" do
    test "keeps source order and reports titles with no Plex match" do
      index = %{"/media/a.mp3" => "1", "/media/c.mp3" => "3"}
      items = [{"A", "/media/a.mp3"}, {"B", "/media/b.mp3"}, {"C", "/media/c.mp3"}]

      assert SyncPlan.resolve(items, index) == {["1", "3"], ["B"]}
    end

    test "de-duplicates a track that appears twice in the playlist" do
      index = %{"/media/a.mp3" => "1"}
      items = [{"A", "/media/a.mp3"}, {"A again", "/media/a.mp3"}]

      assert SyncPlan.resolve(items, index) == {["1"], []}
    end
  end

  describe "diff/3" do
    test "adds wanted tracks the playlist is missing" do
      current = [%{rating_key: "1", item_id: "10"}]

      assert SyncPlan.diff(["1", "2"], current, false) == %{add: ["2"], remove: []}
    end

    test "does not remove stale tracks unless asked to" do
      current = [%{rating_key: "1", item_id: "10"}, %{rating_key: "9", item_id: "90"}]

      assert SyncPlan.diff(["1"], current, false) == %{add: [], remove: []}
    end

    test "removes stale tracks by playlist item id when asked to" do
      current = [%{rating_key: "1", item_id: "10"}, %{rating_key: "9", item_id: "90"}]

      assert SyncPlan.diff(["1"], current, true) == %{add: [], remove: ["90"]}
    end

    test "is a no-op when the playlist already matches" do
      current = [%{rating_key: "1", item_id: "10"}, %{rating_key: "2", item_id: "11"}]

      assert SyncPlan.diff(["1", "2"], current, true) == %{add: [], remove: []}
    end
  end
end
