---
paths:
  - "app/**"
  - "lib/**"
  - "spec/**"
  - "config/**"
  - "script/**"
  - "db/**"
---

# Patterns this codebase has deliberately adopted

Protected-practice generation follows capture/call/commit: immutable inputs
under the user lock, HTTP without locks, then fresh mode/settings/predecessor
validation before persistence. A durable signal is never overridden by an
initiation switch. Shared distinct-host matching belongs to `SharedConcept`;
per-kind guidance belongs to `ExerciseSection` subclasses. See
`docs/decisions/protected-practice-opportunities.md`.

These are settled decisions, not defaults that drifted into place. CLAUDE.md
says what a deviation from one requires.

- **Template method for providers** — `AiService` owns provider orchestration,
  parsing and usage logging, and calls each prompt class for its text.
  `AiService#call(request)` is the template: it
  posts the body with the request's timeout and retry context, raises on a
  failed status, parses the reply and maps a Faraday error the same way for
  every provider. Subclasses implement `request_body`, `read_result`,
  `raise_for_status`, `provider_name` and `build_connection` behind it,
  define the `API_URL` it posts to, keep a private `route_for`, and own the model each purpose routes to
  (`DEFAULT_ROUTE` / `MODEL_FOR_PURPOSE`). A subclass overrides
  `long_running?` only when its retry rule differs, as `OpenaiService` does.
  `AiService#check_key` is a second, smaller template for Setup's key check:
  a subclass gives it `MODELS_URL` and `#auth_headers`, which
  `build_connection` sends too, and overrides `#key_rejected?` only when its
  bad-key answer is not a 401, as `GeminiService` does.
  A subclass's `build_connection` passes its own retry statuses and headers to
  `AiService.retry_options` and `#provider_connection`, which hold the shared
  timeouts and retry rule.
  Adding a provider is adding a subclass and listing it in `AiProvider.all`,
  the closed registry used by dispatch, key detection and user validation.
  Each subclass owns its `provider_key`, `key_pattern` and any environment
  restriction.
