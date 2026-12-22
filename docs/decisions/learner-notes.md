# Learner notes

With learner notes turned on, the submitted set offers a question asking
the engineer to explain a concept in their own words. A saved explanation
gets a short reply. Background extraction reads the day's duck thread,
answers, explanation and any historical note still attached to that set.
It keeps up to five open reminders, which the engineer reads, closes and
deletes on Account, and which the next new daily set may use.

The original learner notes decisions were made on 2026-11-16 through
2026-11-18. On 2026-12-01, the owner retired the optional pre-submission
note box and its suggested question. Duck conversations and explanations
remain the active ways to share confusion. Previously saved notes remain
readable on submitted Today and Account and keep their existing deletion
and retention rules. Submit has no note-specific save step.

## Why

The duck is where questions come up while the engineer is stuck, and before
this change nothing read them. Most of those questions name no glossary term,
so matching words cannot sort them; sorting them needs a provider call. The
existing loop adapts only from submitted, graded answers
(`personalization-loop.md`). A question asked while stuck is a different
signal: it says what was unclear, where a grade says only how the answer came
out. An explanation in the engineer's own words shows a gap more directly
still.

## The explain question

**The explain question** (`ExplainQuestion`) is offered on every submitted day
with a usable concept tag, whether or not the engineer used the duck or rated
anything too hard. The default concept follows a duck or "too hard" signal
when there is one and is otherwise the first usable section. It steps aside
from a concept explained in the 7 days before when another option exists. A
selector lists the day's other concepts. The wording is one of three fixed
phrasings, chosen by how many times that concept was explained before. The
pick is stored with the text on the one save, and the box then locks.

## The reply, and why it is a separate call

A saved explanation gets one line on what was sound and, only when the
explanation states a misunderstanding, one line correcting it, under a
heading that says it is feedback, not a grade. It never asks for another
answer.

Three ways to build it were compared:

- **Extending the review follow-up.** The follow-up prompt sends the
  section's review text and the answer, which this reply must not read, and
  its endpoint needs a reviewed section and spends a follow-up. Using it would
  mean a new prompt and a new cap under an old name.
- **A second output of the extraction call.** Extraction may run at the end
  of the day, so the reply could arrive hours later. It would mix words meant
  for the engineer into a call meant for structured items, and a failed or
  skipped extraction would lose the reply too.
- **A separate small call** (chosen). It reads only the concept's name, the
  question's phrasing and the explanation. It answers while the engineer is
  still on the page, and a failure takes nothing else with it. Its cost is in
  the same range as the second option.

The reply is the provider's words, not the engineer's, so it is never
evidence: extraction and generation never read it.

A failed reply call is worded like every other provider failure
(`what-a-person-is-told-when-a-provider-fails.md`): `ProviderFailureText`
on its own `explanation_reply` surface, which says the feedback did not come
back and that the explanation is saved, with the failure's kind in the
reply so the page knows which it was.

A page names the explanation it shows: the saved box carries the note's id
and a stamp of the explanation (a short hash of its section, concept,
phrasing and text), and a reply request posts both back. The explanation can
be deleted and another saved from a second tab or the Account page, on the
same row or a new one, so a request whose id or stamp no longer matches is
refused with a conflict and the whole box as it is now, before it takes a
claim or spends an attempt. The answer after the call checks the same pair,
so a reply asked for one explanation never shows under another. An
identical explanation saved again has the same stamp, and a reply to it
fits either.

A box can be rendered while another request holds the reply's claim: a
second tab, or a reply request refused as busy. That box shows the waiting
line and does not ask, so it reads the box's state from
`GET /learner_explanation/reply_status`, which takes no claim, spends no
attempt and makes no call. It waits a second, then doubles the wait up to
30 seconds, and stops once the box shows the reply or Try again. If the
claim's stale time passes first, it reveals the waiting box's Try again, so
the engineer can ask once the abandoned claim has lapsed. A status read the
server answers with an error and no box stops the reads and shows the
message with Try again beside it; a read that gets no answer at all keeps
to the same doubling schedule. The same hidden
Try again is revealed when the request a box sends as it connects gets no
answer at all, so a dropped first request never leaves the box waiting with
no way to ask again; the server's claim and attempt checks still decide
whether that second request calls.

