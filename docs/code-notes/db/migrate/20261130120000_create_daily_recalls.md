# CreateDailyRecalls

The account/date unique index backs the one-offer invariant. Foreign
keys tie a recall to its owner and original exercise. The web
pre-deploy migration creates the table before the dashboard and account
deletion can use it. Worker jobs neither read nor write recall rows.
Once offers exist, a web rollback must retain deletion coverage for
those rows.

The migration's `down` refuses with `ActiveRecord::IrreversibleMigration`
while any recall row remains, including an open offer. An empty table can
be dropped and recreated by `up`. The rollback takes an `ACCESS EXCLUSIVE`
table lock before checking for rows and holds it through the drop in one
transaction, so a concurrent insert cannot slip between them. The lock
wait is bounded to five seconds, following the Learn ownership migration.
