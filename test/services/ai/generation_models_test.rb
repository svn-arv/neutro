require "test_helper"

module AI
  class GenerationModelsTest < ActiveSupport::TestCase
    # List's purpose: every dropdown option carries a measured score.
    test "every listed model carries the score that qualified it" do
      AI::GenerationModels.all.each do |model|
        assert model.id.present?, "a model needs the id OpenRouter serves it by"
        assert model.label.present?, "#{model.id} needs a name a reader recognises"
        assert model.measured_on.present?, "#{model.id} has no measurement date"
        assert_operator model.covered, :<=, model.answerable, "#{model.id} covered more than was asked"
        assert_operator model.declined, :<=, model.unanswerable, "#{model.id} declined more than was unanswerable"
      end
    end

    # Unset conversation answers on pin; picker shows pin. Absent from list means disagreement.
    test "the adapter's pin is on the list, so an unset conversation shows what answers it" do
      assert_includes AI::GenerationModels.ids, AI::OpenRouterProvider::GENERATION_MODEL
    end

    test "a model is found by the id a conversation stores" do
      assert_equal AI::OpenRouterProvider::GENERATION_MODEL,
                   AI::GenerationModels.find(AI::OpenRouterProvider::GENERATION_MODEL).id
      assert_nil AI::GenerationModels.find("nobody/nothing")
    end

    # Model refusing what corpus answers breaks product claim; exclusion prevents re-addition.
    test "a model that was measured and rejected is not on the list" do
      assert_not_includes AI::GenerationModels.ids, "openai/gpt-oss-20b:free"
    end

    # free set by hand decides shared pool counting; tying to id prevents misreporting cost.
    test "the free flag agrees with the id OpenRouter serves the model by" do
      AI::GenerationModels.all.each do |model|
        assert_equal model.id.end_with?(":free"), model.free,
                     "#{model.id} is flagged free: #{model.free}, which its id contradicts"
      end
    end

    # Second qualified model lets composer's select change answer.
    test "nemotron 3 super is on the list, measured" do
      model = AI::GenerationModels.find("nvidia/nemotron-3-super-120b-a12b:free")

      assert model, "the second scored model is missing from the list"
      assert_equal [ 19, 19, 7, 7 ], [ model.covered, model.answerable, model.declined, model.unanswerable ]
    end
  end
end
