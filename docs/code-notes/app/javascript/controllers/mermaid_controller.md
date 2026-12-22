# app/javascript/controllers/mermaid_controller.js

## What it owns

Every structure diagram on the page: one dynamic import of mermaid from the
CDN, then one render per diagram container.

## One mount, many diagrams

The controller mounts once on `<body>` and scans for containers. The partial it
replaced emitted one module script per page behind a render-time flag, because
a partial rendered three times would otherwise have shipped the module three
times. Mounting on the body removes the need for that flag: one controller
covers however many diagrams the page holds.

## securityLevel stays strict

Diagram source is model-generated, so it is untrusted input rendered into the
page. Strict is what keeps mermaid from emitting script or following links out
of the diagram.

## data-owns-details decides what a failure removes

A diagram the partial wrapped in its own `<details>` takes that disclosure with
it when it fails, so no empty "Structure diagram" summary is left behind.
Architecture's diagram sits inside a disclosure its caller owns, so only the
diagram is removed.

## A failed import removes every pending diagram

If the CDN cannot be reached there is no renderer for any of them, so each
container is removed rather than left showing raw diagram source.

## The import is pinned exactly

`config/importmap.rb` pins `mermaid` to an exact jsDelivr URL, not `@11`, so a
Mermaid release cannot change behavior without a deliberate bump, and the
controller imports the bare name. The pin is what lets `bin/importmap audit`
see the package. `preload: false` keeps it off every page's `modulepreload`
links, so it loads only on a page with a diagram. The content security policy
lists the package's jsDelivr directory explicitly, so a version bump edits both
the pin and the policy's list; `spec/requests/content_security_policy_spec.rb`
fails if they disagree. The import still carries no Subresource Integrity hash.

## Appended exercises

The answer form emits `code-gym:sections-added` after inserting a new card.
The body's controller scans pending containers again, including when the page
initially had no diagrams. A render already in progress drains newly appended
containers before finishing. Containers marked `data-mermaid-done` are never
rendered again, preserving existing SVG and answer inputs. The same strict
initialization and failure cleanup apply to appended diagrams.

## Measuring off the page's height

Mermaid draws each diagram in a temporary node so it can measure the text, then
returns the SVG and removes the node. Called without a container, it appends
that node to the end of `<body>`, where it adds about 158px to the page at phone
width until it goes. Someone scrolled to the very bottom of Today while a
diagram first rendered saw the page jump back by that much. The controller now
passes Mermaid one reusable container, `.mermaid-measure`, appended to its
own element, which is `<body>`. The layout's stylesheet fixes it to the viewport and hides it with
`visibility: hidden`, so its contents never add to the page's scroll height.
It stays laid out, which Mermaid needs to measure text: `display: none` or a
closed `<details>` would break the measurement. It sits in the body, so it
inherits the same font settings as the old node, and the rendered SVG comes
out the same size. Mermaid empties the container at the start of each render
and removes its node once the diagram has drawn, so the box is empty after
every successful render. If Mermaid fails while drawing, whatever it left stays
in the hidden box until the next render empties it. `disconnect()` removes it.
`spec/system/mermaid_diagram_spec.rb` checks that the page never grows past its
final height while a diagram renders at phone width, that the diagram is still
measured there at full width, that one box is reused across renders and left
empty, and that the box is removed when the controller disconnects.
