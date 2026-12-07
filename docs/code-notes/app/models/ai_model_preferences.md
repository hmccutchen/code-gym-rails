# AiModelPreferences

Reads the persisted target for each inference responsibility. A SQL NULL
preference means Provider defaults. An explicit preference contains one
default and optional overrides. An absent override inherits the default.
An invalid stored target stays unresolved, so it cannot silently obtain a
legacy provider or a different paid model.

Generation reads only its draft and judge targets when comparing settings
across capture and commit. The route resolver independently checks their
catalog evidence and credentials before dispatch.

Setup uses the normalized default and override readers to show the saved
choices. The baseline is an opaque HMAC over the account ID, stored
preferences, current saved credential identities, and the active legacy
provider in both modes. That provider determines where requests go after a
reset to Provider defaults. Verification happens under the account lock.
The form receives the digest only.
