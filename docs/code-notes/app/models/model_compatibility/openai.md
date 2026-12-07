# ModelCompatibility::Openai

Native listing establishes model availability and an announced shutdown date.
The comparison document separately establishes support for the Responses
endpoint. The public metadata provides text and token facts. The OpenAI
Structured Outputs guide describes JSON mode in Responses, where Coding Gym
uses a schema in the prompt and requests a JSON object on the wire. The
compatibility policy requires an official Responses JSON-object example for
the exact model. A model with insufficient evidence can stay visible without
enabling judging.

A capped group uses a reasoning effort of none when the model supports it
or omits the reasoning field when metadata explicitly reports a model without
reasoning. An uncapped group may use an evidenced low or minimal effort.
An explicit judge with a supported low effort can use the existing legacy
judge allowance when the verified output and context limits fit the full
budget. Other explicit responsibilities gain no extra reasoning allowance.
Provider defaults retain their existing controls. [Structured outputs and JSON mode](https://developers.openai.com/api/docs/guides/structured-outputs#structured-outputs-vs-json-mode)
