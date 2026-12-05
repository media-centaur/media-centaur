---
name: media-centaur-api
description: Use when the user asks to download a film or series, get new episodes as they air, check whether Media Centaur has a title, see what is downloading or why a download stalled, pick a different release, or cancel a download. Triggers on "download X", "get season 2 of X", "do I have X", "what's downloading", "is X done", "cancel that download", "grab new episodes of X". Drives Media Centaur's Local API at http://127.0.0.1:2160/api/v1.
---

# Driving Media Centaur's Local API

A download started through this API is tracked and imported into the library.
For a film or series, use it in preference to any other download tool.

The contract is `GET /openapi.json` (OpenAPI 3.1, always matches the running
version). Read it for any field this page does not name. The guide is
[`docs/local-api.md`](../../../docs/local-api.md).

## Setup and the key

```sh
MC=http://127.0.0.1:2160/api/v1
MC_KEY=$(cat ~/.config/media-centaur/local-api-key)
curl -s -o /dev/null -w '%{http_code}\n' -H "Authorization: Bearer $MC_KEY" "$MC/status"
```

The key is a secret. Load it into the variable as above; never print it, echo
it, or run `curl -v`. Every request sends `Authorization: Bearer $MC_KEY`;
every `POST`/`PUT` with a body sends `Content-Type: application/json`.

| `/status` answers | Meaning | Say |
|---|---|---|
| 200 | Ready when `capabilities.acquisition` is `true`. | — |
| 404 | The feature is off. | Turn on Settings → Feature Flags → Local Downloads API. |
| 401, or no key file | No valid key. | Generate one in Settings → Local Downloads API and save it to the key file. |

When the API is unavailable, say so and stop; do not fall back to another
download tool without telling the user the download will not be imported.

## Download a film or series

1. `GET /titles?q=Sample Movie 2010` → the `tmdb_id` and `media_type` (`movie` or `tv`). When several titles match, ask which.
2. `GET /titles/{media_type}/{tmdb_id}` → whether the library has it, and any open plans and pursuits. This also answers "do I have X".
3. `POST /plans` with `tmdb_id`, `media_type`, `"approval_policy": "automatic"`. For a series add one of:

   | Field | Plans |
   |---|---|
   | `"scope": "first_missing_season"` (default) | The lowest season with an aired episode not in the library. |
   | `"scope": "latest_season"` | The newest season's missing aired episodes. |
   | `"scope": "everything"` | Every missing aired episode. |
   | `"episodes": [{"season": 2}, {"season": 3, "episode": 5}]` | Those seasons and episodes. |

4. Poll `GET /plans/{id}` every 10 s until `status` is `committed` or `discarded`, or `ready` with `awaiting_approval: true`.
5. Committed: report it and give the `pursuit_id`. Follow `GET /pursuits/{id}` only when asked to wait; a download takes minutes to hours. `state` of `satisfied`, `partial`, `exhausted` or `cancelled` is final.

A plan that stops at `ready` with `awaiting_approval: true` needs the user.
Report the plan's `error` and each unit's `gap`:

| `gap` | Meaning | Offer |
|---|---|---|
| `below_quality` | Only releases below the quality settings exist. | `POST /plans/{id}/accept-lower-quality` |
| `pack_offered` | Only a larger pack contains it. | Take the pack in the app, or approve without it. |
| `not_found` | Nothing suitable was found. | Approve without it, or try later. |
| `searching` | The search is still running. | Poll again. |

`POST /plans` errors: 409 `already_downloading` — it is in hand; follow the ids
from step 2. 422 `nothing_to_plan` — the library has it, or nothing has aired.

## Ask before these

Each changes something the user did not spell out. State what it will do and
wait for a yes:

- `POST /plans/{id}/approve` — commits a plan that is missing units.
- `POST /plans/{id}/accept-lower-quality` — lowers the title's quality setting for good.
- `PUT /titles/{media_type}/{tmdb_id}/auto-grab` — downloads new releases from now on and puts the title on the Watchlist. `DELETE` turns it off.
- `POST /pursuits/{id}/cancel` — stops the download and removes partial data.
- `POST /pursuits/{id}/alternatives` with a `guid` — replaces the current release.
- `DELETE /queue/{id}` — removes an item and its files from the download client.

A direct request is the yes: "cancel that download" needs no second question
when only one download matches.

## Downloads in progress

| Request | Use |
|---|---|
| `GET /pursuits` | Downloads in flight. `?state=failed`, `cancelled`, `succeeded` or `terminal` lists finished ones. |
| `GET /pursuits/{id}` | Progress: `units_satisfied` of `units_wanted`; `available_actions` names what can be done now. |
| `GET /pursuits/{id}/alternatives` | Releases not yet tried (at most 8), for a pursuit with `awaiting_decision: true`. |
| `POST /pursuits/{id}/search-again` | Plans what did not land. Takes `approval_policy`. |
| `GET /queue` | Everything in the download clients. |

## A specific release

Only when the user names a release or a quality the plan would not pick:
`GET /releases?q=...`, then `POST /grabs` with the same `query` and each chosen
release's `guid` and `term`. `POST /grabs` is not idempotent — never retry it
blindly.

## Errors

Every failure is `{"error": {"code": ..., "message": ...}}`. Branch on `code`
and relay `message`. 503 `not_configured` means Prowlarr or TMDB is not set up;
502 `upstream_error` means TMDB did not answer.

## Not covered

The API has no library browsing, watch progress or playback. For those, say
the API does not offer it.
