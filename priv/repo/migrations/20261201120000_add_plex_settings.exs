defmodule Pinchflat.Repo.Migrations.AddPlexSettings do
  use Ecto.Migration

  def change do
    alter table(:settings) do
      # Plex integration. See `Pinchflat.Plex`. Nothing is sent to Plex unless
      # `plex_enabled` is on and a URL and token are set.
      add :plex_enabled, :boolean, default: false, null: false
      add :plex_url, :string
      add :plex_token, :string
      # Path prefix mapping: a download at `plex_local_path/...` is `plex_server_path/...`
      # as Plex sees it. Leave both blank when Tubeless and Plex share the same paths.
      add :plex_local_path, :string
      add :plex_server_path, :string
      # Mirror playlist sources into Plex playlists after downloads
      add :plex_sync_playlists, :boolean, default: false, null: false
      # Also remove songs from a Plex playlist that are no longer in the source
      add :plex_remove_stale, :boolean, default: false, null: false
    end
  end
end
