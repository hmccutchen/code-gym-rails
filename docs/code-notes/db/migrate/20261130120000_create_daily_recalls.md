# CreateDailyRecalls

The account/date unique index backs the one-offer invariant. Foreign
keys tie a recall to its owner and original exercise. The web
pre-deploy migration creates the table before the dashboard and account
deletion can use it. Worker jobs neither read nor write recall rows.
Once offers exist, a web rollback must retain deletion coverage for
those rows.
