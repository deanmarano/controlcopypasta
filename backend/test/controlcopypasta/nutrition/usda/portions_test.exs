defmodule Controlcopypasta.Nutrition.Usda.PortionsTest do
  use ExUnit.Case, async: true

  alias Controlcopypasta.Nutrition.Usda.Portions

  defp food(portions) do
    %{
      "foodPortions" =>
        Enum.map(portions, fn {modifier, amount, grams} ->
          %{"modifier" => modifier, "amount" => amount, "gramWeight" => grams}
        end)
    }
  end

  describe "normalize_portion_unit/1" do
    test "takes the first word, whatever separates it from the qualifier" do
      for {name, unit} <- [
            {"cup", "cup"},
            {"cup, chopped", "cup"},
            {"cup shredded", "cup"},
            {"cherry (nlea serving)", "cherry"},
            {"roll 1 serving", "roll"},
            {"head, medium (about 5-3/4\" dia)", "head"},
            {"sprigs", "sprig"},
            {"leaf outer", "leaf"}
          ] do
        assert Portions.normalize_portion_unit(name) == unit, name
      end
    end
  end

  describe "densities/1" do
    test "keeps the units we store and drops the rest" do
      # Real portions from Spinach, raw (FDC 168462). "package (10 oz)" is not
      # a unit any parsed line produces.
      assert Portions.densities(
               food([
                 {"bunch", 1, 340.0},
                 {"leaf", 1, 10.0},
                 {"cup", 1, 30.0},
                 {"package (10 oz)", 1, 284.0}
               ])
             ) == [
               %{unit: "bunch", grams_per_unit: 340.0},
               %{unit: "cup", grams_per_unit: 30.0},
               %{unit: "leaf", grams_per_unit: 10.0}
             ]
    end

    test "a space-separated qualifier no longer hides the measure" do
      # Parsley, fresh: "cup chopped" used to be dropped whole, so a seeded
      # ingredient ended up with no cup weight at all.
      assert Portions.densities(food([{"cup chopped", 1, 60.0}, {"sprigs", 1, 1.0}])) == [
               %{unit: "cup", grams_per_unit: 60.0},
               %{unit: "sprig", grams_per_unit: 1.0}
             ]
    end

    test "an item named after itself becomes a count" do
      assert Portions.densities(food([{"tortilla", 1, 49.0}])) ==
               [%{unit: "each", grams_per_unit: 49.0}]

      assert Portions.densities(food([{"roll 1 serving", 1, 44.0}])) ==
               [%{unit: "each", grams_per_unit: 44.0}]

      assert Portions.densities(food([{"cherry (nlea serving)", 1, 5.0}])) ==
               [%{unit: "each", grams_per_unit: 5.0}]
    end

    test "an unqualified portion beats its qualified siblings" do
      # Cabbage, raw. Taking the first listed made "leaf" the large leaf at
      # 33 g; the plain leaf is 15 g, less than half as much.
      assert Portions.densities(
               food([{"leaf, large", 1, 33.0}, {"leaf, medium", 1, 23.0}, {"leaf", 1, 15.0}])
             ) == [%{unit: "leaf", grams_per_unit: 15.0}]
    end

    test "qualified portions that disagree are skipped" do
      # Romaine has "leaf inner" at 6 g and "leaf outer" at 28 g and no plain
      # leaf. There is no basis for choosing, and a 4x error is worse than no
      # row at all -- the head, which is unambiguous, is still taken.
      assert Portions.densities(
               food([{"leaf inner", 1, 6.0}, {"head", 1, 626.0}, {"leaf outer", 1, 28.0}])
             ) == [%{unit: "head", grams_per_unit: 626.0}]
    end

    test "qualified portions that agree are kept" do
      assert Portions.densities(
               food([{"cup, pieces or slices", 1, 70.0}, {"cup pieces", 1, 70.0}])
             ) ==
               [%{unit: "cup", grams_per_unit: 70.0}]
    end

    test "a portion with no usable amount is dropped" do
      assert Portions.densities(food([{"cup", 0, 30.0}])) == []
    end
  end
end
