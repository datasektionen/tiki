%{
title: "Duplicating and Importing Events",
description: "Copy an event's setup, or create one from an event spec file"
}

---

# Duplicating and Importing Events

Setting up a large event by hand takes a long time. A reception party with 12 groups, each with its own batch, two ticket types and a promo code, needs dozens of forms filled in. It's often repeated every year too. Tiki has three shortcuts for this:

- **Duplicate**: copy an existing event's setup to a new event, optionally moved to a new date.
- **Export spec**: download an event's setup as a JSON file, an _event spec_.
- **Import event**: create a new event from an event spec. The spec can be exported from another event, or written by hand, by a script or by an LLM.

Duplicating and importing create a **new** event in your current team. They never change an existing event. 

## What is copied

An event spec contains the event's **setup**:

- Event details: names, descriptions, times, location, max order size etc.
- [Forms](/events/forms) and their questions, including which form is the default form
- [Ticket batches](/events/ticket-batches-and-types), with sub-batches and ticket types
- [Promo codes](/events/ticket-batches-and-types#promo-codes) and the ticket types they unlock
- [Releases](/releases/releases), with their times and windows

It does **not** contain:

- Orders, tickets, attendees, form answers or check-ins
- Release signups and draw results
- Archived form questions and options

**The new event is always created hidden**, even if the source event was public. Check it, then publish it when you're ready.

## Duplicating an event

1. Open the event and click the **…** menu next to **Edit event**.
2. Choose **Duplicate**.
3. Optionally, set a **new start date**. Every time in the event moves by the same number of days, keeping the time of day (see [Moving to a new date](#moving-to-a-new-date)).
4. Click **Preview** and check the result.
5. Click **Create event**. You are taken to the new, hidden event.

To change more than the date before creating the event, open **Advanced: edit the spec** and edit the JSON directly.

## Exporting a spec

From the event's **…** menu, choose **Export spec** to download the event's setup as a `json` file. Use this to keep a copy of an event's setup, to edit it in a text editor, or to give it to an LLM as an example.

The export includes the event's promo codes. Anyone with the file can use them to unlock restricted ticket types, so share it with care.

## Importing a spec

Choose **Import event** in the sidebar, or from the **…** menu on the event list.

1. Paste the spec into the text field, or upload a `.json` file.
2. Optionally, set a **new start date**.
3. Click **Preview**.
4. Check the preview and click **Create event**.

### The preview

The preview shows what will be created before anything is saved: the event, the ticket tree with prices, forms and promo codes. Click a batch, ticket type, release, form or promo code to see all its fields.

To build the preview, Tiki runs the whole import and then undoes it. All the normal checks run, such as required fields, valid prices and overlapping releases. If a spec has errors, the preview lists each one along with where it is in the spec and nothing is created.

**Create event** creates exactly what the preview showed, including any generated promo codes.

## Moving to a new date

When you set a new start date, Tiki works out how many days lie between the spec's event start and the new date. Every time in the spec then moves by that many days. This includes the event's start and end, ticket type release, expire, start and end times, and release opening times. If you want more granular control, feel free to edit the JSON spec by hand, script, or LLM.

The time of day stays the same in Stockholm time, even across a daylight saving change. A ticket release at 12:00 in August is still at 12:00 when it's moved to November.

## Times in a spec

Times are written as ISO 8601 timestamps with a UTC offset, e.g. `2026-08-28T18:00:00+02:00` (summer) or `2026-11-20T18:00:00+01:00` (winter). A time without an offset is read as Stockholm time. It's easy to change the date in a timestamp and forget to change the offset. If a timestamp's offset doesn't match Stockholm time on that date, the preview shows a warning.

## Writing a spec

A spec is a JSON file, with a JSON schema specification available at [https://tiki.datasektionen.se/api/schemas/event-spec.json](`/api/schemas/event-spec.json`). The schema describes every field and which ones are required. A spec looks something like:

```json
{
  "version": 1,
  "event": { "name": "Reception party", "default_form": "default", "...": "..." },
  "forms": { "default": { "name": "Default", "questions": [] } },
  "promo_codes": { "group-1": { "name": "Group 1" } },
  "batches": [
    {
      "name": "Groups",
      "max_size": 144,
      "sub_batches": [
        {
          "name": "Group 1",
          "max_size": 12,
          "ticket_types": [
            { "name": "Ticket (alcohol)", "price": 150, "restricted": true, "promo_codes": ["group-1"] }
          ]
        }
      ],
      "releases": []
    }
  ]
}
```

The easiest way to start is to export a similar event and edit it.

### Using an LLM

Specs are plain JSON with a published schema, so you can ask an LLM to write one and it will do a great job. Give it the JSON Schema and, ideally, an exported spec from a similar event, then describe what you want. For example:

> Using the JSON Schema at https://tiki.datasektionen.se/api/schemas/event-spec.json and this example spec, write a Tiki event spec for the reception party on 2027-08-27 at 18:00 in Nymble. It has 12 groups with 12 tickets each. Each group has a ticket with alcohol (150 kr) and one without (130 kr), both restricted and unlocked by the group's own promo code. Leave out the promo codes' `code` so Tiki generates them.

Paste the result into Import event and check the preview carefully before creating the event.
