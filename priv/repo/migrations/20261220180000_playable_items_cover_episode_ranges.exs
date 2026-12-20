defmodule MediaCentaur.Repo.Migrations.PlayableItemsCoverEpisodeRanges do
  use Ecto.Migration

  # A playable item of an episode covers a run of consecutive episodes of
  # one season: `container_id` names the first, `episode_count` says how
  # many. Coverage, "which items cover which episodes", is derived from
  # that pair in one place: the `library_episode_coverage` view, which
  # `MediaCentaur.Library.EpisodeCoverage` reads.
  #
  # The view's last condition bounds how far back a covering item's first
  # episode can sit by the largest count stored, so a lookup from the
  # episode's side is an index range and not a scan of every earlier
  # episode of the season (measured 2026-12-20 on a 1500-episode season:
  # 395 ms without it, 3 ms with). The index on `episode_count` makes that
  # largest count one index probe.
  def up do
    alter table(:library_playable_items) do
      add :episode_count, :integer, null: false, default: 1
    end

    create index(:library_playable_items, [:episode_count])

    execute("""
    CREATE VIEW library_episode_coverage AS
    SELECT covered.id AS episode_id, item.id AS playable_item_id
    FROM library_playable_items item
    JOIN library_episodes first ON first.id = item.container_id
    JOIN library_episodes covered
      ON covered.season_id = first.season_id
     AND covered.episode_number >= first.episode_number
     AND covered.episode_number < first.episode_number + item.episode_count
    WHERE item.container_type = 'episode'
      AND first.episode_number >
          covered.episode_number - (SELECT MAX(episode_count) FROM library_playable_items)
    """)
  end

  def down do
    execute("DROP VIEW library_episode_coverage")
    drop index(:library_playable_items, [:episode_count])

    alter table(:library_playable_items) do
      remove :episode_count
    end
  end
end
