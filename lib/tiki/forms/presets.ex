defmodule Tiki.Forms.Presets do
  @moduledoc """
  Ready-made questions that organizers can add to a form in the builder, based
  on the questions most forms ask.

  A preset is a template: adding it copies its questions into the form as
  ordinary questions, which can then be edited or removed. Nothing links them
  back to the preset. To add a preset, add an entry to `list/0`.
  """
  use Gettext, backend: TikiWeb.Gettext

  @doc """
  All presets, as `%{id, name, questions}`. `questions` are question params as
  the builder posts them.
  """
  def list do
    [
      %{
        id: "dietary_needs",
        name: gettext("Dietary needs"),
        questions: [
          %{
            "type" => "multi_select",
            "name" => "Do you have any food preferences, dietary restrictions or allergies?",
            "name_sv" => "Har du några matpreferenser, någon specialkost eller allergier?",
            "allow_other" => "true",
            "sensitive" => "true",
            "purpose" => "So that we can prepare food that suits you and is safe for you",
            "purpose_sv" => "Så att vi kan laga mat som passar dig och är säker för dig",
            "options" =>
              options([
                {"Prefer meat", "Föredrar kött"},
                {"Vegetarian", "Vegetarisk"},
                {"Vegan", "Vegansk"},
                {"Gluten-free", "Glutenfri"},
                {"Lactose-free", "Laktosfri"}
              ])
          }
        ]
      },
      %{
        id: "chapter",
        name: gettext("Chapter"),
        questions: [
          %{
            "type" => "select",
            "name" => "Which chapter are you part of?",
            "name_sv" => "Vilken sektion tillhör du?",
            "options" =>
              options([
                {"Computer Science (D)", "Datalogi (D)"},
                {"Media Technology (Me)", "Medieteknik (Me)"},
                {"+1 (Computer Science)", "+1 (Datalogi)"},
                {"+1 (Media Technology)", "+1 (Medieteknik)"}
              ])
          }
        ]
      }
    ]
  end

  defp options(labels) do
    labels
    |> Enum.with_index(fn {label, label_sv}, i ->
      {Integer.to_string(i), %{"label" => label, "label_sv" => label_sv}}
    end)
    |> Map.new()
  end
end
