defmodule MediaCentaur.Acquisition.WaitingOnPerson do
  @moduledoc """
  What on the Downloads page waits on a person: the count the sidebar's
  follow-up pill shows (UIDR-030), and which broadcasts change it.

  Three things wait, and each leaves the count when the person handles it:

    * a **plan** to approve or discard (`Plans.count_awaiting_review/0`);
    * a **download with an open question** about which release to pick,
      counted once however many of its episodes are asked about;
    * a **download that gave up** and has not been dismissed, searched
      again or filled from the library (`Pursuits.Unresolved`): the
      Activity tab's Failed group.

  The last is read against the library and against later downloads, which
  no broadcast here announces: the count is right at every refresh and
  may trail one until the next.
  """

  import Ecto.Query

  alias MediaCentaur.Acquisition.PlanEvents
  alias MediaCentaur.Acquisition.Plans
  alias MediaCentaur.Acquisition.Pursuits.Events
  alias MediaCentaur.Acquisition.Pursuits.{Unit, Unresolved}
  alias MediaCentaur.Repo

  # The pursuit events that open or close something a person is waited
  # on for. A download's telemetry (`HealthChanged`) is not among them.
  @changing [
    Events.UserDecisionRequested,
    Events.UserDecisionRecorded,
    Events.UserDecisionWithdrawn,
    Events.PursuitExhausted,
    Events.PursuitDismissed,
    Events.PursuitSatisfied,
    Events.PursuitCancelled,
    Events.PursuitStarted
  ]

  @doc "How many plans and downloads wait on a person."
  @spec count() :: non_neg_integer()
  def count do
    Plans.count_awaiting_review() + open_questions() + length(Unresolved.pursuits())
  end

  @doc "True when a message broadcast on `Topics.acquisition_updates/0` can change `count/0`."
  @spec changed_by?(term()) :: boolean()
  def changed_by?(%PlanEvents.Changed{}), do: true
  def changed_by?(%module{}) when module in @changing, do: true
  def changed_by?(_message), do: false

  defp open_questions do
    Unit
    |> where([u], u.state == "active" and not is_nil(u.awaiting_decision_at))
    |> select([u], count(u.pursuit_id, :distinct))
    |> Repo.one()
  end
end
