# AI model preference update

The Setup save takes the current account's row lock before comparing the form's
baseline, reading the model catalogs, and writing preferences. Catalog
publication and key replacement already take that same lock. The write is
therefore checked against one current version of the saved credentials and
catalogs. The account's last complete catalog can still supply compatibility
during a temporary discovery failure. Validation loads each provider's
current-credential catalog once per save and looks up the selected models
in memory.

Each effective responsibility needs positive compatibility for its exact
target. The default and overrides are saved together. Blank overrides are
omitted so those responsibilities inherit the default. The explicit reset
clears the preference column and returns the account to Provider defaults.

Generation failure cleanup runs in the same save. When an effective draft
or judge target changes, the save can clear a setup notice from the prior
provider for that target or a key or billing notice tied to an obsolete hold
route. A hold that still matches the current route is preserved, as are
notices from unrelated providers.