## Extraction

`ExtractLearnerItemsJob` makes at most one call per set, with at most two
attempts. It waits for the explanation: an early run follows the
explanation's save, or follows the submit when the day has no explain
question, and a fallback runs at the later of local midnight and an hour
after submit. Each run takes an advisory lock on the set and re-reads, under
it, the set's ledger and the note row. The ledger (`LearnerExtraction`)
keeps text-free counts in `plan_notes["learner_extraction"]` on the day's
`DailyExercise`: the extraction attempts, the time the set closed and the
explanation reply's attempts. It is written under the exercise row lock and
merges only its own key, so generation's notes are untouched. It makes no
call, and closes the set, when learner notes are off for the account
(`LearnerNotes.on_for?`: the setting and the account's own key),
the key is held after repeated failures, or the day has no duck turn, note
or explanation. A run carries the response it was queued for, so a run
queued before Start over or a regeneration stops instead of reading the new
set. Counting its attempt and closing the set check that response again under
the ledger's locks, so a run whose set was started over after it read the
ledger leaves the replacement's ledger untouched.

**Deletion during the call holds.** The call runs outside every lock. The
merge re-checks, under the user row lock it already holds, that the set's
response is still the one read and that the note and the explanation still
hold the text the call read. It drops an item citing anything deleted
meanwhile, and writes nothing once the set was replaced. Delete all cannot
know which set a call is reading, so it stamps a text-free forgotten time on
every set the account has, creating the ledger where a set has none yet; a call whose set's stamp moved after it read
the set writes nothing, even an item citing only a duck turn (owner's
decision, 2026-11-18). In both cases the job leaves the ledger as it is,
since after Start over it belongs to the response that replaced the one
read. A note row or a set
deleted mid-call never makes the job or the reply endpoint fail: the job
logs a named outcome, and the endpoint answers with the box's current state
or the refusal text as JSON (owner's decision, 2026-11-18).

**What it reads.** Each active section through `SectionContext.render`, with
no answer key; the engineer's answer; the duck turns; the note and the
explanation; the open items without ids, leaving out any past its expiry
on the owner's local date, since the merge expires those before it compares
keys; and the labels of items closed in
the last 30 days, a few per concept. Every piece of typed text reaches the
prompt as data inside the engineer's tags, and the duck's own turns have
those tags defanged, so a duck reply cannot pass its words off as the
engineer's.

**What it never reads.** Review text, ratings, answer keys, `ConceptMastery`,
another day's text and the explanation's reply. The prompt asks for an item
only from what the engineer typed: an explicit mistaken claim is a
misconception, a stated uncertainty is a concept, and a curious question is
a term. A belief the engineer corrected later, one only the duck suggested,
an incomplete explanation and an ambiguous case yield nothing. An explanation
is not a sign of difficulty.

## The items and the merge

A label states in the third person what the engineer asked or wrote, such
as "Said an index only speeds up reads." or "Asked what eager loading
means." It never addresses the engineer ("You believe...") and never passes
a verdict ("Needs practice with..."): the engineer reads these labels on the
Account page, and a statement of what they wrote is something they can
check, where a verdict reads as a grade. The prompt asks for under 140
characters, which leaves room inside the 160-character limit the boundary
enforces, so a label that runs a little long is still kept (owner's
decision, 2026-11-18).

`LearnerItemsReply.parse` checks the reply at the boundary and writes nothing.
It drops an item with an unknown kind, a concept outside the engineer's
vocabularies, a label over one line or 160 characters, a bad term, or no
valid evidence. The server stamps every evidence reference with the set's
date and ignores any id or date in the reply.

`LearnerItem.merge!` is the one writer of new items. Under the user row lock
it expires overdue open rows, then:

1. collapses items in the reply that share a key (concept, bucket, kind and,
   for a term, the term);
2. lets an open item with the same key absorb its repeat, keeping the label
   the engineer already read and at most five references. The note and
   explanation references dated on the row's oldest evidence date always
   stay (at most two), since the label paraphrases that day's text and
   deleting it must still find the item; the other slots go newest first,
   whatever the source, so a newer duck or answer repeat still moves the
   item's evidence and expiry forward (owner's decision, 2026-11-18). A
   later note or explanation citation can therefore drop off, and deleting
   it then leaves the item. One rare gap stays open: an older set's run that
   merges late moves the oldest date, so the pinned day can change;
3. holds back a match for an item used in the last 30 days;
4. inserts the rest, at most three new a day, with `returned_after` when the
   engineer closed the same key with "I've got this";
5. displaces the open items with the oldest evidence past five.

The provider cannot close an item. An item closes when it shapes a set, when
it expires, when it is displaced, when the engineer presses "I've got this",
or when the engineer deletes it.

**Strengths are not stored.** The prompt block may do three things: nominate a
concept, aim one problem, define a term. None of them has a use for "the
engineer is good at this". A strength could only skip a concept or raise its
level, and both change difficulty or coverage, which belong to graded
evidence through `ConceptMastery` and the rung ledger.

## Open reminders reach the daily exercise

Decided and built on 2026-12-22 (CG-07.6, #838). Until then nothing read the
open items but extraction and the Account page, so a reminder said what to
practise next and the next exercise did not know it. The owner made three
choices: no switch of its own, the generating model picks from the saved
reminders, and the rule that generation never reads them is gone.

**When.** A new automatic daily set reads them, when `LearnerNotes.on_for?`
holds. Add, a regeneration and immediate finding practice do not: the
engineer asked for those, or they replace a set that had its turn. A
reminder used by a set that is regenerated later stays closed.

**Code decides what may be read.** `ReminderOffer` takes the finished plan
and the reminders captured under the user lock, as plain values. It offers
nothing on a retention check, which tests recall without help, on a section
with a finding source, or on a bug hunt. It offers only concepts the section
can tag today, from the vocabulary the prompt prints. A misconception or a
concept can shape the task, so it needs a section with no assigned concept,
or one assigned the same concept in the same bucket at normal demand with no
review gap. Practice's own diagnosis from a graded review wins. Every other
section may read terms. A reminder never changes the kind, the assignment,
the level, the easing, the size or the format, and the planner never sees one.

**A resting concept waits.** The owner decided on 2026-12-22 that a
misconception or concept reminder is not offered while `ConceptMastery` holds
that concept at `paused` in that bucket. The pause exists to give an engineer
who keeps struggling a break, and a reminder would have brought the concept
straight back at normal demand. The reminder stays open and can be offered
once the rest ends, if it has not expired. A term on the same concept may
still be offered.

**The model decides what fits.** There were two ways to choose: code could
pick one reminder and require it, or the model could see the whole offer.
Code cannot tell whether a misconception suits today's format or whether a
term belongs in the scenario, and a forced reminder makes a worse exercise.
So the prompt lists every offered reminder with a short reference, asks the
model to read all of them, and says using none is a good answer. At most one
may shape the task and at most two terms may appear, so one exercise does not
try to teach everything at once.

**The server checks the answer.** The model returns the references it used.
A misconception or concept counts only when the delivered section carries its
concept, and a term only when it stands as a whole term in the section's
scenario or question. The owner chose those two fields on 2026-12-22, because
the page prints them for every kind. A term found only in a title, a
reference, an option or code stays open, since some kinds never show those or
hold them back until submission. The prompt asks for the term in the scenario
or question to match. The check runs again on the final section, because a
retry replaces the draft and a judge's edit can remove a term. A claim that fails is ignored; it never
costs the engineer the section. The check cannot tell whether a task really
exposes a misconception. It closes one on the model's word plus the concept,
and new evidence opens it again.

**Closing.** The reminders used close as `used`, dated by the set, in the
transaction that saves it. One the engineer dismissed or deleted during the
call is left alone and the set still saves. Unused reminders stay open until
they expire. `plan_notes["reminders"]` holds how many were offered and how
many of each kind closed, with no text. An account whose offered reminders
are never used shows up there as offers with an empty `used`. The key is
absent when no reminder was eligible for the section, even if some were open,
so the record cannot tell that day from one with no open reminders.

**A retry gets the same offer.** The offer is settled before the draft, and a
rejected draft closed nothing, so the retry may use any of the same
reminders. If using one is what caused the rejection, the retry can choose it
again.

**The setting is read once, at capture.** A set already being generated keeps
its offer if the engineer turns the setting off during the call. A used
reminder still open when the set is saved closes as `used`, because it did
shape that set.

## The setting

`users.learner_notes_enabled`, off by default, turns on the explain question,
the reply, extraction and the reminders a new daily set reads for one
account. It is offered only to an account on its own key. With it off, Today
and every prompt are as they were before learner notes.

**The deployment switch is gone (2026-12-22).** Until then a `LEARNER_NOTES`
environment variable, exactly `"1"` on web and worker, also had to be on
before the setting was offered. It let the feature ship dark. The owner is
the app's only user and production already ran with it on, so the owner
decided that the account's setting and its own key are the only control.
Production behaves as before, and the variable is no longer read. A machine
or deployment that had it unset, such as local development, now offers the
setting too.
`LearnerNotes` moved from `app/clients` to `app/models`, since it reads no
environment and is now a pure decision about an account
(`folders-by-layer.md`). To stop learner notes, turn the setting off on
Account.

## The Account page

The Learner notes section shows while the setting is offered or the account
still has rows. It lists open items with the concept, the kind in plain
words, where each came from, the dates it came up and its expiry; a returned
item's history as plain fact; items dismissed or used by a set in the last 30
days, a used one with the date of the set it shaped and no way to reopen it,
since new evidence brings it back; and
each day's note and explanation. Delete all shows whenever the account has
any learner row, listed or not, so an expired item, or one marked as got
or used more than 30 days ago, can always be deleted; the privacy page says
what is listed and that Delete all removes everything. Every action runs
under the user row lock.
The page reads no `ConceptMastery`, no item leaves because a concept was
mastered, and its fixed copy names no tier, score or level, so nothing on it
implies a mastery tier.

## Privacy and retention

Notes and explanations are kept 365 days by their set's date, as duck threads
are. Closed items of every status are deleted 90 days after `closed_on`.
`SweepLearnerNotesJob` does both, daily. It first expires every overdue open
item, by its owner's local date, as a merge would: an account that stops
submitting runs no merge, and its open items would otherwise be kept
forever. Both tables are deleted with the
account (`deleting-an-account.md`), and a waiting fallback job, which names
the user, is discarded with it. The note, the explanation and the reply are
filtered from logs and `inspect`. The privacy page states what is stored,
the request that reads it, the reply's own request and both periods, with every number read from `PrivacyNotice.facts`.
It says so to every reader, whatever their setting. Until 2026-12-22 the page
left these lines out while the deployment switch was unset (owner's decision,
2026-11-18); with the switch gone they always show.

## Deletion keeps no record

Delete removes the item and nothing remembers it. So the same item can be
written again from later evidence, a deleted used term no longer holds a new
one back, and a deleted closed item sets no `returned_after`. A record kept
to stop an item coming back would itself be a record of what the engineer
asked to have deleted.

Deleting a note or an explanation deletes every item that cited it, even
one a duck question or an answer also supports, since its label may
paraphrase the deleted text. Deleting the explanation deletes its reply. A
row left with neither a note nor an explanation is deleted outright, and
Delete all deletes every item and every note row; no empty marker row stays
behind (owner's decision, 2026-11-18). The set is still never read twice:
its ledger, on the set and not on the note row, keeps the counts that say it
was read, and deleting also discards any extraction still waiting for that
set from the queue, or every waiting one on Delete all. The ledger holds no
text, so keeping it keeps nothing the engineer asked to have deleted.

## A replaced set starts with no note

Regenerating a set or Start over deletes that day's note row, in the same
transaction as the change it makes: the note, its question and any
explanation were written about sections that no longer exist. A set can be
regenerated after submission until its review starts, so extraction may
already have read the old set. Deleting the row then works as deleting a note
on the Account page does: that date's note and explanation evidence goes, and
every item that cited them is deleted, even one with other evidence. Items
that cite only the old set's duck turns or answers stay, since they describe
what the engineer asked or wrote, which still happened. Regeneration
replaces `plan_notes` wholesale and Start over drops the ledger's key, so a
replaced set starts with fresh counts, as it starts with no note. A page still showing the replaced set gets the refresh
refusal when it saves an explanation.

Regeneration changes the set's draft scope, and Start over keeps it.
The explanation save includes the submitted response id as well as the
scope. The server refuses an explanation for a response that has been
replaced.
