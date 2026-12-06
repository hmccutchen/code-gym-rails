# AiModelPreferences

Reads the persisted target for each inference responsibility. A SQL NULL
preference means Provider defaults. An explicit preference contains one
default and optional overrides. An absent override inherits the default.
An invalid stored target stays unresolved, so it cannot silently obtain a
legacy provider or a different paid model.

Generation reads only its draft and judge targets when comparing settings
across capture and commit. The route resolver independently checks their
catalog evidence and credentials before dispatch.
