# app/prompts/debugging_prompt.rb

`DebuggingPrompt` is the Debugging judge's text, reached through
`VariantPrompts` as `PrReviewPrompt` is. The prompt shows the public case
first and then, under its own heading, the stages and key the engineer
cannot see yet, so the judge can check that stage 1 leaks nothing and that
the evidence narrows in order.

This judge and grading are the only provider prompts that see the key. The
reply is parsed with `log_raw: false` in `AiService#judge_section`, since it
can quote the key.
