# DailyRecallsController

The signed-in dashboard posts the observed exercise scope to offer recall
and posts the returned recall ID and date to complete it. The service
owns authorization of that record, date checks and grading. Both actions
use the normal session and CSRF checks. They can run without a provider
key because recall uses the repository bank.

The response contains the service's public payload. An omitted offer
contains only its status. Stale input returns a conflict and unavailable
records return a missing-resource response.
