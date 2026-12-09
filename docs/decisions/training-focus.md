# Optional training focus

A learner can ask for a theme in future exercises from Setup. The choices
are testing, reliability, performance and maintainability. Each can apply
across languages. The learner can choose one, change it, or clear it and
return to the usual exercise mix. Saving the setting requires no daily
decision and adds no exercises.

## Storage and ownership

Setup writes the chosen key as a single entry in the existing
`users.focus_areas` array. Clearing it writes an empty array. Older
profiles may already have several entries or a value outside the current
choices. Opening Setup leaves those values intact. A deliberate save may
replace them. The writer checks the form's baseline under the learner's
row lock so an older tab cannot overwrite a newer choice.

The selected theme belongs to the account. Account deletion removes it
along with the user row. These controls require no migration or backfill.

## What the choice changes

The generator can use the theme when choosing a scenario for a newly
planned automatic exercise with no assigned concept. A finding, retention,
drill or other protected assignment keeps its own objective. Requests for
an extra or replacement exercise and fixed-concept retries use their
existing instructions. The focus adds no evidence to assessment or mastery.

Eligible drafts send a curated theme to the generation provider. Older
free-form focus labels are bounded and marked as learner-supplied text.

Capture the preference along with the new generation's inputs. A change
after capture takes effect on a future generation. It creates no job,
changes no exercise already delivered and leaves submitted work and Daily
Recall alone.

## Release order

Older generators can read the array. They put its contents under “Priority
focus areas” even for Add, replacements and fixed-concept retries. A mixed
release can therefore send a newly saved theme to a protected draft.

Before merging for an automatic production deployment, hold the web and
worker deploys. For a coordinated rollout, close request and job admission,
drain or retire all older web, worker and one-off generation processes, and
start both services on the reviewed release. Verify their revisions and the
retirement of the old processes before restoring admission and automatic
deploys. Alternatively, release only the generator changes first. Introduce the
Setup control and endpoint in a separate release after confirming every
generator uses the compatible behavior.

Once learners have saved choices, preserve their settings on rollback.
Roll back to a revision that honors the training focus generation rules,
or keep writes and generation paused until compatible generators return.
