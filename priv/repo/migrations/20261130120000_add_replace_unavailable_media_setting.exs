defmodule Pinchflat.Repo.Migrations.AddReplaceUnavailableMediaSetting do
  use Ecto.Migration

  def change do
    alter table(:settings) do
      # When enabled, a media item whose video is unavailable is swapped for a
      # playable alternative found on regular YouTube. See
      # `Pinchflat.Downloading.AlternativeMediaFinder`.
      add :replace_unavailable_media, :boolean, default: false, null: false
    end
  end
end
