# AI model preferences controller

The authenticated Setup endpoint accepts a signed baseline and a default
model with sparse responsibility overrides, or an explicit reset. The form
sends a separate provider and model in one choice token. The controller
rejects unknown fields and malformed override shapes before calling the
preference writer. It maps the writer's outcome to a Setup redirect and
localized message, without echoing model input, credentials, or the
conflict baseline in the message.
