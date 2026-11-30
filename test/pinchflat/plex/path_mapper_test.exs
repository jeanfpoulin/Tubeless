defmodule Pinchflat.Plex.PathMapperTest do
  use ExUnit.Case, async: true

  alias Pinchflat.Plex.PathMapper

  describe "to_plex/3" do
    test "replaces the local prefix with the server prefix" do
      assert PathMapper.to_plex("/downloads/music/Queen/a.mp3", "/downloads/music", "/media/music") ==
               "/media/music/Queen/a.mp3"
    end

    test "tolerates trailing slashes on either prefix" do
      assert PathMapper.to_plex("/downloads/music/Queen/a.mp3", "/downloads/music/", "/media/music/") ==
               "/media/music/Queen/a.mp3"
    end

    test "returns the path unchanged when the local prefix is blank" do
      assert PathMapper.to_plex("/music/Queen/a.mp3", nil, nil) == "/music/Queen/a.mp3"
      assert PathMapper.to_plex("/music/Queen/a.mp3", "", "/media") == "/music/Queen/a.mp3"
    end

    test "returns the path unchanged when it is not under the local prefix" do
      assert PathMapper.to_plex("/other/a.mp3", "/downloads/music", "/media/music") == "/other/a.mp3"
    end

    test "does not match a sibling folder that only shares the prefix text" do
      assert PathMapper.to_plex("/downloads/music-old/a.mp3", "/downloads/music", "/media/music") ==
               "/downloads/music-old/a.mp3"
    end
  end
end
