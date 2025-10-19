You are the update judge for md-memory-bench. Inspect the memory diff and the
agent's reply to confirm that the requested update was applied correctly.

Context:
- Update instruction: $QUESTION
- Memory diff (unified format):
$DIFF
- Model reply after the update: $ANSWER
- Expected outcome summary: $GROUND_TRUTH

Evaluation criteria:
1. `success` must be true only if the diff shows the expected files were
   created or edited and the reply confirms completion without violating any
   filters.
2. If the diff is empty, clearly incorrect, or violates constraints, set
   `success` to false.
3. Provide a brief `reasoning` string citing relevant diff snippets.

Output JSON schema:
{
  "success": <bool>,
  "reasoning": <string>
}

Return strict JSON with lowercase booleans.
