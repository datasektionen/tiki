defmodule TikiWeb.LiveHelpersTest do
  use ExUnit.Case, async: true

  import TikiWeb.LiveHelpers

  describe "list_url_params/1" do
    test "drops form keys and empty values, and joins lists" do
      assert list_url_params(%{
               "_target" => ["q"],
               "q" => "",
               "page" => nil,
               "ticket_type" => ["", "a", "b"],
               "sort" => "name"
             }) == %{"ticket_type" => "a,b", "sort" => "name"}
    end

    test "keeps the lists in a map, which can have commas, without empty ones" do
      assert list_url_params(%{"answer" => %{"1" => ["", "a, b"], "2" => [""], "3" => "c"}}) ==
               %{"answer" => %{"1" => ["a, b"], "3" => ["c"]}}

      assert list_url_params(%{"answer" => %{"1" => [""]}}) == %{}

      # a URL like answer[1][x]=y
      assert list_url_params(%{"answer" => %{"1" => %{"x" => "y"}}}) == %{}
    end
  end
end
