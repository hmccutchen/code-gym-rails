# Scheduled finding evidence

The scheduled finding's acceptance is identified by the practice row and its exact UTC acceptance timestamp in the exercise's committed plan. An assessed, active section must pass the current rubric and the target grader's checks against the frozen answer, artifact and source. The review store acquires the user and response locks before locking the finding. The ordinary grade, mastery changes and the effect on the finding share one transaction.

Before an answer is submitted, the Today card needs only the selection reason. Its reader matches the committed acceptance to the learner's finding and verifies the source and delivered artifact. Changing the queue after delivery preserves that historical reason. The card receives a yes/no answer and renders fixed text.

An addressed finding at normal demand resolves the matching scheduled acceptance, including when the question used wording support or an unrelated miss lowered the ordinary grade. A simplified, eased success leaves the finding scheduled and supplies a normal retry, and so does a guided one (adjustment `guided`). Normal and reduced demand come from `SectionDemand`. A miss, abstention, or unknown or contradictory adjustment supplies no closure. The current provider cannot supply a valid acceptance effect itself. A cancelled or replaced acceptance keeps its state regardless of an in-flight grade.

Progress reads up to three recent reviewed attempts with a recorded positive effect. The presentation verifies the committed review effect and target result against the original finding, artifact and submitted answer. A later deferral or acceptance preserves the earlier dated result. Only the current acceptance can owe another normal retry. No read writes a finding, changes mastery or adds a new grade. Absence of an easing stamp alone does not establish that the learner worked independently.

Progress and each submitted History page share one owner-scoped lookup of the practices referenced by the displayed responses. Their source responses and exercises preload together. Recording a review still obtains the current practice under its row lock.

## Aids on the evidence

`.for` adds the `aids` of the reviewed section (`SectionAids::Section`) to the
evidence it returns, only after `assessed` has settled the outcome and the
effect. `assessed`, `effect` and `record!` never see them, so the review
transaction can't read help used, and the same work gives the same effect with
or without aids (D1). `Evidence` defaults `aids` to nil for the other callers.
