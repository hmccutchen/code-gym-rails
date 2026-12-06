# ModelCompatibility::Openai

Native listing establishes model availability and an announced shutdown date.
The comparison document separately establishes support for the Responses
endpoint. The public metadata provides text and token facts. The OpenAI
Structured Outputs guide describes JSON mode in Responses, where Coding Gym
uses a schema in the prompt and requests a JSON object on the wire. The
compatibility policy requires positive structured-output evidence for judging.
A model with insufficient evidence can stay visible without enabling judging.

A capped group uses a reasoning effort of none when the model supports it
or omits the reasoning field when metadata explicitly reports a model without
reasoning. An uncapped group may use an evidenced low or minimal effort.
Explicit routes do not gain an extra reasoning allowance. The existing
Provider defaults routes retain their own controls. [Structured outputs and JSON mode](https://developers.openai.com/api/docs/guides/structured-outputs#structured-outputs-vs-json-mode)
