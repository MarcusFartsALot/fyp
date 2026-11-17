from pathlib import Path
from unittest import TestCase
from unittest.mock import patch

from pydantic import ValidationError

from server.comparison_judge import Assessment, ComparisonRequest, evaluate, parse_assessment


class ComparisonJudgeTest(TestCase):
    def test_both_candidates_are_graded_against_the_same_source(self):
        source = "Back up the file and check that the backup opens."
        request = ComparisonRequest(source=source, bart="Back up the file.", qwen=source)
        partial = Assessment(faithfulness=5, coverage=2, clarity=5, concision=5, reason="Omits verification.")
        complete = Assessment(faithfulness=5, coverage=5, clarity=5, concision=5, reason="Includes verification.")
        with patch("server.comparison_judge.assess", side_effect=[partial, complete]) as assess:
            result = evaluate(request, Path("models"))
        self.assertEqual([call.args[:2] for call in assess.call_args_list], [
            (source, request.bart), (source, request.qwen),
        ])
        self.assertEqual(result["winner"], "Qwen")
        self.assertEqual(result["ratings"]["BART"]["total"], 8.2)
        self.assertEqual(result["ratings"]["Qwen"]["total"], 10.0)
        self.assertIn("coverage", result["explanation"])

    def test_invalid_scores_are_rejected(self):
        with self.assertRaises(ValidationError):
            parse_assessment('{"faithfulness": 6, "coverage": 5, "clarity": 5, "concision": 5, "reason": "Clear"}')
