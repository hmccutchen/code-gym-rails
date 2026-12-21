# Lessons for concepts outside every vocabulary; never sent to a provider, and code blocks skip the plain-language checks.
module LearnLessons
  READING_UNFAMILIAR_CODE = {
    group: "meta_skill",
    guided_kinds: %w[code_review],
    summary: "How to find your way through code you didn't write, in a few quick passes.",
    sections: [
      {
        heading: "Why code reads differently",
        blocks: [
          [ :paragraph, "You read a story from the first page to the last, because its author chose that order. " \
                        "Code runs in the order the computer follows, and that order jumps around: one line calls a " \
                        "method in another file, which calls three more." ],
          [ :paragraph, "Most of the time you aren't reading a finished program either. You're reading a change, a " \
                        "handful of added and removed lines inside a much larger system. Any line in that change can " \
                        "depend on code anywhere in the system, and code anywhere can depend on it." ]
        ]
      },
      {
        heading: "Read in passes",
        blocks: [
          [ :paragraph, "Read in several quick passes, each with one question. A single slow read from top to " \
                        "bottom fills your head with details before you know which ones matter." ],
          [ :steps, [
            [ "Structure", "Which files and classes does the change touch, and what is each one for? Skim the names only." ],
            [ "Sub-structure", "Inside each file, which methods changed, and what does each one return?" ],
            [ "One path", "Pick the path that matters most, usually the main path of the change. Follow which " \
                          "method calls which, and leave what each one does for later." ],
            [ "Callers", "Take one method or value the change affects and find everything that uses it, " \
                         "including code the change never touched." ],
            [ "One careful read", "Read the change from end to end once, slowly. When something looks odd, go " \
                                  "back to the pass that answers it." ]
          ] ],
          [ :paragraph, "Treat everything outside your current question as a black box: assume it does what its " \
                        "name says, and open it only when your question needs what is inside." ]
        ]
      },
      {
        heading: "Where people go wrong",
        blocks: [
          [ :paragraph, "The most common slip is reading only the lines the change shows. A diff, the list of lines " \
                        "a change adds and removes, hides the code around it, and that unchanged code can now behave " \
                        "differently. None of it appears in the diff." ],
          [ :paragraph, "The other slip is giving up and guessing. When the code feels too big, approving it because " \
                        "the names look right is tempting. Pick a smaller question instead, such as who calls this " \
                        "method, and answer that one." ]
        ]
      },
      {
        heading: "Code a machine wrote",
        blocks: [
          [ :paragraph, "An AI tool can write code faster than you can read it, and you still have to read it. A " \
                        "change that passes its tests can be far bigger than the task needed, or ignore how your " \
                        "team does things. Use the same passes, and at the structure pass also ask whether the " \
                        "change is the size the task called for." ]
        ]
      },
      {
        heading: "Worked example",
        blocks: [
          [ :paragraph, "Someone changes how an order adds up its total. Here is the diff:" ],
          [ :code, <<~DIFF.chomp ],
             class Order
               def total
            -    line_items.sum(&:price)
            +    line_items.sum(&:price_cents)
               end
             end
          DIFF
          [ :paragraph, "This mailer is not part of the change:" ],
          [ :code, <<~CALLER.chomp ],
            class ReceiptMailer < ApplicationMailer
              def receipt(order)
                @summary = "You paid $\#{order.total}"
              end
            end
          CALLER
          [ :steps, [
            [ "Structure", "One file changed, the Order model, and one method in it, total." ],
            [ "Sub-structure", "total still returns a sum of the line items. Only the field it sums changed, from " \
                               "price to price_cents." ],
            [ "One path", "total calls line_items, then price_cents on each item. You leave line_items closed and " \
                          "assume it returns this order's items." ],
            [ "Callers", "You search for .total and find ReceiptMailer#receipt. It puts a dollar sign in front of " \
                         "the number, so a $19.99 order that used to read $19.99 now reads $1999." ],
            [ "One careful read", "On the slow read you ask whether anything else shows total as dollars. If you " \
                                  "find one, you go back to the callers pass." ]
          ] ],
          [ :paragraph, "The callers pass found the bug, in a file the diff never showed you." ]
        ]
      }
    ]
  }.freeze

  DESIGNING_FROM_REQUIREMENTS = {
    group: "meta_skill",
    kinds: %w[system_design],
    summary: "How to turn a list of requirements into a design you can explain, one question at a time. Reading it " \
             "is optional, and no exercise checks whether you did.",
    sections: [
      {
        heading: "The mental model",
        blocks: [
          [ :paragraph, "A design is a set of answers to the requirements. Every part you add should exist because a " \
                        "requirement needs it, and you should be able to point at that requirement. A part with no " \
                        "requirement behind it is a guess, and every requirement with no part behind it is a gap." ],
          [ :paragraph, "Work outward from the requirements in a fixed order. Each step answers one question, so you " \
                        "never have to hold the whole design in your head at once." ],
          [ :steps, [
            [ "Sort the requirements", "Split them into three lists: what the system must do, the rules that must " \
                                       "always hold, and the limits, such as how many people, how fast, and by when." ],
            [ "Name the parts", "A part is a piece with one job, such as a database table, a page, or a background " \
                                "job, which is work the app does later, outside the request a person is waiting on." ],
            [ "Give each fact one owner", "For every piece of data, decide which single part is allowed to change " \
                                          "it. When two parts can both change the same fact, they will one day disagree." ],
            [ "Trace one request", "Follow the most common request from the moment a person acts to the moment " \
                                   "they see a result, naming each part it passes through." ],
            [ "Ask what breaks", "Go back through the trace and ask what happens when each step fails, runs twice, " \
                                 "or happens at the same moment as another person's request." ]
          ] ],
          [ :paragraph, "Let the limits decide how big the design gets. A tool for 200 people and a tool for 2 million " \
                        "people answer the same requirements with very different parts." ]
        ]
      },
      {
        heading: "Worked example",
        blocks: [
          [ :paragraph, "A small town library wants members to place holds on books online. Here are the " \
                        "requirements it gives you:" ],
          [ :steps, [
            [ "Members", "About 2,000 members and 30,000 books, with a few hundred holds placed each week." ],
            [ "Holds", "A member can hold at most 5 books at once, and holds on one book are served in the order " \
                       "they were placed." ],
            [ "Pickup", "When a copy comes back, the next member in line gets an email and has 3 days to collect it." ],
            [ "Front desk", "Staff at the desk must see which member a returned copy is set aside for." ]
          ] ],
          [ :paragraph, "Now walk the five steps." ],
          [ :steps, [
            [ "Sort the requirements", "The system must take holds, send an email, and show the desk who a copy is " \
                                       "for. Two rules must always hold: no member has more than 5 holds, and the line " \
                                       "is first come, first served. The limits are small, a few hundred holds a " \
                                       "week, and the one deadline is the 3-day pickup window." ],
            [ "Name the parts", "A holds table, a page where members place a hold, a desk page for staff, and one " \
                                "background job that runs each night. At this size, one app with one database is " \
                                "enough, and nothing in the requirements asks for more." ],
            [ "Give each fact one owner", "The holds table owns the line for each book, so its order comes from the " \
                                          "time each hold was created. The desk page reads that line and never keeps " \
                                          "its own copy, so staff and members always see the same order." ],
            [ "Trace one request", "A copy is scanned back in at the desk. The app finds the oldest waiting hold for " \
                                   "that book, marks it ready with a pickup deadline 3 days away, and sends the " \
                                   "email. The desk page shows the member's name next to the copy." ],
            [ "Ask what breaks", "If the email fails to send, the hold is still marked ready, so the job can try " \
                                 "the email again. If two members place their sixth hold at the same moment on two " \
                                 "devices, both could slip past the limit, so the count and the new hold are saved " \
                                 "together in one step. The nightly job finds holds past their deadline and passes " \
                                 "the copy to the next member in line." ]
          ] ],
          [ :paragraph, "Every part in this design traces back to a line in the requirements, and the one risky " \
                        "moment, two holds at once, has an answer you can explain." ]
        ]
      },
      {
        heading: "Questions to ask yourself",
        blocks: [
          [ :steps, [
            [ "Which requirement needs this part?", "If you can't name one, the part may not belong yet." ],
            [ "Which requirement has no part?", "Read the list once more and tick each line off against your design." ],
            [ "Who owns this fact?", "Name the one part allowed to change it. If you name two, pick one." ],
            [ "What do the numbers allow?", "Check whether the expected load really needs a cache, a queue or a " \
                                            "second server before you add one." ],
            [ "What happens when this step fails or runs twice?", "Decide whether the step can safely run again, " \
                                                                  "and what the person sees meanwhile." ],
            [ "Can you explain the design in two minutes?", "If the explanation needs a long detour, that part " \
                                                            "of the design is probably doing too much." ]
          ] ]
        ]
      },
      {
        heading: "Common mistakes",
        blocks: [
          [ :paragraph, "Starting with tools. Picking a database or a message queue before reading the requirements " \
                        "means the tools shape the design, when the requirements should." ],
          [ :paragraph, "Designing for a scale nobody asked for. Extra servers, caches and queues each add a way to " \
                        "fail. When the requirements say a few hundred people, a plain design that works is the " \
                        "stronger answer." ],
          [ :paragraph, "Letting two parts own the same fact. A count kept in two places drifts apart sooner or " \
                        "later, and then nobody knows which number is right." ],
          [ :paragraph, "Tracing only the happy path. Most of the hard questions sit where a step fails, repeats or " \
                        "overlaps with another request, so a design that never looks there has its gaps hidden." ],
          [ :paragraph, "Quietly dropping a requirement. A rule that feels awkward to support, like a deadline, is " \
                        "easy to leave out. Say what your design does about every line, even when the answer is " \
                        "a simple one." ]
        ]
      },
      {
        heading: "The takeaway",
        blocks: [
          [ :paragraph, "Start from the requirements, give every fact one owner, trace one real request, and then " \
                        "ask what breaks. A design you can defend line by line against the requirements beats a " \
                        "bigger one you can't explain." ]
        ]
      }
    ]
  }.freeze

  DEBUGGING_FROM_SYMPTOMS = {
    group: "meta_skill",
    kinds: %w[debugging],
    summary: "How to work from what you can see go wrong back to a cause you can show, one observation at a time. " \
             "Reading it is optional, and no exercise checks whether you did.",
    sections: [
      {
        heading: "The mental model",
        blocks: [
          [ :paragraph, "A symptom is what someone saw go wrong. A cause is the reason it happened. They are not the " \
                        "same thing, and the work of debugging is the trip from one to the other. Several causes " \
                        "can produce the same symptom, so the symptom alone never tells you which one you have." ],
          [ :paragraph, "Treat each possible cause as a hypothesis, a guess you can test. Then run a loop: list the " \
                        "guesses, pick the observation that separates them, look, and drop the ones the evidence " \
                        "rules out." ],
          [ :steps, [
            [ "Read the symptom closely", "Write down exactly what happened, when it happened, and when it did not. " \
                                          "The cases where things work are evidence too." ],
            [ "List several hypotheses", "Name at least three causes that could produce this symptom, including " \
                                         "one you think is unlikely. Your first idea is only one entry on the list." ],
            [ "Pick the observation that tells them apart", "Choose the log line, query or small experiment that " \
                                                            "would come out differently under different causes. " \
                                                            "A check that every hypothesis would pass teaches you nothing." ],
            [ "Narrow as evidence arrives", "After each observation, cross out what it ruled out and keep what is " \
                                            "left. Stop when one hypothesis explains every fact you have." ],
            [ "Qualify what you are unsure of", "If the evidence still leaves two causes open, say so and name the " \
                                                "check that would settle it. A diagnosis with its limits stated is " \
                                                "more useful than a confident guess." ],
            [ "Fix it, then verify", "Change one thing, run the case that failed, and confirm the symptom is gone. " \
                                     "Then check the cases that already worked still work." ]
          ] ]
        ]
      },
      {
        heading: "Worked example",
        blocks: [
          [ :paragraph, "A support teammate tells you that the weekly sales report, exported as a spreadsheet, is " \
                        "sometimes missing rows. Last week it had 4,980 rows when the dashboard showed 5,000. The " \
                        "week before, it was complete." ],
          [ :paragraph, "Start by reading the symptom closely. The export is sometimes wrong, never empty, and short " \
                        "by a small number. Now list hypotheses." ],
          [ :steps, [
            [ "A filter drops some rows", "The export may skip rows with a missing region or an unusual status." ],
            [ "The export reads before every sale is saved", "Sales that arrive while it runs could be left out." ],
            [ "The export loses rows between its pages", "It reads the sales in batches of 1,000, and a batch " \
                                                         "boundary could skip some." ]
          ] ],
          [ :paragraph, "The next step is to pick an observation that separates them. Comparing the missing rows with " \
                        "the dashboard costs little, and each hypothesis predicts something different. A filter " \
                        "would drop rows that share a trait. Late-saved sales would all be recent. A page problem " \
                        "would drop rows near a multiple of 1,000." ],
          [ :steps, [
            [ "First observation", "You list the 20 missing sales. They have different regions and statuses, so the " \
                                   "filter hypothesis no longer fits." ],
            [ "Second observation", "Their saved times are spread across the whole week, so late-saved sales do " \
                                    "not explain them either." ],
            [ "Third observation", "Their positions in the export fall right at the end of each batch, and each one " \
                                   "shares its exact saved time with a sale that was exported. The page hypothesis " \
                                   "fits." ]
          ] ],
          [ :paragraph, "Here is a cause that explains all of it. The export sorts by saved time, and many sales share " \
                        "the same second. When a sort has ties, the database may return tied rows in a different order " \
                        "on each batch request. A tied row can then fall into the gap between two batches and appear " \
                        "in neither." ],
          [ :paragraph, "Say how sure you are. You have shown that the missing rows sit at batch edges and share a " \
                        "time with exported rows. You have not yet shown that the database reorders them. Write it " \
                        "that way: the likely cause is an unstable sort, and a query that runs the same batch twice " \
                        "and compares the order would confirm it." ],
          [ :paragraph, "For the fix, change one thing: add the sale's unique id as a second sort key, so no two rows " \
                        "tie. Then export the same week again and check the count reads 5,000. Also check that last " \
                        "week's complete export still comes out the same." ]
        ]
      },
      {
        heading: "Questions to ask yourself",
        blocks: [
          [ :steps, [
            [ "What exactly did I see?", "Write the symptom as a fact, with no cause folded into it." ],
            [ "What else could produce this?", "If you have only one idea, keep listing until you have three." ],
            [ "Which observation would come out differently under different causes?", "Prefer the check that splits " \
                                                                                       "the list in half over the one that confirms your favorite." ],
            [ "What does the evidence rule out?", "Cross those causes off in writing so you don't return to them." ],
            [ "What do I still not know?", "Name the gap, and say what would close it." ],
            [ "How will I know it is fixed?", "Decide which case to run again before you change anything." ]
          ] ]
        ]
      },
      {
        heading: "Common mistakes",
        blocks: [
          [ :paragraph, "Jumping to the first cause. The first idea often feels right because it is the one you " \
                        "already had. If you test only that one, you learn whether it is true and nothing about the " \
                        "causes you never listed." ],
          [ :paragraph, "Changing several things at once. If you fix three suspects together and the symptom goes " \
                        "away, you cannot say which one mattered, and the other two may add new problems." ],
          [ :paragraph, "Declaring a fix without verifying it. A change that looks right is not proof. Run the case " \
                        "that failed, and the cases that worked, before you say it is done." ],
          [ :paragraph, "Choosing a check every hypothesis would pass. Reading a log that looks the same under every " \
                        "cause feels like progress and tells you nothing new." ],
          [ :paragraph, "Stating a cause with more certainty than the evidence gives. When two causes are still open, " \
                        "say so. A confident wrong answer sends the next person down the wrong path." ]
        ]
      },
      {
        heading: "The takeaway",
        blocks: [
          [ :paragraph, "Start from the symptom, list more than one cause, and pick the observation that tells them " \
                        "apart. Narrow as the evidence comes in, state what you are still unsure of, and prove the " \
                        "fix by running the case that failed." ]
        ]
      }
    ]
  }.freeze

  LESSONS = {
    "reading_unfamiliar_code" => READING_UNFAMILIAR_CODE,
    "designing_from_requirements" => DESIGNING_FROM_REQUIREMENTS,
    "debugging_from_symptoms" => DEBUGGING_FROM_SYMPTOMS
  }.freeze

  def self.find(key)
    LESSONS[key.to_s]
  end

  def self.for_kind(kind)
    LESSONS.find { |_key, lesson| lesson.fetch(:kinds, []).include?(kind.to_s) }&.first
  end

  def self.for_guided_kind(kind)
    LESSONS.find { |_key, lesson| lesson.fetch(:guided_kinds, []).include?(kind.to_s) }&.first
  end

  def self.section?(key, heading)
    find(key)&.dig(:sections)&.any? { |section| section[:heading] == heading } || false
  end

  def self.section_anchor(heading) = heading.to_s.parameterize

  def self.in_group(group)
    LESSONS.select { |_key, lesson| lesson[:group] == group }.keys
  end

  # A section is one text, so a rule about a run of sentences reads the whole section.
  def self.learn_text
    LESSONS.each_with_object({}) do |(key, lesson), texts|
      texts["#{key}:summary"] = lesson[:summary]
      lesson[:sections].each do |section|
        texts["#{key}:#{section[:heading]}:heading"] = section[:heading]
        texts["#{key}:#{section[:heading]}"] = section_prose(section)
      end
    end
  end

  def self.section_prose(section)
    section[:blocks].filter_map do |type, content|
      case type
      when :paragraph then content
      when :steps then content.map { |label, text| "#{label}. #{text}" }.join(" ")
      end
    end.join(" ")
  end
  private_class_method :section_prose
end
