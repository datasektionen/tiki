defmodule Tiki.AttendeeAnswersTest do
  @moduledoc "Orders.list_attendees/4 and count_answers/4 by the form answers."
  use Tiki.DataCase

  alias Tiki.{Forms, Orders}

  @diet %{
    name: "Food",
    name_sv: "Mat",
    type: :multi_select,
    options: [
      %{label: "Meat", label_sv: "Kött"},
      %{label: "Vegetarian", label_sv: "Vegetarisk"},
      %{label: "Nut-free", label_sv: "Nötfri"}
    ]
  }
  @seating %{
    name: "Sitting",
    name_sv: "Sittning",
    type: :select,
    allow_other: true,
    options: [%{label: "First", label_sv: "Första"}, %{label: "Second", label_sv: "Andra"}]
  }
  @restrictions %{name: "Restrictions", name_sv: "Begränsningar", type: :text}
  @photos %{name: "Photos", name_sv: "Foton", type: :checkbox}

  setup do
    {order, form} =
      Tiki.FormsFixtures.paid_order_fixture([@diet, @seating, @restrictions, @photos], 4)

    event = Tiki.Events.get_event!(order.event_id)

    [diet, seating, restrictions, photos] = form.questions
    opt = fn q, label -> Enum.find(q.options, &(&1.label == label)).id end
    [a, b, c, d] = Enum.map(order.tickets, & &1.id)

    answer = fn ticket_id, diet_values, sitting, text ->
      {:ok, _} =
        Forms.save_response(
          Orders.get_ticket!(ticket_id),
          Tiki.FormsFixtures.response_params(%{
            diet.id => diet_values,
            seating.id => sitting,
            restrictions.id => text,
            # only c ticks it
            photos.id => if(ticket_id == c, do: "true", else: [])
          })
        )
    end

    answer.(a, [opt.(diet, "Meat")], opt.(seating, "First"), "Ej fläsk")

    answer.(
      b,
      [opt.(diet, "Vegetarian"), opt.(diet, "Nut-free")],
      opt.(seating, "First"),
      # Ä too: lower case can't depend on the database's locale
      "EJ FLÄSK "
    )

    answer.(c, [opt.(diet, "Vegetarian")], opt.(seating, "Second"), "Ingen fläsk, tack")
    answer.(d, [opt.(diet, "Meat")], "Standing", "")

    %{
      scope: Tiki.FormsFixtures.manager_scope(event),
      event: event,
      diet: diet,
      seating: seating,
      restrictions: restrictions,
      photos: photos,
      opt: opt,
      tickets: %{a: a, b: b, c: c, d: d}
    }
  end

  # the ticket ids, sorted unless the order is the point
  defp ids(ctx, params), do: ctx |> ordered_ids(params) |> Enum.sort()

  defp ordered_ids(ctx, params),
    do: Orders.list_attendees(ctx.scope, ctx.event, params).entries |> Enum.map(& &1.id)

  # {value, count} in the order listed
  defp counts(ctx, question, params \\ %{}),
    do:
      Orders.count_answers(ctx.scope, ctx.event, question, params)
      |> Enum.map(fn {value, _label, count} -> {value, count} end)

  test "filters by an option, any of several, and across questions", ctx do
    %{diet: diet, seating: seating, opt: opt, tickets: t} = ctx
    veg = opt.(diet, "Vegetarian")
    nut = opt.(diet, "Nut-free")
    first = opt.(seating, "First")

    assert ids(ctx, %{"answer" => %{"#{diet.id}" => nut}}) == [t.b]

    assert ids(ctx, %{"answer" => %{"#{diet.id}" => [veg, nut]}}) ==
             Enum.sort([t.b, t.c])

    both = %{"answer" => %{"#{diet.id}" => veg, "#{seating.id}" => first}}
    assert ids(ctx, both) == [t.b]

    # invalid question ids and empty values are ignored
    all = ids(ctx, %{})
    assert ids(ctx, %{"answer" => %{"nope" => veg}}) == all
    assert ids(ctx, %{"answer" => %{"#{diet.id}" => ""}}) == all
    # a URL like answer[1][x]=y
    assert ids(ctx, %{"answer" => %{"#{diet.id}" => %{"x" => "y"}}}) == all
  end

  test "choice: filters on a free text answer under Other", ctx do
    assert ids(ctx, %{"answer" => %{"#{ctx.seating.id}" => ["standing"]}}) == [
             ctx.tickets.d
           ]
  end

  test "free text: any of several answers, ignoring case and spaces", ctx do
    %{restrictions: r, tickets: t} = ctx

    assert ids(ctx, %{"answer" => %{"#{r.id}" => ["EJ FLÄSK"]}}) == Enum.sort([t.a, t.b])

    either = %{"answer" => %{"#{r.id}" => ["ej fläsk", "Ingen fläsk, tack"]}}
    assert ids(ctx, either) == Enum.sort([t.a, t.b, t.c])
  end

  test "counts the options in the form's order, then Other and free text by count", ctx do
    %{diet: diet, seating: seating, restrictions: r, opt: opt} = ctx

    assert counts(ctx, diet) == [
             {opt.(diet, "Meat"), 2},
             {opt.(diet, "Vegetarian"), 2},
             {opt.(diet, "Nut-free"), 1}
           ]

    assert counts(ctx, seating) == [
             {opt.(seating, "First"), 2},
             {opt.(seating, "Second"), 1},
             {"standing", 1}
           ]

    # free text grouped ignoring case and spaces
    assert counts(ctx, r) == [{"ej fläsk", 2}, {"ingen fläsk, tack", 1}]
  end

  test "counts an archived option only if someone chose it", ctx do
    %{diet: diet, seating: seating, opt: opt} = ctx

    diet = Tiki.FormsFixtures.archive_option!(diet, opt.(diet, "Nut-free"))
    assert {opt.(ctx.diet, "Nut-free"), 1} in counts(ctx, diet)

    # nobody sits third
    seating =
      seating
      |> Ecto.Changeset.change()
      |> Ecto.Changeset.put_embed(:options, [
        %Tiki.Forms.Option{label: "Third", label_sv: "Tredje"} | seating.options
      ])
      |> Repo.update!()

    third = Enum.find(seating.options, &(&1.label == "Third"))
    assert {third.id, 0} in counts(ctx, seating)

    seating = Tiki.FormsFixtures.archive_option!(seating, third.id)
    refute Enum.any?(counts(ctx, seating), &(elem(&1, 0) == third.id))
  end

  test "counts among the attendees matching the other filters, not the question's own", ctx do
    %{diet: diet, seating: seating, opt: opt} = ctx
    first_sitting = %{"answer" => %{"#{seating.id}" => opt.(seating, "First")}}

    # a and b sit first
    assert counts(ctx, diet, first_sitting) == [
             {opt.(diet, "Meat"), 1},
             {opt.(diet, "Vegetarian"), 1},
             {opt.(diet, "Nut-free"), 1}
           ]

    # what ticking another sitting would add
    assert counts(ctx, seating, first_sitting) == counts(ctx, seating)
  end

  describe "sort by answers" do
    test "choices in the order of the options, Other after them", ctx do
      %{a: a, b: b, c: c, d: d} = ctx.tickets
      sorted = ordered_ids(ctx, %{"sort" => "q#{ctx.seating.id}"})

      # First: a and b, Second: c, "Standing": d
      assert Enum.sort(Enum.take(sorted, 2)) == Enum.sort([a, b])
      assert Enum.drop(sorted, 2) == [c, d]

      assert hd(ordered_ids(ctx, %{"sort" => "-q#{ctx.seating.id}"})) == c
    end

    test "free text by the text, ignoring case, no answer last", ctx do
      %{a: a, b: b, c: c, d: d} = ctx.tickets
      sorted = ordered_ids(ctx, %{"sort" => "q#{ctx.restrictions.id}"})

      # "Ej fläsk" twice, "Ingen fläsk, tack", and d left it empty
      assert Enum.sort(Enum.take(sorted, 2)) == Enum.sort([a, b])
      assert Enum.drop(sorted, 2) == [c, d]

      assert ordered_ids(ctx, %{"sort" => "-q#{ctx.restrictions.id}"}) |> List.last() == d
    end

    test "a checkbox unticked first, or ticked first", ctx do
      assert List.last(ordered_ids(ctx, %{"sort" => "q#{ctx.photos.id}"})) == ctx.tickets.c
      assert hd(ordered_ids(ctx, %{"sort" => "-q#{ctx.photos.id}"})) == ctx.tickets.c
    end

    test "a question that doesn't exist sorts newest first", ctx do
      assert ordered_ids(ctx, %{"sort" => "q0"}) == ordered_ids(ctx, %{})
    end
  end
end
