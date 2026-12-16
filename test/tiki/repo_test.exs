defmodule Tiki.RepoTest do
  use Tiki.DataCase, async: true

  import Ecto.Query
  import Tiki.AccountsFixtures

  alias Tiki.Accounts.User
  alias Tiki.Repo.Page
  alias Tiki.Repo

  # 5 users, ordered by email: user0 .. user4
  setup do
    users =
      for i <- 0..4 do
        unconfirmed_user_fixture(%{email: "paginate#{i}-#{System.unique_integer()}@example.com"})
      end

    ids = Enum.map(users, & &1.id)
    query = from u in User, where: u.id in ^ids, order_by: u.email

    %{query: query, ids: Enum.map(Enum.sort_by(users, & &1.email), & &1.id)}
  end

  defp ids(%Page{entries: entries}), do: Enum.map(entries, & &1.id)

  describe "paginate/2" do
    test "returns one page with counts", %{query: query, ids: ids} do
      page = Repo.paginate(query, page: "2", page_size: 2)

      assert ids(page) == Enum.slice(ids, 2, 2)
      assert %Page{page: 2, page_size: 2, total_count: 5, total_pages: 3} = page
    end

    test "a missing or invalid page shows the first, a page past the end the last",
         %{query: query, ids: ids} do
      for page <- [nil, "abc", "2x", "0", "-1"] do
        assert ids(Repo.paginate(query, page: page, page_size: 2)) == Enum.take(ids, 2)
      end

      assert %Page{page: 3} = Repo.paginate(query, page: 99, page_size: 2)

      empty = Repo.paginate(from(u in User, where: false), page: 2)
      assert %Page{entries: [], page: 1, total_count: 0, total_pages: 1} = empty
    end

    test "counts ignore preloads and select", %{query: query} do
      for query <- [preload(query, :memberships), select(query, [u], u.email)] do
        page = Repo.paginate(query, page_size: 2)

        assert page.total_count == 5
        assert length(page.entries) == 2
      end
    end
  end

  describe "like_escape/1" do
    test "escapes LIKE wildcards and the escape character" do
      assert Repo.like_escape("50%_off\\") == "50\\%\\_off\\\\"
    end
  end
end
