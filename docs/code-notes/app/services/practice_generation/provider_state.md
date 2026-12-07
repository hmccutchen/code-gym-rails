# PracticeGeneration::ProviderState

Captures the effective generation and judging targets and their credential
identities together. Provider defaults instead capture the active legacy
credential. Daily generation, Add and regeneration compare this state when
recording a failure. The common commit guard compares the state under the
user lock and verifies that the result's actual bindings agree. An
unrelated model or key change leaves this operation's state intact.

A failure from Provider defaults can use the legacy credential check only
while the account still uses Provider defaults. Switching to explicit
preferences supersedes the old operation even when the saved key is the same.
