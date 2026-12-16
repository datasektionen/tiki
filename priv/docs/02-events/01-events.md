%{
title: "Events",
description: "How to create and configure events"
}

---

# Events

An event is the top-level entity in Tiki. Everything else (ticket batches, releases, orders) belongs to an event.

## Creating an event

Events are created from the team dashboard, or by [duplicating or importing](/events/import-and-duplicate) an existing setup. Required fields:

- **Name** (English and Swedish): shown to attendees on the public page
- **Description** (English and Swedish)
- **Start time**: all times are in the Europe/Stockholm timezone

Optional fields:

- **End time**: if set, must be after start time
- **Location**
- **Cover image**: the edit form shows the current image; use **Remove image** and save to clear it
- **Max order size**: caps how many tickets a single order can contain; useful for preventing one person from buying for a large group. Leave blank for unlimited
- **Hidden**: on by default; hides the event from the public listing, though the event remains accessible via direct link

## Visibility

New events start **hidden**, so you can set them up before anyone finds them. A hidden event is left out of the public listing but does not affect access — anyone with the link can still view and purchase tickets. Uncheck **Hidden** when the event is ready to be listed, or keep it hidden for invite-only events where you distribute the link yourself.
