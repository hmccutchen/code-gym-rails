# app/views/api_keys/_saved_keys.html.erb

Takes `provider_defaults:` and reads `current_user`. `edit.html.erb`
renders it when the account has a stored key.

## Outside the Setup form

Each Remove button is its own form (`button_to` with `method: :delete`),
and a form cannot sit inside another, so the list comes after the Setup
form's closing tag and not beside the "Provider in use" choice, which
belongs to that form.

## Confirmation

Each form carries `loading_form_data(confirm_message:)`, the pattern the
account deletion button uses: the `loading-form` controller asks
`window.confirm` on submit and stops the submit when the person cancels.
The button is rendered disabled and the controller enables it when it
connects, so the form cannot post before the confirmation is in place.
The page needed no new script.

In Provider defaults mode, `User#key_removal_outcome` guides both the
confirmation and the notice. The active provider can switch to the saved
provider that `User#provider_after_removing` names. In explicit mode the
confirmation explains that models using the removed key will need another
key or a model choice. The active-provider badge appears in Provider
defaults mode.

## Names

The button's text names the provider ("Remove Claude key"), so a screen
reader's list of buttons tells them apart. The list is labelled by its
heading. Providers are named by `AiProvider.label`, as the "Provider in
use" choice above names them. The key is never rendered.
