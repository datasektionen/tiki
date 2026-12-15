defmodule Tiki.EventSpecs.RootTest do
  use ExUnit.Case, async: true

  alias Tiki.EventSpecs.Root

  test "entries/1 walks sections and children with their paths" do
    data = %{
      "event" => %{"name" => "Party"},
      "forms" => %{"b" => %{"questions" => [%{"name" => "Q"}]}, "a" => %{}},
      "batches" => [
        %{"sub_batches" => [%{"ticket_types" => [%{}]}], "releases" => [%{}]}
      ]
    }

    assert Enum.map(Root.entries(data), &{&1.path, &1.parent, &1.schema}) == [
             {"event", nil, Tiki.Events.Event},
             {"forms.a", nil, Tiki.Forms.Form},
             {"forms.b", nil, Tiki.Forms.Form},
             {"forms.b.questions[0]", "forms.b", Tiki.Forms.Question},
             {"batches[0]", nil, Tiki.Tickets.TicketBatch},
             {"batches[0].sub_batches[0]", "batches[0]", Tiki.Tickets.TicketBatch},
             {"batches[0].sub_batches[0].ticket_types[0]", "batches[0].sub_batches[0]",
              Tiki.Tickets.TicketType},
             {"batches[0].releases[0]", "batches[0]", Tiki.Releases.Release}
           ]
  end

  test "decoded nodes carry the same paths as entries/1" do
    data = %{
      "version" => 1,
      "event" => %{"name" => "Party"},
      "forms" => %{"main" => %{"questions" => [%{"name" => "Q"}]}},
      "batches" => [%{"sub_batches" => [%{"ticket_types" => [%{}]}], "releases" => [%{}]}]
    }

    {:ok, decoded} = Root.decode(data)

    node_paths =
      ([decoded.event | Enum.map(decoded.forms, &elem(&1, 1))] ++ decoded.batches)
      |> Enum.flat_map(&node_paths/1)

    assert Enum.sort(node_paths) == Enum.sort(Enum.map(Root.entries(data), & &1.path))
  end

  defp node_paths(node),
    do: [
      node.path
      | Enum.flat_map(node.children, fn {_, nodes} -> Enum.flat_map(nodes, &node_paths/1) end)
    ]
end
