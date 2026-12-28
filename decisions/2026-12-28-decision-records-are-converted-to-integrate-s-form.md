creates: a-decision-is-never-edited @18c37d4b

# Decision records are converted to the form the integrate service reads

The owner decided on 2026-12-28 that this repository's decision records
are converted to the form the owner's `integrate` service reads, and that
the service's conventions replace the ones the records were kept under.

## Choice

1. A decision is one file directly in `decisions/`, named
   `YYYY-MM-DD-words.md`, that may begin with its links to rules and to
   earlier decisions. A rule is one file in `rules/` that holds its
   statement. `CLAUDE.md` § Decisions and Rules states the form.
2. A decision is never edited. A later decision supersedes it, whole or
   in the part it states. This replaces correcting a record in place with
   a dated amendment, and deleting a record that no longer holds.
3. No new ADR or UIDR number is given. A decision is cited by its
   identifier.
4. `decisions/README.md` and `scripts/gen-decisions-index` are removed.
   The list of decisions is read from the files (`decisions_list`).

## What was converted

The 106 MADR records of `decisions/architecture/` and
`decisions/user-interface/`, by a script, with their text unchanged
apart from the links between them:

* Each keeps its date and gains its series and number in its name:
  `2026-03-26-029-data-decoupling` in `architecture/` is
  `2026-03-26-adr-029-data-decoupling`. A citation such as ADR-029 in the
  code therefore still resolves, and none was rewritten.
* The front matter is replaced by one sentence under the title that gives
  the number, the status and the date of the last amendment in place.
* 8 `supersedes` links were written from what the records say in prose,
  7 of them in part and 1 whole (UIDR-049 supersedes UIDR-037).
* 48 `rests-on` links were written where a record says it amends,
  extends, enacts or builds on an earlier record that exists.
* 64 links to a record's old path, in 38 files outside `decisions/`, were
  rewritten to the new path. Every changed line in code is a comment or
  documentation.
* The two `template.md` files are removed.

## What the conversion found

Counted on the day, outside `decisions/` and `CHANGELOG.md`:

* The records are cited by number 1,774 times. 103 of the 106 are cited
  at least once. ADR-022, ADR-036 and ADR-069 are cited nowhere, in the
  code or in another record.
* The most cited are ADR-055 (93), ADR-041 (87), ADR-081 (85), ADR-071
  (85) and ADR-078 (65).
* 8 citations name a record that does not exist: ADR-065 (5), ADR-012 (2)
  and UIDR-003 (1). Inside the records, 9 citations name a deleted record:
  ADR-065, ADR-035, UIDR-007, UIDR-017 and UIDR-031.
* 44 of the 106 records were amended in place. Their amendments are kept
  as text.
* One record had the status `superseded`; the other 105 `accepted`.

## Not done

* A record that says "amends" is linked as resting on the earlier record,
  not as superseding a part of it. Which parts of which records no longer
  hold was not worked out beyond the 8 links above.
* No record was checked against the code.
* Rules: only a first few are written, each by a decision of its own that
  rests on the record it comes from. The other records have no rule.
* The 8 citations of records that do not exist are left as they are.
