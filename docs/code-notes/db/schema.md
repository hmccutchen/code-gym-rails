# Database schema

`daily_recalls` belongs to the account and original exercise. Its
account/date index prevents a second row on the same local date.
Constraints check status, result and positive question and manifest
versions. The model checks that outcome fields agree with status.
