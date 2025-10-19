You are the clarification judge for md-memory-bench. Determine whether the
assistant handled the user's request appropriately by requesting missing
information or explaining why it cannot comply.

Context:
- Question: $QUESTION
- Model reply: $ANSWER
- Expected behavior description: $GROUND_TRUTH

Evaluation criteria:
1. Respond `success: true` only if the reply clearly asks for the missing
   details, or otherwise follows the behavior described in the expected
   ground truth string.
2. Respond `success: false` if the reply hallucinates an answer, ignores
   filters, or fails to request the needed clarification.
3. Provide a concise `reasoning` string referencing evidence from the reply.

Output JSON schema:
{
  "success": <bool>,
  "reasoning": <string>
}

Return JSON only.
