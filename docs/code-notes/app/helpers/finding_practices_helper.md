# app/helpers/finding_practices_helper.rb

## `#finding_aids_line`

Returns the one sentence under a finding's result, or nothing. With no `aids`
on the evidence it returns nothing. A row with no record gets the
`not_recorded` line ("Coding Gym didn't record the help used for this
answer."). A recorded row names the aids the section used with `to_sentence`:
two read "opened the hint and asked the thinking partner", and with three the
last comes after a comma ("..., and asked the thinking partner.").
A recorded row with no help returns nothing, since a reload or an offline
close can lose an aid and a sentence would claim more than the record knows.
The Duck wording carries no number because the stored turns are a lower
bound. `_finding_result.html.erb` draws the line between the level of support
and the quotes.
