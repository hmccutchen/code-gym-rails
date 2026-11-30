# RecallSelection

The selector receives safe questions, earlier answered encounters and
bounded recall history from the session service. A question needs an
encounter with the same concept and bucket. Offers rotate across stable
question IDs, including offers of older versions. Every recorded offer
counts for recency.

For a recency tie, repeated difficulty on the concept and bucket can
prioritize a question. Two or more distinct dates with an incorrect or
uncertain outcome supply that evidence. The oldest encounter in the
scanned window and the stable question identity break remaining ties.
