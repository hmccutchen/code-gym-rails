# ModelCompatibility::Gemini

The authenticated Gemini Models API supplies access, token limits and the
thinking flag. Google lists Interactions model support separately. Public
metadata supplies text modalities and evidence for supported thinking levels.
Judging requires an example of the exact model using the REST Interactions
schema format. The official structured-output examples use the API revision
that is now the default for headerless requests. Explicit conversations use the documented
stateless Interactions step array.

A model may use the existing tight output caps with verified minimal
thinking support or a native declaration that it has no thinking. A model
limited to low can be eligible for an uncapped responsibility.
Thought tokens consume the hard cap, so switching from minimal to low
can use the tokens the application needs for the answer. Provider defaults
retain their existing wire behavior. [Thinking limits](https://aistudio.google.com/docs/thinking#token-limits) · [Interactions format](https://aistudio.google.com/docs/structured-output#json-schema-support) · [Interaction requests](https://aistudio.google.com/api-reference/interactions-api/create-interaction)
