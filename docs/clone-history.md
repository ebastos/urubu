# Clone history: H010 and H016

H010 and H016 are opt-in historical checks for normalized clone growth and
for divergence between copies that used to be identical. They use the same
old/current source inventory as H002: tracked Blood files after configured
exclusions, Git rename mapping, and the R001 token floor. They do not run the
application or its tests. H002, H010 and H016 can read historical source
without typechecking it; H001 and H003 still require historical compiler
evidence when selected.

Select them with a revision:

```sh
urubu diff HEAD~1 --select H010,H016 --format json
urubu diff HEAD~1 --compare
urubu review --base HEAD~1 --select H010,H016
```

`--compare` includes H001, H002, H003, H008, H009, H010, H011 and H016 when enabled by policy.
A normal `check` does not reconstruct history. H016 is informational; a
`--fail-on warning` or stricter default gate does not fail on it, while
`--fail-on info` does.

## H010: normalized clone growth

H010 groups bodies after numbering identifiers by first use, like R002.
Literals and keywords are preserved. For each normalized group it compares
redundant copies, `max(size - 1, 0)`, between the old and current inventories.
Growth of exact bodies is subtracted: an exact-only group remains an H002
concern and does not produce a duplicate H010. The `actual` value is the
growth that is not already exact H002 growth, with `limit` zero.

The finding is anchored to a current copy that represents normalized-only
growth where possible. Up to four related current locations are included in
the message. In grouped reports, the same locations are structured `related`
entries with path, line, column, symbol and the `clone-related` kind, and
`before`/`after` hold the redundant-copy counts. Identities that occur more
than once in either inventory are skipped, because a path and function name
alone cannot match them reliably.

H010 uses the H002/R001 inventory, not the independent R002 threshold. If a
body leaves that inventory (for example, by shrinking below the floor), it
is not compared. This is a token-level signal, not proof that the routines
should be merged.

## H016: divergence of previously identical copies

H016 starts with old exact-clone groups of at least two routines. If their
current bodies are no longer all identical, it compares the surviving
routines with the same sorted five-token multiset Dice measure used by R004.
At least one pair must have a different exact body and at least 70% shared
five-token logic. One informational finding is emitted per qualifying old
group, anchored to the routine with the most qualifying relations (ties keep
the earliest current occurrence). `actual` is the highest similarity for the
anchor; `limit` is zero.

The message names up to four concrete current related locations and their
similarity. Grouped reports also expose those locations as structured
`related` entries and record the `identical` to `divergent` state transition.
H016 can anchor an unchanged file when another copy changed, so `diff` retains
it even when the anchor path is outside the changed-file set. It is a review
prompt, not a claim that either variant is wrong.

### Bounds and limitations

- At most 32 old exact-clone groups and 8 routines per group are considered.
- Pairwise comparison is at most 28 pairs per group, with up to 4 related
  locations in the message.
- Similarity vectors share a 524,288-hash budget per comparison. Candidates
  beyond the budget have no similarity vector and do not contribute to H016.
- Ambiguous path/name identities are skipped in both old and current trees.
- Deleted, renamed or newly added routines do not count as surviving copies.
- Bodies above the R001 inventory floor are compared; token similarity is
  not semantic equivalence and can miss moved blocks, renamed literals or
  large rewrites.
- H016 is an informational heuristic. Missing candidates or exhausted
  bounds do not turn into a clean bill of health for the project.

See [the rule guide](rules.md) for the complete catalogue and comparison
limits.