# app/prompts/debugging_prompt.rb

`DebuggingPrompt` is the Debugging judge's text, reached through
`VariantPrompts` as `PrReviewPrompt` is. The prompt shows the public case
first and then, under its own heading, the stages and key the engineer
cannot see yet, so the judge can check that stage 1 leaks nothing and that
the evidence narrows in order.

This judge and grading are the only provider prompts that see the key. The
reply is parsed with `log_raw: false` in `AiService#judge_section`, since it
can quote the key.

The defect list is rendered from `Debugging::Judgment::DEFECTS`, the list the
parser accepts, with each line's text fetched from `DEFECT_GUIDANCE`, so the
prompt never names a defect the parser would refuse. A spec holds the two key
lists equal, and `section_judge_prompt_spec` pins the system prompt at every
level, the prompt and the schema, as it does for PR Review's judge.
