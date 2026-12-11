# app/javascript/controllers/exercise_addition_controller.js

## Picker and request identity

The Add picker uses the Swap sheet's presentation with separate actions. It
posts one choice token for a kind or a named format. Server state controls
the available options. Older state replies supply the list of ordinary
kinds. Posting, active generation and an inert
answer form disable Add; a submitted reply hides the trigger.

The options sit in one fieldset per capability family, each a `family`
target with a visible legend. The server renders a family `hidden` when none
of its choices is available. After a reply re-hides the options, the
controller hides each family with no option left showing and shows it again
once one returns. This is display only: the reply's `available_choices`
still decides which options show, and the controller holds no list of which
choice belongs to which family beyond the markup. Opening the sheet focuses
the first option still showing, which is in the first family still showing,
since the families render in menu order.

One in-memory UUID identifies an acceptance request. Repeated taps cannot
start another POST. If transport never returns a reply, retry keeps the UUID
and kind so the server can replay the accepted operation. A received failure
ends that attempt; the next explicit request gets a fresh UUID. A reload
reconstructs durable operation state from the server rather than persisting a
second client operation ledger.

## Read-only status and inserted cards

Polling carries the form's scope and manifest revision. A request ticket
ignores older responses; scope and revision checks reject replies for another
set or an older structure. Active work keeps polling, and focus or visibility
can refresh a terminal page. Polling never recovers or changes operations.
Expiry is displayed as a retryable failure, with recovery left to a mutation.
For an explicitly configured account, a failed or expired operation also
shows a link to model settings. The link does not identify the failure cause.
When terminal reconciliation remains incomplete, the controller retries the
status read once at the normal poll interval, then offers Check readiness
again. Wrong-scope and not-current replies stop polling. Disconnect cancels
the timer and listeners.

`answer_form#reconcileStructure` inserts only missing cards. The Add controller
never replaces existing inputs, ratings, folds or duck text. Newly inserted
cards adopt their rendered ratings. Once the cards are mounted and connected,
the answer form checks readiness for the visible draft in a separate read.
The insertion event initializes diagrams and
code-width observation through their existing controllers.

The controller uses the shared request and save-status modules. A manifest
conflict or active-operation refusal refreshes structure without dropping
drafts or automatically submitting. The server remains responsible for
ownership, eligibility, request limits and submission safety.
