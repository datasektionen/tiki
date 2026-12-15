defmodule Tiki.FormsPresetsTest do
  use ExUnit.Case, async: true

  alias Tiki.Forms.{Presets, Question}

  test "every preset question is a valid question" do
    for preset <- Presets.list(), question <- preset.questions do
      changeset = Question.changeset(%Question{}, question)
      assert changeset.valid?, "#{preset.id}: #{inspect(changeset.errors)}"
    end
  end
end
