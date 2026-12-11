# Publish from personal main

`paul-HPA/starfield` is the private source for shared project files.
[Sync Starfield from personal main](https://github.com/Hidden-Prairie/starfield/actions/workflows/sync-personal.yml)
checks for changes every 30 minutes. Use **Run workflow** on `main` to publish
without waiting for the schedule.

New changes to the files listed in [the sync script](scripts/sync-personal.sh)
are published to this public repository, including site and package source.
Keep private material outside those paths. The sync excludes `.env*` files,
does not copy private Git history, and leaves each repository's workflows in
its own `.github` directory. A publish starts the package checks and rebuilds
the site and docs on GitHub Pages.

The organization Actions secret `PERSONAL_STARFIELD_READ_KEY` holds the private
half of the read-only deploy key for `paul-HPA/starfield`. Rotate the key on
the source repository, then update the secret here.

The `Starfield-Source` commit trailer records which personal commit supplied the
most recent published changes. The sync stops before pushing if the private
branch was rewritten or if changes overlap and cannot merge automatically.
Resolve overlapping changes in this repository so the sync can apply cleanly,
or publish the pending changes manually and include their full source SHA in a
`Starfield-Source` trailer. If the publish succeeds but triggering Pages or
package checks fails, rerun the failed follow-up job from the run summary.

To diagnose a failure, open the run in **Actions** and check its **Summary**.
For the Git output, click **sync** under **All jobs** and expand
**Publish shared project changes**, or run:

```sh
gh run view RUN_ID --repo Hidden-Prairie/starfield --log-failed
```

Keep public links and other shared code on personal `main`. Use the
organization repository for its own workflow and Pages configuration. Editing
the same part of a shared file in both repositories can block the next sync.
