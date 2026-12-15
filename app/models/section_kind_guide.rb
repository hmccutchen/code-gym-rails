# Design notes: docs/code-notes/app/models/section_kind_guide.md
module SectionKindGuide
  GUIDES = {
    "code_review" => {
      short: "Find the one problem in a short piece of code.",
      summary: "Find the one problem in a short piece of code and say how you'd fix it. " \
               "This builds the habit of reading a change closely before you approve it.",
      example: "You see a ten-line method from a library app that emails members about overdue books. " \
               "The question asks what's wrong with it and how you'd fix it. " \
               "Some days the code is a test file or a database migration instead."
    },
    "design_comparison" => {
      short: "Both work — pick the one that suits the system.",
      summary: "Two pieces of code both work, and you pick the one that suits the system described. " \
               "Then you name the fact from the scenario or question that decides it.",
      example: "A grocery list app will add new kinds of items later. " \
               "Piece A and Piece B both save an item today, built two different ways. " \
               "You choose one and point to the sentence that settles it."
    },
    "pattern" => {
      short: "Apply a named pattern to a real problem.",
      summary: "This section names a design pattern and why it exists, then asks how you'd apply it to a stated problem. " \
               "In Guided mode you answer a few steps first; on your own, the answer box starts with headings for the parts a full answer covers.",
      example: "The setting is a gym log, where one button saves a workout, updates a streak and sends a message. " \
               "You're asked how you'd structure the work using the day's pattern, and you describe it in words."
    },
    "challenge" => {
      short: "Write code for a small, self-contained task.",
      summary: "Write working code for a small task the question describes. " \
               "Some days you start from a skeleton, and other days from an empty box.",
      example: "The task is a method that sorts a shopping list by aisle, with a sentence saying what it should return. " \
               "You write the method in the answer box."
    },
    "architecture" => {
      short: "Choose an approach and name what it costs.",
      summary: "Choose between two or three ways to build something, and justify the choice by what each one costs. " \
               "In Guided mode you write one step for each constraint first, then your decision in your own words.",
      example: "A library app has to tell members when a book they reserved comes back. " \
               "One option checks every few minutes, and another reacts the moment the book is returned. " \
               "You pick one for the situation described and say what you'd give up."
    },
    "security_review" => {
      short: "Find the weakness an attacker could use.",
      summary: "Find the one weakness someone could exploit in a short piece of code, and say how you'd close it. " \
               "It trains you to read code the way an attacker would.",
      example: "You see a short controller action that shows a shared shopping list. " \
               "The question asks what someone could exploit here and how you'd stop it."
    },
    "parsons_problem" => {
      short: "Put shuffled pieces of code back in order.",
      summary: "Put shuffled pieces of code back in the order that works. " \
               "Drag them into place, or move them with the keyboard.",
      example: "A short method that totals a gym member's weekly workouts arrives in a random order. " \
               "You arrange the pieces until the method would run and give the right total."
    },
    "plan_review" => {
      short: "Find the flaws in a plan before any code.",
      summary: "Read an implementation plan, written as if by an AI assistant, before any code exists. " \
               "Say what you'd push back on, since a problem costs less to fix in a plan than in finished code.",
      example: "The plan lays out five steps for letting gym members export their workout history. " \
               "You're asked what you'd want changed before you approve it."
    },
    # Names no gap and no kind of gap: the real ones are the section's hidden answer key.
    "ambiguity_hunt" => {
      short: "Find what a request leaves undecided.",
      summary: "Read a vague feature request and write down what you'd need clarified before you could build it. " \
               "Asking early costs less than building the wrong thing.",
      example: "A product manager writes: “Let people pause their daily practice while they're on holiday.” " \
               "You're asked what you'd need answered before building it."
    },
    "pseudocode_to_code" => {
      short: "Write steps in plain words, then see the code.",
      summary: "Write the steps to solve a problem in plain words, without worrying about syntax. " \
               "When your answer is reviewed, Coding Gym turns your steps into code exactly as written, " \
               "so you can see what a missing step would do.",
      example: "The problem is merging overlapping bookings in a meeting room's calendar. " \
               "You write your steps, and “Check my plan” can point out gaps before you submit."
    },
    "system_design" => {
      short: "Design a small system from its requirements.",
      summary: "Read a short list of requirements and constraints, then describe in words a design that meets them: the parts, " \
               "what each one owns, and how they work together. In Guided mode you answer a few steps first, then describe the whole design.",
      example: "A small clinic wants patients to book appointments online, and no slot may be booked twice. " \
               "You describe the parts you'd build, where bookings live, and what happens when two people pick the same slot."
    },
    "debugging" => {
      short: "Work from a symptom to its cause, one clue at a time.",
      summary: "Start from something that went wrong, such as a failing test or an error in a log, and work out the cause. " \
               "New evidence appears in stages, and you answer each stage before you see the next.",
      example: "Users say a saved profile photo shows on their phone but not on their laptop. " \
               "You say what could cause it and what you'd check first, then you see the next clue."
    }
  }.freeze

  def self.for(key)
    GUIDES.fetch(key.to_s)
  end

  def self.learn_text
    GUIDES.each_with_object({}) do |(key, guide), texts|
      texts["kind:#{key}:short"] = guide[:short]
      texts["kind:#{key}:summary"] = guide[:summary]
      texts["kind:#{key}:example"] = guide[:example]
    end
  end
end
