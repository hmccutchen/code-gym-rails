# config/routes.rb

## `service-worker.js`

The service worker route sets `format: false` for the same reason the manifest route does: without it, `/service-worker.js.html` would reach the controller as HTML and fail with `MissingTemplate`.

## `resource :push_subscription`

The subscription resource is not nested under `account`. A user makes one reminder choice, however many browser endpoints back it.

## `responses#pseudocode_critique`

This collection route takes no `:id` because it runs before submission, when today's response may not exist yet.

## `responses#readiness`

`POST /responses/readiness` uses a request body for the visible draft, which
keeps answer text out of the URL. It checks the current set before submission
and works when no response row exists.

## Learner notes

The explanation endpoint and the Account routes still handle new
explanations and deletion of saved text and reminders. The pre-submission
note save route was retired with its Today editor.

## Daily recall

`POST /daily_recall/offer` checks the dashboard's exercise scope and may
record an exposure. `POST /daily_recall` completes the account's recorded
question for its local date. Both use the signed-in session and standard
CSRF protection. The recall controller sends these requests independently
of answer autosave and submission.
