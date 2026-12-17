defmodule Tiki.AccountsTest do
  use Tiki.DataCase

  alias Tiki.Accounts

  import Tiki.AccountsFixtures
  alias Tiki.Accounts.{User, UserToken}

  describe "list_users/3" do
    defp named_user(first, last) do
      user_fixture()
      |> Ecto.Changeset.change(first_name: first, last_name: last)
      |> Tiki.Repo.update!()
    end

    defp ids(page), do: Enum.map(page.entries, & &1.id)

    setup do
      admin = admin_user_fixture()
      %{admin: admin, scope: Tiki.Accounts.Scope.for_user(admin)}
    end

    test "site admins see all users, newest first", %{admin: admin, scope: scope} do
      other = user_fixture()

      assert ids(Accounts.list_users(scope)) == [other.id, admin.id]
    end

    test "anyone else sees no users", %{admin: admin} do
      scope = Tiki.Accounts.Scope.for_user(user_fixture())

      assert %{entries: [], total_count: 0} = Accounts.list_users(scope)
      assert Accounts.list_users(scope, %{"q" => admin.email}).entries == []
    end

    test "searches by name and email, best match first", %{scope: scope} do
      anna = named_user("Anna", "Svensson")
      bob = named_user("Bob", "Karlsson")

      assert [first | _] = annas = ids(Accounts.list_users(scope, %{"q" => "Anna Svensson"}))
      assert first == anna.id
      refute bob.id in annas
    end
  end

  describe "get_user_by_email/1" do
    test "does not return the user if the email does not exist" do
      refute Accounts.get_user_by_email("unknown@example.com")
    end

    test "returns the user if the email exists" do
      %{id: id} = user = user_fixture()
      assert %User{id: ^id} = Accounts.get_user_by_email(user.email)
    end
  end

  describe "get_user!/1" do
    test "raises if id is invalid" do
      assert_raise Ecto.NoResultsError, fn ->
        Accounts.get_user!(-1)
      end
    end

    test "returns the user with the given id" do
      %{id: id} = user = user_fixture()
      assert %User{id: ^id} = Accounts.get_user!(user.id)
    end
  end

  describe "register_user/1" do
    test "requires email to be set" do
      {:error, changeset} = Accounts.register_user(%{})

      assert %{email: ["can't be blank"]} = errors_on(changeset)
    end

    test "validates email when given" do
      {:error, changeset} = Accounts.register_user(%{email: "not valid"})

      assert %{
               email: ["must have the @ sign and no spaces"]
             } = errors_on(changeset)
    end

    test "validates maximum values for email for security" do
      too_long = String.duplicate("db", 100)
      {:error, changeset} = Accounts.register_user(%{email: too_long})
      assert "should be at most 160 character(s)" in errors_on(changeset).email
    end

    test "validates email uniqueness" do
      %{email: email} = user_fixture()
      {:error, changeset} = Accounts.register_user(%{email: email})
      assert "has already been taken" in errors_on(changeset).email

      # Now try with the upper cased email too, to check that email case is ignored.
      {:error, changeset} = Accounts.register_user(%{email: String.upcase(email)})
      assert "has already been taken" in errors_on(changeset).email
    end

    test "registers users" do
      email = unique_user_email()
      {:ok, user} = Accounts.register_user(valid_user_attributes(email: email))
      assert user.email == email
      assert is_nil(user.confirmed_at)
    end
  end

  describe "change_user_email/2" do
    test "returns a user changeset" do
      assert %Ecto.Changeset{} = changeset = Accounts.change_user_email(%User{})
      assert changeset.required == [:email]
    end
  end

  describe "upsert_user_email/3" do
    test "gets a user if it exists" do
      user = user_fixture()
      assert Accounts.upsert_user_email(user.email, "New Name") == {:ok, user}
    end

    test "creates a user if it doesn't exist" do
      assert {:ok, user} = Accounts.upsert_user_email("my@email.com", "Ture Teknolog")

      assert user.first_name == "Ture"
      assert user.last_name == "Teknolog"
      assert user.email == "my@email.com"
    end

    test "creates a user with many names" do
      assert {:ok, user} = Accounts.upsert_user_email("my@email.com", "Ture Ture Ture Teknolog")

      assert user.first_name == "Ture"
      assert user.last_name == "Ture Ture Teknolog"
      assert user.email == "my@email.com"
    end

    test "creates a user with one name" do
      assert {:ok, user} = Accounts.upsert_user_email("my@email.com", "Ture")

      assert user.first_name == "Ture"
      assert user.last_name == nil
      assert user.email == "my@email.com"

      user = Accounts.get_user!(user.id)
      assert user.full_name == "Ture"
    end
  end

  describe "upsert_user_with_userinfo/1" do
    @valid_userinfo %{
      "kth_id" => "turetek",
      "email" => "turetek@kth.se",
      "first_name" => "Ture",
      "last_name" => "Teknolog"
    }

    test "gets a user if it exists by kth_id" do
      user = oidc_user_fixture(kth_id: "turetek")

      assert {:ok, found_user} =
               Accounts.upsert_user_with_userinfo(%{
                 "kth_id" => "turetek",
                 "email" => "turetek@kth.se"
               })

      assert found_user.id == user.id
      assert found_user.kth_id == "turetek"
    end

    test "creates a user with valid userinfo" do
      assert {:ok, user} = Accounts.upsert_user_with_userinfo(@valid_userinfo)

      assert user.first_name == "Ture"
      assert user.last_name == "Teknolog"
      assert user.email == "turetek@kth.se"
      assert user.kth_id == "turetek"
      assert user.confirmed_at != nil
    end

    test "detects collision when email exists without kth_id" do
      # User registered via magic link
      user_fixture(email: "collision@kth.se")

      # Later tries to log in via OIDC with same email
      userinfo = %{
        "kth_id" => "collision",
        "email" => "collision@kth.se",
        "first_name" => "Collision",
        "last_name" => "Test"
      }

      assert {:error, %Ecto.Changeset{} = changeset} =
               Accounts.upsert_user_with_userinfo(userinfo)

      assert {"has already been taken", [validation: :unsafe_unique, fields: [:email]]} =
               changeset.errors[:email]

      assert errors_on(changeset).email
      assert changeset.valid? == false
    end

    test "does not create duplicate user on collision" do
      user_fixture(email: "nodupe@kth.se")

      userinfo = %{
        "kth_id" => "nodupe",
        "email" => "nodupe@kth.se"
      }

      Accounts.upsert_user_with_userinfo(userinfo)

      # Should only have one user with this email
      users = Tiki.Repo.all(Tiki.Accounts.User) |> Enum.filter(&(&1.email == "nodupe@kth.se"))
      assert length(users) == 1
    end

    test "allows creating user when email exists but has different kth_id" do
      # This shouldn't happen in practice, but test the edge case
      oidc_user_fixture(kth_id: "user1", email: "shared@kth.se")

      # Different kth_id, different email - should work
      userinfo = %{
        "kth_id" => "user2",
        "email" => "user2@kth.se"
      }

      assert {:ok, user} = Accounts.upsert_user_with_userinfo(userinfo)
      assert user.kth_id == "user2"
    end
  end

  describe "link_user_with_userinfo/2" do
    setup do
      %{user: user_fixture(email: "link@example.com")}
    end

    test "links kth_id to user without kth_id", %{user: user} do
      userinfo = %{
        "kth_id" => "newlink",
        "year_tag" => "D-23"
      }

      assert {:ok, updated_user} = Accounts.link_user_with_userinfo(user, userinfo)
      assert updated_user.kth_id == "newlink"
      assert updated_user.year_tag == "D-23"
      assert updated_user.email == "link@example.com"
    end

    test "works with optional year_tag", %{user: user} do
      userinfo = %{"kth_id" => "noyear"}

      assert {:ok, updated_user} = Accounts.link_user_with_userinfo(user, userinfo)
      assert updated_user.kth_id == "noyear"
      assert updated_user.year_tag == nil
    end

    test "fails if kth_id already taken by another user", %{user: user} do
      _other_user = oidc_user_fixture(kth_id: "taken")

      userinfo = %{"kth_id" => "taken"}

      assert {:error, error} = Accounts.link_user_with_userinfo(user, userinfo)
      assert is_binary(error)
      assert error =~ "A user with this KTH-id already exists"
    end

    test "is idempotent when kth_id already belongs to user", %{user: user} do
      # First link
      {:ok, user} = Accounts.link_user_with_userinfo(user, %{"kth_id" => "mine"})

      # Link again
      assert {:ok, updated_user} = Accounts.link_user_with_userinfo(user, %{"kth_id" => "mine"})
      assert updated_user.id == user.id
      assert updated_user.kth_id == "mine"
      assert user == updated_user
    end

    test "can update year_tag on subsequent link", %{user: user} do
      {:ok, user} = Accounts.link_user_with_userinfo(user, %{"kth_id" => "update"})

      # Link again with new year_tag
      assert {:ok, updated_user} =
               Accounts.link_user_with_userinfo(user, %{
                 "kth_id" => "update",
                 "year_tag" => "D-24"
               })

      assert updated_user.id == user.id
      assert updated_user.year_tag == "D-24"
    end
  end

  describe "deliver_user_update_email_instructions/3" do
    setup do
      %{user: user_fixture()}
    end

    test "sends token through notification", %{user: user} do
      token =
        Oban.Testing.with_testing_mode(:inline, fn ->
          extract_user_token(fn url ->
            Accounts.deliver_user_update_email_instructions(user, "current@example.com", url)
          end)
        end)

      {:ok, token} = Base.url_decode64(token, padding: false)
      assert user_token = Repo.get_by(UserToken, token: :crypto.hash(:sha256, token))
      assert user_token.user_id == user.id
      assert user_token.sent_to == user.email
      assert user_token.context == "change:current@example.com"
    end
  end

  describe "update_user_email/2" do
    setup do
      user = unconfirmed_user_fixture()
      email = unique_user_email()

      token =
        Oban.Testing.with_testing_mode(:inline, fn ->
          extract_user_token(fn url ->
            Accounts.deliver_user_update_email_instructions(
              %{user | email: email},
              user.email,
              url
            )
          end)
        end)

      %{user: user, token: token, email: email}
    end

    test "updates the email with a valid token", %{user: user, token: token, email: email} do
      assert Accounts.update_user_email(user, token) == :ok
      changed_user = Repo.get!(User, user.id)
      assert changed_user.email != user.email
      assert changed_user.email == email

      refute Repo.get_by(UserToken, user_id: user.id)
    end

    test "does not update email with invalid token", %{user: user} do
      assert Accounts.update_user_email(user, "oops") == :error
      assert Repo.get!(User, user.id).email == user.email
      assert Repo.get_by(UserToken, user_id: user.id)
    end

    test "returns the update error when the new email is taken", %{
      user: user,
      token: token,
      email: email
    } do
      user_fixture(email: email)

      assert {:error, changeset} = Accounts.update_user_email(user, token)
      assert %{email: ["has already been taken"]} = errors_on(changeset)
      assert Repo.get!(User, user.id).email == user.email
      assert Repo.get_by(UserToken, user_id: user.id)
    end

    test "does not update email if user email changed", %{user: user, token: token} do
      assert Accounts.update_user_email(%{user | email: "current@example.com"}, token) == :error
      assert Repo.get!(User, user.id).email == user.email
      assert Repo.get_by(UserToken, user_id: user.id)
    end

    test "does not update email if token expired", %{user: user, token: token} do
      {1, nil} = Repo.update_all(UserToken, set: [inserted_at: ~N[2020-01-01 00:00:00]])
      assert Accounts.update_user_email(user, token) == :error
      assert Repo.get!(User, user.id).email == user.email
      assert Repo.get_by(UserToken, user_id: user.id)
    end
  end

  describe "generate_user_session_token/1" do
    setup do
      %{user: user_fixture()}
    end

    test "generates a token", %{user: user} do
      token = Accounts.generate_user_session_token(user)
      assert user_token = Repo.get_by(UserToken, token: token)
      assert user_token.context == "session"

      # Creating the same token for another user should fail
      assert_raise Ecto.ConstraintError, fn ->
        Repo.insert!(%UserToken{
          token: user_token.token,
          user_id: user_fixture().id,
          context: "session"
        })
      end
    end
  end

  describe "get_user_by_session_token/1" do
    setup do
      user = user_fixture()
      token = Accounts.generate_user_session_token(user)
      %{user: user, token: token}
    end

    test "returns user by token", %{user: user, token: token} do
      assert session_user = Accounts.get_user_by_session_token(token)
      assert session_user.id == user.id
    end

    test "does not return user for invalid token" do
      refute Accounts.get_user_by_session_token("oops")
    end

    test "does not return user for expired token", %{token: token} do
      {1, nil} = Repo.update_all(UserToken, set: [inserted_at: ~N[2020-01-01 00:00:00]])
      refute Accounts.get_user_by_session_token(token)
    end
  end

  describe "admin user functions" do
    setup do
      %{target: user_fixture(), admin: admin_user_fixture(), auditor: auditor_fixture()}
    end

    defp auditor_fixture, do: user_fixture() |> grant_permission("audit")

    test "site admins update and delete users", %{target: target, admin: admin} do
      scope = Tiki.Accounts.Scope.for_user(admin)

      assert {:ok, %User{first_name: "New"}} =
               Accounts.admin_update_user(scope, target, %{first_name: "New"})

      assert {:ok, _} = Accounts.delete_user(scope, target)
      refute Repo.get(User, target.id)
    end

    test "auditors can't update or delete users", %{target: target, auditor: auditor} do
      scope = Tiki.Accounts.Scope.for_user(auditor)

      assert {:error, :unauthorized} =
               Accounts.admin_update_user(scope, target, %{first_name: "New"})

      assert {:error, :unauthorized} = Accounts.delete_user(scope, target)
      assert Repo.get(User, target.id).first_name == target.first_name
    end
  end

  describe "delete_user_session_token/1" do
    test "deletes the token" do
      user = user_fixture()
      token = Accounts.generate_user_session_token(user)
      assert Accounts.delete_user_session_token(token) == :ok
      refute Accounts.get_user_by_session_token(token)
    end
  end

  describe "deliver_user_confirmation_instructions/2" do
    setup do
      %{user: unconfirmed_user_fixture()}
    end

    test "sends token through notification", %{user: user} do
      token =
        Oban.Testing.with_testing_mode(:inline, fn ->
          extract_user_token(fn url ->
            Accounts.deliver_user_confirmation_instructions(user, url)
          end)
        end)

      {:ok, token} = Base.url_decode64(token, padding: false)
      assert user_token = Repo.get_by(UserToken, token: :crypto.hash(:sha256, token))
      assert user_token.user_id == user.id
      assert user_token.sent_to == user.email
      assert user_token.context == "confirm"
    end
  end
end
