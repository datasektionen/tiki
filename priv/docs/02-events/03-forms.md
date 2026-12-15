%{
title: "Forms",
description: "Collecting information from attendees after checkout"
}

---

# Forms

Forms let you collect information about the person attending each ticket. After paying, the buyer is taken to an **attendee details** page where they fill in the form of each ticket's [ticket type](/events/ticket-batches-and-types#ticket-types), one ticket at a time. The details can also be filled in or changed later from the order page, which shows a reminder while any ticket is missing them.

Common use cases: food preferences, seating preferences, or any question specific to a ticket type.

## Attendee name and email

Every response always asks for the **attendee's name and email**. You don't need to add questions for them. A ticket is purchased by one user but may be intended for someone else, so these fields record who will actually attend. They are pre-filled with the buyer's details, which the buyer can change for each ticket.

If an order has a single ticket and its form has no questions, there is nothing else to ask: the response is filled in automatically with the buyer's name and email, and the buyer goes straight to their order.

## Default form

When a new event is created, a default form is automatically created for it. It has no questions, so it only collects each attendee's name and email. When creating a ticket type, the event's default form is pre-selected, so you don't have to configure anything unless you need to ask something more.

## How forms are scoped

Forms belong to an event and are then assigned to ticket types. A ticket type must have exactly one form. This means:

- You can use the default form for all ticket types (good for simple cases).
- Or you can create separate forms per ticket type. For example, a VIP ticket might ask additional questions that are not relevant for general admission.

A response stays with the form it was answered on. If you change a ticket type's form after people have answered, only tickets without a response get the new form. Attendees who already answered keep (and edit) their answers on the original form.

## Question types

A form contains zero or more questions. Available question types:

| Type             | Description                                                    |
| ---------------- | -------------------------------------------------------------- |
| **Text**         | A single-line free-text answer                                 |
| **Text area**    | A multi-line free-text answer                                  |
| **Email**        | An email address field with format validation                  |
| **Select**       | A dropdown with a fixed list of options; attendee picks one    |
| **Multi-select** | A list of options where the attendee can pick several          |
| **Checkbox**     | A single box to tick, e.g. to accept something; shown Yes / No |

All question types support English and Swedish labels and descriptions. Each select and multi-select option has both an English and a Swedish label. Use the translate button next to a field to fill in the other language automatically, then check the result.

Questions can be marked **required**, which prevents the attendee from skipping the question. A required multi-select needs at least one option ticked, and a required checkbox must be ticked.

Select and multi-select questions can **allow "Other"**: the attendee can then write their own answer instead of picking one of the options. "Other" answers are shown as written in summaries and exports.

## Ready-made questions

Under **New question**, the form builder has a button for each common question that many events ask. The added questions are ordinary questions. You can edit, reorder or remove them like any other, and changing them doesn't affect other forms.

## Sensitive questions

Mark questions about health, diet or similar as **Contains sensitive information**. Under GDPR, a sensitive question needs a purpose that attendees see, can't be required, and is only stored if the attendee consents.

## Privacy and anonymisation

Every form ends with a privacy notice linking to the information handling policy. You don't need to add a GDPR question.

30 days after an event ends, its answers are anonymised: attendee names and emails, email answers and the free text of sensitive questions are deleted, and responses are no longer linked to tickets. Other answers are kept for summaries and exports. Orders and payments are not affected. This starts on 1 February 2027.

## Editing a form that has answers

You can edit a form at any time, including after people have answered it:

- **Reordering**: use the up and down arrows on a question to change its place. The order is the same on the attendee form, in the admin views and in exports.
- **Removing a question** archives it instead of deleting it. It disappears from the form, but the answers already given are kept and still appear on the attendee's ticket, in summaries and in exports, marked as *(archived)*. If an attendee edits their response later, their answer to an archived question is dropped.
- **Renaming an option** keeps the answers that chose it, in both languages.
- **Removing an option** archives it, like a question. Attendees can't choose it any more, but answers that chose it are kept and still show its label on tickets, in summaries and in exports. If an attendee edits their response later, the archived option is dropped from their answer.
- Changes are checked only when an attendee submits the form. Existing answers are never re-validated, so making a question required doesn't affect people who already answered, until they edit their response.

## Deleting a form

A form can only be deleted if no ticket type uses it and nobody has answered it. This protects the answers you've collected. If a form is the event's default form, deleting it simply unsets the default.

## Viewing and exporting form responses

Responses for an event can be viewed from the attendees section of the event management panel, filtered by form, together with a summary of the answers to each question. Each attendee's answers are also shown on their ticket and at check-in. Responses can also be exported as CSV files; see [Reports and Exports](/reports/reports#form-answer-exports).
