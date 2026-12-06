# ProviderModelCatalogsController

The signed-in Setup catalog reader projects entries and refresh times from
the current saved-key revision. It marks the response `no-store`. The
refresh POST uses normal CSRF protection and passes the signed-in account
ID and a provider with a saved key to the shared job entry point. The
refresh job reserves work under the owner lock and queues it after commit. It can return
an in-progress result or a cooldown before making any provider request.
