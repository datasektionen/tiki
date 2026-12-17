defmodule Backoff do
  @moduledoc """
  Delays for retrying after repeated failures.
  """

  @doc """
  Exponential backoff: `base` after the first failure, doubling with each
  further failure, at most `max`.

      iex> Enum.map(1..5, &Backoff.exponential(&1, base: 1_000, max: 10_000))
      [1_000, 2_000, 4_000, 8_000, 10_000]
  """
  @spec exponential(pos_integer(), base: pos_integer(), max: pos_integer()) :: pos_integer()
  def exponential(failures, opts) when is_integer(failures) and failures > 0 do
    base = Keyword.fetch!(opts, :base)
    max = Keyword.fetch!(opts, :max)

    # Capping the exponent keeps a long run of failures from building a huge integer.
    min(base * 2 ** min(failures - 1, 32), max)
  end
end
