# Social protocol

Every message Media Centaur puts on a Nostr relay: its kind number, the rule a relay stores it by, its tags and content fields, and the rules the app and the relay follow when reading, replacing and deleting. This page is the contract between the app and any relay it talks to, including [social-relay](https://github.com/media-centaur/social-relay).

The canonical copy is `docs/social-protocol.md` in the app repository; the wiki page is generated from it. Change the file, not the wiki.

## Kind numbers

A kind is a message's type identifier. Its number also fixes how relays store it, because the protocol assigns one storage rule per range:

| Range | Rule | A relay keeps |
|---|---|---|
| 1000–9999 | Regular | every message |
| 10000–19999 | Replaceable | the latest per signer per kind |
| 20000–29999 | Ephemeral | nothing; forwarded to connected clients only |
| 30000–39999 | Addressable | the latest per signer per kind per `d` tag |

Media Centaur's kinds occupy the same block in each range: **2160–2999**, **12160–12999**, **22160–22999**, **32160–32999**. A new kind takes the next free number in the block of the range whose rule fits, after a check against the [public kind registry](https://github.com/nostr-protocol/nips#event-kinds). Numbers are never reused, retired ones included. A kind exists when it has a row below.

| Kind | Name | Rule | Defined by |
|---|---|---|---|
| 32160 | Recommendation — **retired** 2026-09-12 | Addressable | Media Centaur. Never reused; relays refuse it, readers drop it. |
| 32161 | Watched | Addressable | Media Centaur |
| 32162 | Tracking — **retired** 2026-09-11 | Addressable | Media Centaur. Never reused; relays refuse it, readers drop it. |
| 32163 | Listing | Addressable | Media Centaur |
| 32164 | Review | Addressable | Media Centaur |
| 12160 | Profile | Replaceable | Media Centaur |
| 5 | Deletion | Regular | Nostr (NIP-09) |
| 22242 | Relay authentication | Ephemeral | Nostr (NIP-42) |
| 27235 | HTTP authentication, used by relay administration | Ephemeral | Nostr (NIP-98) |

## Envelope

Every message is a NIP-01 event: `id`, `pubkey`, `created_at` (Unix seconds), `kind`, `tags`, `content`, `sig`. Media Centaur signs with the install's identity key (secp256k1, BIP-340 Schnorr). Readers verify the signature and drop anything that fails, and drop anything from a signer they do not follow.

## Activities

The three addressable kinds are **activities**: one signed statement by one person about one title — reviewed it, watched it, listed it. They share the address and the content envelope; each adds its own fields. The address is the title, so a person holds at most one activity of each kind per title; a newer one replaces the earlier one everywhere.

**Tags** (every activity kind)

| Tag | Value | Required |
|---|---|---|
| `d` | `tmdb:<media_type>:<tmdb_id>` — `media_type` is `movie` or `tv_series`, `tmdb_id` a positive integer. Example: `tmdb:movie:603`. | yes |
| `p` | Recipient public key, for a directed review. Reserved; never set today. | no |

**Content** is a JSON object. The envelope, on every kind:

| Field | Type | Cap | Notes |
|---|---|---|---|
| `v` | integer | | Content schema version. Absent means 1. |
| `title` | object | | Snapshot of the title, below. |

`title`:

| Field | Type | Cap | Required |
|---|---|---|---|
| `tmdb_id` | integer | | yes; must equal the `d` tag |
| `media_type` | `"movie"` or `"tv_series"` | | yes; must equal the `d` tag |
| `name` | string | 300 characters | yes |
| `year` | string | | no |
| `release_date` | `YYYY-MM-DD` | | no |
| `poster_path` | string, TMDB path | | no |
| `backdrop_path` | string, TMDB path | | no |
| `overview` | string | 2000 characters | no |

### Review (kind 32164)

The person's opinion of the title: a sentiment, words, both, or neither. A review with neither says only that the person reviewed the title.

| Field | Type | Cap | Notes |
|---|---|---|---|
| `sentiment` | `"dislike"`, `"like"` or `"love"` | | The person's verdict. Absent means none — the review gives no verdict; any other value is malformed. |
| `text` | string or null | 500 characters | The review's words. |
| `reviewed_at` | integer, Unix seconds | | When the person reviewed the title. Absent means `created_at`. |

Kind 32160 (Recommendation, `sentiment` of `like` or `love` with absent meaning `like`, `note`, `recommended_at`) said the person recommended the title. Retired 2026-09-12: a review carries an opinion of any valence, and an absent sentiment means none rather than like, so the meaning changed and the kind with it.

### Watched (kind 32161)

The person finished watching the title: a movie, or an episode of a series. On a series the latest episode finished is what the address holds — a person watching through a season replaces one record, not one per episode. Finishing a file that holds several episodes is one message, naming the last of them.

| Field | Type | Cap | Notes |
|---|---|---|---|
| `watched_at` | integer, Unix seconds | | When the person finished. Absent means `created_at`. |
| `episode` | object or null | | The episode finished; `null` for a movie. Required to be `null` when `media_type` is `movie`. |

`episode`:

| Field | Type | Cap | Required |
|---|---|---|---|
| `season_number` | integer, 0 or more | | yes |
| `episode_number` | positive integer | | yes |
| `name` | string or null | 300 characters | no |

### Listing (kind 32163)

The person put the title on their watchlist: "I want to watch this". Published when the title first reaches the List rung or above from below it; dropping it below List withdraws the listing with a deletion (below), so the statement stands only while it is true.

| Field | Type | Cap | Notes |
|---|---|---|---|
| `listed_at` | integer, Unix seconds | | When the person listed the title. Absent means `created_at`. |

Kind 32162 (Tracking, `tracked_at`) said the person started tracking the title's releases. Retired 2026-09-11: following a title's releases implies listing it, so the listing is the one shared act about wanting a title.

### Rules

- Readers ignore fields they do not know, so fields can be added without a version bump. A change that alters the meaning of an existing field bumps `v`; readers drop a message whose `v` they do not understand.
- A message whose `d` tag and `title` disagree, whose content is not JSON, whose strings exceed a cap, or whose `episode` is malformed or set on a movie is dropped as malformed. Nothing is repaired or truncated.
- Between two activities of one kind from the same signer for the same title, the newer `created_at` wins. On a tie, what is already stored is kept.
- `created_at` is the wire time and decides only which copy wins. `reviewed_at` / `watched_at` / `listed_at` is when the person acted; readers order and display by it and never derive one from the other. The two coincide when a message is made and sent in one go.

## Profile (kind 12160)

What a person says about themselves: the name their friends see them under and the picture beside it. The first kind of the replaceable block, so a signer holds one profile, and a newer one replaces it everywhere. It names no title and has no address beyond its signer.

**Tags**: none.

**Content** is a JSON object:

| Field | Type | Cap | Notes |
|---|---|---|---|
| `v` | integer | | Content schema version. Absent means 1. |
| `name` | string | 50 characters | The name the person gives. Optional: absent or blank means the person gives none. |
| `avatar` | object | 64 KB decoded | The person's picture. Optional: absent or `null` means the person gives none. Below. |
| `hue` | integer | 0–359 | The colour of the person's circle, as an angle on the oklch colour wheel; the reader supplies the lightness and chroma its theme draws people at (Media Centaur: 70 %, 0.15). Optional: absent or `null` means the person gives none. |

`avatar` is `{"type": <type>, "data": <base64>}`:

| Field | Type | Notes |
|---|---|---|
| `type` | string | One of `image/webp`, `image/png`, `image/jpeg`. |
| `data` | string | The image bytes, base64 with the standard alphabet and padding. At most 65 536 bytes once decoded (64 KB, inclusive). |

The decoded bytes must open with the type's signature: for `image/webp`, `RIFF` at offset 0 and `WEBP` at offset 8; for `image/png`, the eight-byte PNG signature (`89 50 4E 47 0D 0A 1A 0A`); for `image/jpeg`, `FF D8 FF`. Media Centaur sends a 256×256 WebP, cut from the square the person chose on the picture (the largest centred square by default) after the picture is turned the way up its orientation tag says, flattened onto black, with the picture's metadata (EXIF, XMP, ICC) stripped, at a quality stepped down until it fits the cap.

**Rules**

- Readers ignore fields they do not know. A message whose `v` is not 1 (an explicit `null` included), whose content is not a JSON object, or whose `name` is not a string or exceeds the cap is dropped as malformed. Nothing is repaired or truncated.
- An `avatar` that is not an object of the shape above, whose `type` is not one of the three, whose `data` is not valid base64, whose decoded bytes exceed the cap, or whose first bytes do not carry the type's signature drops the whole profile.
- A reader never decodes an avatar: it stores the bytes and serves them with the declared type.
- A `hue` that is not an integer (a JSON number with a fraction, a string, a boolean) or is out of 0–359 drops the whole profile.
- Between two profiles from the same signer, the newer `created_at` wins. On a tie, what is already stored is kept.
- A profile is never withdrawn. A person changes it by publishing a newer one, and removes the picture or the name by publishing one without the field; a deletion may not name it, and a relay refuses one that does with `blocked: only the author may delete an event`.
- A profile without a name has no stand-in on the wire. The reader decides what to show; Media Centaur shows **Unnamed**.

## Deletion (kind 5)

A person withdrawing their own activity of any kind. Standard NIP-09, restricted to the address form.

**Tags**

| Tag | Value | Required |
|---|---|---|
| `a` | `<kind>:<signer pubkey>:tmdb:<media_type>:<tmdb_id>` — the address of the activity being withdrawn, `kind` one of 32164, 32161, 32163. One `a` tag per deletion. | yes |
| `e` | The id of the activity event, if known. | no |
| `deleted_at` | When the person withdrew it, Unix seconds. Absent means `created_at`. Same split as an activity's domain time: `created_at` decides, `deleted_at` is shown. | no |

`content` may carry a reason; readers ignore it.

**Rules**

1. A deletion applies only to the signer's own activity: the pubkey inside the `a` tag must equal the deletion's `pubkey`. A relay refuses anything else.
2. A deletion applies to an activity whose `created_at` is at or before the deletion's.
3. A relay that accepts a deletion removes the addressed activity and stores the deletion in its place. A signer's address — kind included — therefore always holds exactly one record: an activity or a deletion. A relay never holds both, and never more than one of either.
4. An activity arriving at an address whose stored deletion is newer than the activity is refused. An activity newer than the stored deletion replaces it: the statement is made again.
5. Readers keep a deletion as a tombstone on their copy of the activity. The activity is hidden, not removed, so a copy of it arriving later from another relay cannot bring it back. A newer activity for the same address revives it.
6. Deletions are kept as long as the address is deleted. Rule 3 bounds storage to one record per signer per kind per title however many times a statement is made and withdrawn.

## Reading and sync

The app keeps one long-lived connection per relay and, on every connect, opens two subscriptions:

| Subscription | Authors | Kinds | Purpose |
|---|---|---|---|
| `feed` | followed keys plus the install's own | 32164, 32161, 32163, 5, 12160 | what friends did, withdrew and say about themselves |
| `own:<relay url>` | the install's own | 32164, 32161, 32163, 5, 12160 | what this relay holds of ours |

**From the start, every time.** Every connect reads the relay's whole stored set for the subscription; the app keeps no `since` cursor. A relay holds one record per signer per kind per title (Deletion rule 3), so a friend group's history is a page or two, and a cursor keyed on `created_at` would skip a message published late with an older stamp — a withdrawal made while offline. Re-reading is idempotent: a reader ignores anything not newer than what it holds.

**Paged.** The app asks for at most 500 events per request. A batch that comes back full is followed by another request with `until` set to one second before the oldest `created_at` in the batch, until a batch comes back short.

**Own-events diff.** When the `own:<url>` subscription reaches end-of-stored-events, the app publishes to that relay every own activity, deletion and profile the relay did not send. This is how a message made while offline, or before the relay was added, reaches it later.

**Roster changes.** Adding or removing a friend re-issues `feed` on every relay with the new author list.

## What a relay must do

For a relay to carry Media Centaur traffic:

| Requirement | Detail |
|---|---|
| Authentication | Challenge on connect (NIP-42). The app answers immediately and never reacts to an `auth-required:` rejection. |
| Access | Reads and writes gated by an allowlist of public keys. |
| Kinds stored | 32164, 32161, 32163, 12160 and 5, with the rules above. Every other kind, the retired 32160 and 32162 included, refused with `blocked:`. |
| Addressable storage | One record per signer per kind per address, activity or deletion (Deletion rule 3). |
| Replaceable storage | One record per signer per kind for 12160; a newer `created_at` replaces, a tie keeps the stored one; a kind 5 may not name it (refused with the author wording). |
| Deletion checks | Deletion rules 1, 2 and 4. |
| Filters | `authors`, `kinds`, `since`, `until`, `limit` (NIP-01). `limit` capped at 500. |
| End of stored events | `EOSE` after the stored matches of every `REQ`. |
| Message size | Accepts a client message of at least 128 KB. A profile with an avatar is about 90 KB on the wire. |

**Rejection reasons.** Fixed strings; the app shows them on the relay row.

| Situation | Answer |
|---|---|
| `REQ` before authentication | `CLOSED <sub> auth-required: authenticate to read from this relay` |
| `EVENT` before authentication | `OK <id> false auth-required: authenticate to write to this relay` |
| Authenticated but not on the allowlist | `restricted: this key is not a member of this relay` on both |
| A member publishing another key's event | `OK <id> false restricted: the event author is not a member of this relay` |
| A kind the relay does not store | `OK <id> false blocked: kind <n> is not stored by this relay` |
| A deletion naming another signer's address | `OK <id> false blocked: only the author may delete an event` |
| A deletion naming a profile | `OK <id> false blocked: only the author may delete an event` |
| An activity older than the stored deletion of its address | `OK <id> false blocked: a newer deletion exists for this address` |
| A deletion for an address the relay never held | `OK <id> true` — nothing to remove, still a valid statement |

## Changes

| Date | Change |
|---|---|
| 2026-09-02 | First version: kind blocks, Recommendation (32160) with content version `v`, Deletion (5), incremental and paged sync, relay requirements. |
| 2026-09-04 | Domain times: `recommended_at` in a recommendation's content, `deleted_at` tag on a deletion; `created_at` decides, the domain time is shown. Sync reads from the start on every connect; the `since` cursor is gone. Relay requirements unchanged. |
| 2026-09-05 | Activities: Watched (32161, with `watched_at` and `episode`) and Tracking (32162, with `tracked_at`) beside Recommendation, sharing its envelope and address. A deletion's `a` tag names the kind it withdraws. Relays store the two new kinds and key the address slot by kind (social-relay v0.4.0). |
| 2026-09-11 | Listing (32163, with `listed_at`) replaces Tracking: published when a title first reaches List, withdrawn by a deletion when it drops below. 32162 retired — never reused, refused by relays, dropped by readers. Relays store 32163 and refuse 32162 (social-relay v0.5.0). |
| 2026-09-12 | Review (32164, with `sentiment` of `dislike` / `like` / `love` or absent for none, `text`, `reviewed_at`) replaces Recommendation: an opinion of any valence, neither field required. 32160 retired — never reused, refused by relays, dropped by readers. Relays store 32164 and refuse 32160 (social-relay v0.6.0). |
| 2026-09-28 | Profile (12160, with `name`, optional, capped at 50 characters): the first replaceable kind, one per signer, never withdrawn. Both subscriptions and the own-events diff carry it. Relays store 12160 as one record per signer and refuse a deletion naming it (social-relay v0.7.0). |
| 2026-09-28 | Profile `avatar` (`type` of `image/webp`, `image/png` or `image/jpeg`, base64 `data`, at most 64 KB decoded, opening with the type's signature), optional; a reader stores the bytes and never decodes them. Relays accept a client message of at least 128 KB; social-relay's Nostr layer (khatru) accepts 512 KB, so no relay release was needed. |
| 2026-09-28 | Profile `hue`, an integer 0–359, optional: the person's colour as an angle on the oklch wheel, drawn at the reader's lightness and chroma (UIDR-048). A non-integer or an angle out of range drops the profile. No relay change. |
