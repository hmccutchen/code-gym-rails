# app/views/dashboard/_generating.html.erb

## The controller

`data-controller="generating"` drives this panel;
`docs/code-notes/app/javascript/controllers/generating_controller.md` covers
the poll, the teardown flag and why the IIFE and the `DOMContentLoaded` wrapper
are gone.

## Which set it waits on

`waiting_on` is the set `DashboardController#show` found regenerating, or nil
while a new day's set generates. With a set, the poll URL carries its id, so
`#status` answers for that set even after midnight changes the date;
`docs/code-notes/app/controllers/dashboard_controller.md` says why the nil case
keeps reading today's set.

## Attempt cap

`maxAttempts` derives from the poll interval and the larger of
`CallProfiles::JUDGED_GENERATION_BUDGET` and
`DailyExercise::REGENERATION_STALE_AFTER`, so a slower judged day never times
the panel out before the job it is waiting on can finish. The view computes it
because those constants are Ruby's.