- **One class per prompt family** — prompt text moves out of `AiService` one
  family at a time (#431), into a class at `app/prompts/*_prompt.rb`; those
  files are the list of moved families, so no doc repeats it. A prompt class
  is pure: it takes values, never a record, a user or a database read, and
  returns the per-call keywords `AiService.request_for` takes (`system:` and
  `prompt:`, plus `history:` or `response_schema:` when the family has them).
  A family is the prompts about one subject, and one class may hold several
  purposes (the concept reference and its reframe are one family). The class
  holds its family's text and nothing else: settings stay in
  `CallProfiles::BY_PURPOSE`, and the call, the reply checks and the logging
  stay in `AiService`. That text includes a fixed message a page sends into the
  family's prompt, which the page reads from the class
  (`DuckPrompt::EXPLAIN_REQUEST`). A family built in two stages gets one
  method per stage, each returning that stage's string, such as the review's
  day-level system prompt and its per-section prompt. Text
  two or more families share lives in `PromptStandards`, and a section described
  for a prompt comes from `SectionContext.render`; a prompt class reads them
  there and never copies them. A prompt class is in the `paths:` of the area
  rule that states its isolation, so editing it loads that rule.
  `claude_rules_spec` fails on a prompt class that loads no area rule, but
  it cannot tell whether the rule is the right one, so the PR that moves a
  class names it. Each
  moved family's rendered text is pinned by `expect_prompt_snapshot`,
  recorded against the code before the move. `PseudocodePrompt` is the model;
  `GenerationPrompt` predates it, rendering the user prompt from an
  instance; its system prompt is the class method
  `GenerationPrompt.system_prompt`.
  A variant's text follows the same line. A fragment slotted into a family's
  template, such as PR Review's generation guidance, stays on the kind beside
  every other kind's equivalent. A variant that replaces the whole request,
  such as PR Review's judge and grading text, gets a prompt class of its
  own, which the family reaches through `VariantPrompts`, since a model may
  not name a prompt class.
- **One request value per provider call** — every provider call carries one
  `AiService::Request`: the purpose, the per-call values (system, prompt,
  history, response schema) and the settings (token cap, read timeout,
  caching, single attempt, allowed truncation). `CallProfiles::BY_PURPOSE`
  is the one place a purpose's settings live. A call site builds its request
  with `AiService.request_for`, naming only its purpose and its per-call
  values, and hands it to `call_and_log(user, request)`. `Request.build`
  applies the defaults with no profile and takes any setting; tests and
  scripts use it when they need settings outside a profile, and `request_for`
  is its one caller under `app/`. A new setting is a field on `Request` and a
  key in the profiles that use it.
- **Registry for section kinds** — `ExerciseSection` and its subclasses answer
  every per-kind question (which are thirds, which scaffold, what the prompt
  says). Adding a kind is adding a class. Every kind and variant also answers
  `family`, its display-only capability family; a new kind must pick one,
  because the base raises (`docs/decisions/capability-families.md`). Only
  the registry reads a family below the controllers and views, which
  `families_spec.rb` scans for. `DailyKinds` provides per-user kind
  preferences and recorded kinds for historical layouts. Layout queries use
  `ExerciseSection.layout(daily:)`.
- **Pure decision objects** — `DailyPlan` reads history and decides the day's
  shape before any provider call. It passes value inputs to
  `PracticeSchedule::SingleSlot`, `PracticeSchedule::Assignments` and
  `DayHosts` for selection, assignment and concept eligibility.
  `ProblemSetIngest` normalizes provider output and returns a `Result`.
  These collaborators run without a database or persistence side effects.
  The same holds for the historical `CompetencyGate` calculation.
- **Single authority per fact** — `DailyExercise#active_section_keys` for how
  many sections a day has, `ConceptVocabulary` for the concept lists and which
  of them a kind may be asked for, `ConceptBucket` for which vocabulary a
  concept records under. `DailyExercise#adaptation_section_keys` owns the
  active subset through each kind's separate adaptation facet.
  Derive from the authority; never recount.
- **One prompt line per vocabulary group** — a concept group that needs a
  cross-section rule gets one `GenerationPrompt::ConceptGuidance#<group>_guidance`
  method naming the group from its constant and stated once for all sections,
  never repeated into each kind's `.generation_guidance`. The rule is about
  the concept, not about any one kind, so every such group has exactly one of
  these methods and a new group adds another. Don't enumerate the groups here —
  the constants live in `ConceptVocabulary` and each group's guidance method in
  `GenerationPrompt::ConceptGuidance`, and a count kept in this file has
  already gone stale once.
- **Provider calls as callables** — a module that orchestrates provider calls
  takes them as a `Provider` struct of callables, with a `providers:` factory
  that returns a fresh one for each thread (`JudgedGeneration::Provider`,
  `ReviewGrading::Provider`, built by `AiService#judged_generation_provider`
  and `#review_grading_provider`). `ExerciseDraft` takes one
  `ExerciseDraft::Provider` (`AiService#exercise_draft_provider`), since a
  draft makes one call and a retry runs on the thread that asked for it. `AiService` keeps the calls and builds the prompts, or
  takes them from a prompt class;
  the module keeps the orchestration and the policy, and its specs drive it
  with lambdas. Threads start through `CallerZoneThread.start`, which runs
  the work in the caller's time zone and inside `ActiveSupport::Executor`,
  never `Rails.application.executor`, whose development reload lock would
  deadlock the joining parent; `Archspec.rb` holds the thread and `send` bans.
- **Outcomes at the HTTP edge** — domain work an action triggers returns a
  value naming what happened (`ResponseReview::Outcome`, like
  `ProblemSetIngest::Result`), and the action only maps it to a redirect and a
  message, raising on a status it doesn't handle. Behavior specs drive the
  module; the request spec keeps one example per outcome.
- **Claims and lock order** — a timestamp column held as a lease on a paid
  call is declared with `Claimable` (`claim :name, column:, stale_after:`),
  released only with the token `#claim_<name>!` returned, and checked again
  under the row lock before anything is written, since a claim that went
  stale may now belong to another caller. The pseudocode critique claim is a
  key inside a JSON column, so it lives on `DailyResponse`
  (`#claim_pseudocode_critique!`, in the `PseudocodeRounds` concern) and keeps the same token rule under the row
  lock, taking the claim through `DailyExercise#with_response_locked`. The
  generation claim on `User` (`generating_since`) is re-checked that way before a failure is written; the set itself is guarded by its
  date under the user lock in `PracticeGeneration.commit_new`, so a job whose
  stale claim was taken over still lands its set when the day has none.
  When the claimed work has no row to hold a `Claimable` column, because
  the work creates that row, the claim is `AdvisoryLock.hold`, a PostgreSQL
  session advisory lock that ends with the session and so never goes stale
  (`GenerateConceptReferenceJob`). A job or service takes it, since models
  and forms may not use `app/clients` (`Archspec.rb`). It only tries the
  lock and skips the work when another session holds it, never waiting, and
  it is taken before any row lock. A read that decides whether the work is
  still needed runs again under it inside `uncached`, since a job's query
  cache would otherwise answer with the read from before the claim.
  Anything that locks an exercise and its response goes through
  `DailyExercise#with_response_locked`, which share-locks the user row
  first, so an insert under it never waits on the user while holding the
  exercise.
  Mastery review and every manual drill command follow user → exercise
  when needed → response → mastery rows in ascending ID order, with paid
  calls outside locks. Reconciliation stores concrete commands and captured
  clocks, never inverses or raw response replay
  (`docs/decisions/daily-mastery-reconciliation.md`).
- **The server decides; the page shows its answer** — when a page needs a
  rule the server owns, the browser holds no copy of it. The server renders its
  answer onto the page and sends it again in replies. The script applies the
  whole answer from an eligible reply. For Today, `answered_sections` and
  `submit_blocker` come together from initial rendering, a current autosave
  or the read-only readiness check after Add.
- **Page behavior is a Stimulus controller** — a view carries markup and
  `data-action` attributes, never a `<script>` tag or an `on*` handler.
  `config/initializers/content_security_policy.rb` enforces it: a script runs
  only from this origin, from a `cdn.jsdelivr.net` package directory the
  policy lists explicitly, or under the nonce `javascript_importmap_tags`
  puts on its own tags, so an inline tag or handler is dead code. A remote
  module is pinned in `config/importmap.rb`, the CSP names its directory
  outright, and `spec/requests/content_security_policy_spec.rb` fails when
  the two disagree. `spec/conventions/app_views_spec.rb` fails on either
  before CSP has to.
- **One way to send a request** — a page script sends through
  `CodeGymRequest.send`, and a save that must not overlap another goes
  through `CodeGymSaveStatus.queue`, never a hand-built `fetch` or its own
  promise chain (`app_source_spec` fails on a `fetch` outside `request.js`). The server answers every error with `render_json_error`, so
  the browser has one rule for what a failure may show. A queue retries only
  when its caller passes `offline:` and only a save that got no reply; the
  dashboard's answers are the one caller, since its endpoint accepts a repeat.
  The answer form owns the one bounded retry for a transient HTTP failure on
  a local autosave and sends it through the same queue.
- **Domain data stays off provider classes** — lists and tables the domain
  owns live in a module of their own (`ConceptVocabulary`), and `AiService`
  and `GenerationPrompt` read them; `AiService` keeps only what is about
  talking to a provider. List prices are the exception: a rate is a fact
  about one provider's model, as its routes are, so a priced subclass keeps
  `PRICE_PER_MILLION` beside `MODEL_FOR_PURPOSE`
  (`docs/decisions/what-a-usage-row-records.md`). A field list a model validates or checks lives on
  that model (`ConceptReference::GUIDE_FIELDS`, `RecognitionGuide::FIELDS`),
  and `AiService` reads it there. Each language's prompt wording is
  `LanguagePrompts` and the scenario settings are `ScenarioPools`, read by
  `AiService` and `GenerationPrompt`. Each purpose's call settings and the
  timing built from them are `CallProfiles`, which names no provider, so a
  model, view or job reads a worst-case call time there. `AiProvider`, the
  provider registry, is the one model that may name `AiService` or a provider
  class, for a provider's own quota day.
- **Folders by layer** (`docs/decisions/folders-by-layer.md`) — a folder
  under `app/` says which layer its classes are in. `app/services` holds only
  classes that orchestrate side effects (a claim, a write, a provider call
  fanned out, a push). Pure decisions are in `app/models`, prompt classes in
  `app/prompts`, and adapters to the outside (the provider clients, push
  credentials, the Node formatter, environment switches, thread and cache
  helpers) in `app/clients`. Moving a file between them keeps its constant
  name. `Archspec.rb` states which folder may use which, starting from
  archspec's Rails preset, with each rule's reason. A new class goes in the
  folder for what it does, not next to the class that first calls it.
