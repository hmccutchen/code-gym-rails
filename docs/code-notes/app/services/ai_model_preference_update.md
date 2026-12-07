# AI model preference update

The Setup save takes the current account's row lock before comparing the form's
baseline, reading the model catalogs, and writing preferences. Catalog
publication and key replacement already take that same lock. The write is
therefore checked against one current version of the saved credentials and
catalogs. The account's last complete catalog can still supply compatibility
during a temporary discovery failure.

Each effective responsibility needs positive compatibility for its exact
target. The default and overrides are saved together. Blank overrides are
omitted so those responsibilities inherit the default. The explicit reset
clears the preference column and returns the account to Provider defaults.

Generation hold cleanup runs in the same save. A hold whose route still
matches is preserved. Setup does not clear the last reported provider failure,
which can describe another responsibility and does not persist enough route
identity to distinguish that case reliably.
