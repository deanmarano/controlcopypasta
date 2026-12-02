defmodule Controlcopypasta.Nutrition.Usda.Portions do
  @moduledoc """
  Turns a FoodData Central record's portions into the density rows we store:
  a stored unit, and the grams one of it weighs.

  FDC writes a portion name as prose -- "cup, chopped", "cup shredded",
  "roll 1 serving", "head, medium (about 5-3/4\" dia)" -- so several of them
  often reduce to the same stored unit, and the ones that do frequently
  disagree. Both decisions, which names count and what to do when they
  conflict, are the difference between a usable weight and a confidently wrong
  one, so they live here with tests rather than inside a migration generator.
  """

  alias Controlcopypasta.Nutrition.Usda.Mapper

  # Units we store count weights under. A portion whose unit is not one of
  # these is skipped: the converter would not look it up anyway, and writing
  # "slice (1 oz)" as a unit would never match a parsed line.
  @useful_portion_units %{
    "cup" => "cup",
    "tbsp" => "tbsp",
    "tsp" => "tsp",
    "slice" => "slice",
    "sprig" => "sprig",
    "bunch" => "bunch",
    "head" => "head",
    # FDC names a whole fennel or garlic by its bulb, and the stored lines
    # count them bare ("1 small fennel bulb"), which parses as a count of one.
    "bulb" => "each",
    "clove" => "each",
    "stalk" => "stalk",
    "leaf" => "leaf",
    "fillet" => "fillet",
    "piece" => "piece",
    "block" => "block",
    # FDC names a single flat or round item after the item itself: "tortilla",
    # "roll 1 serving", "cherry (nlea serving)". The stored lines count these
    # bare -- "4 hamburger buns", "1 maraschino cherry" -- which parses as a
    # count with no unit, and the converter looks that up as "each".
    "tortilla" => "each",
    "roll" => "each",
    "cherry" => "each"
  }

  @doc """
  The density rows a record supports, as `%{unit:, grams_per_unit:}`.
  """
  def densities(food) do
    food
    |> Mapper.portions()
    |> Enum.flat_map(fn %{unit: unit, grams_per_unit: grams} ->
      case Map.fetch(@useful_portion_units, normalize_portion_unit(unit)) do
        {:ok, stored_unit} ->
          [
            %{
              unit: stored_unit,
              grams_per_unit: Float.round(grams, 2),
              qualified: qualified?(unit)
            }
          ]

        :error ->
          []
      end
    end)
    |> Enum.group_by(& &1.unit)
    |> Enum.flat_map(fn {_unit, candidates} -> resolve_duplicates(candidates) end)
    |> Enum.map(&Map.delete(&1, :qualified))
    |> Enum.sort_by(& &1.unit)
  end

  @doc """
  The stored measure a portion name reduces to: its first word, singular.

  FDC separates the measure from its qualifier with a comma, a bracket or
  nothing at all, and splitting on punctuation alone missed every
  space-separated one -- "cup shredded" (romaine), "cup chopped" (parsley) and
  "roll 1 serving" (hamburger bun) were all dropped as unrecognised units.
  """
  def normalize_portion_unit(unit) do
    unit
    |> String.downcase()
    |> String.split(~r/[\s,(]/, parts: 2)
    |> hd()
    |> String.trim()
    |> String.trim_trailing("s")
  end

  # Several portions often normalize to the same stored unit and disagree:
  # romaine has "leaf inner" at 6 g and "leaf outer" at 28 g, walnuts have five
  # cups from 80 g ground to 120 g in pieces.
  #
  # An unqualified portion is the plain measure and wins outright. Otherwise
  # there is no basis for choosing, and the unit is skipped -- taking whichever
  # the API happened to list first is how cabbage's "leaf" became the large
  # leaf, 33 g, rather than the ordinary one at 15 g.
  defp resolve_duplicates(candidates) do
    case Enum.reject(candidates, & &1.qualified) do
      [plain | _] ->
        [plain]

      [] ->
        case Enum.uniq_by(candidates, & &1.grams_per_unit) do
          [only] -> [only]
          _ -> []
        end
    end
  end

  defp qualified?(unit) do
    normalize_portion_unit(unit) != unit |> String.downcase() |> String.trim_trailing("s")
  end
end
