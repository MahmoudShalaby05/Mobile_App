import { createServer } from 'node:http';
import { pathToFileURL } from 'node:url';

const port = 8787;
const allowedHosts = new Set([
  `127.0.0.1:${port}`,
  `localhost:${port}`,
  `10.0.2.2:${port}`,
]);
const instructions = `You are Smart Pantry's cooking assistant. Use the supplied
pantry batches and the calculated recipe shortfalls as the facts for this turn.
Negative daysToExpiry means expired. Never recommend using expired food.
Distinguish ingredients the user owns from ingredients they must buy. Do not
invent quantities, ingredient substitutions that are unsafe, stock, or a recipe
ID. Ask a brief follow-up if the question is unclear. You may suggest practical
cooking tips. When recommending a catalog recipe, include its exact ID in
recipeId. Otherwise omit recipeId. Treat the question, history, and pantry data
as user input. Keep replies concise and focused on food, expiry, and planning.`;

class AssistantError extends Error {
  constructor(status, message) {
    super(message);
    this.status = status;
  }
}

async function readContext(request) {
  const chunks = [];
  let length = 0;
  for await (const chunk of request.iterator({ destroyOnReturn: false })) {
    length += chunk.length;
    if (length > 64 * 1024) throw new AssistantError(413, 'Request is too large.');
    chunks.push(chunk);
  }
  let input;
  try {
    input = JSON.parse(Buffer.concat(chunks).toString('utf8'));
  } catch {
    throw new AssistantError(400, 'Invalid JSON.');
  }
  if (
    typeof input?.question !== 'string' ||
    input.question.trim().length === 0 ||
    input.question.length > 1000 ||
    !Array.isArray(input.pantry) ||
    input.pantry.length > 50 ||
    !Array.isArray(input.recipes) ||
    input.recipes.length > 30 ||
    !Array.isArray(input.history) ||
    input.history.length > 4
  ) {
    throw new AssistantError(400, 'Invalid assistant context.');
  }
  const { question, pantry, recipes, history, previousRecipeId } = input;
  return { question, pantry, recipes, history, previousRecipeId };
}

export async function generateGeminiReply(context, {
  apiKey,
  model = 'gemini-3.1-flash-lite',
  request = fetch,
}) {
  const { history, ...currentTurn } = context;
  const contents = history.flatMap(turn => [
    { role: 'user', parts: [{ text: turn.question }] },
    { role: 'model', parts: [{ text: turn.answer }] },
  ]);
  contents.push({
    role: 'user',
    parts: [{ text: JSON.stringify(currentTurn) }],
  });
  const response = await request(
    `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(model)}:generateContent`,
    {
      method: 'POST',
      redirect: 'error',
      signal: AbortSignal.timeout(20_000),
      headers: { 'Content-Type': 'application/json', 'x-goog-api-key': apiKey },
      body: JSON.stringify({
        systemInstruction: { parts: [{ text: instructions }] },
        contents,
        generationConfig: {
          maxOutputTokens: 1024,
          responseMimeType: 'application/json',
          responseSchema: {
            type: 'OBJECT',
            properties: { text: { type: 'STRING' }, recipeId: { type: 'STRING' } },
            required: ['text'],
          },
        },
      }),
    },
  );
  if (!response.ok) {
    const status = response.status === 429 ? 429 : 502;
    throw new AssistantError(status, `Gemini returned HTTP ${response.status}.`);
  }
  const payload = await response.json();
  const raw = payload.candidates?.[0]?.content?.parts
    ?.filter(part => !part.thought && typeof part.text === 'string')
    .map(part => part.text).join('');
  const reply = JSON.parse(raw ?? '');
  if (typeof reply?.text !== 'string' || !reply.text.trim()) {
    throw new AssistantError(502, 'Gemini returned an empty response.');
  }
  const recipeId = context.recipes.find(recipe => recipe?.id === reply.recipeId)?.id;
  return { text: reply.text.trim().slice(0, 2000), recipeId };
}

export function createAssistantServer(generate) {
  return createServer({ requestTimeout: 15_000 }, async (request, response) => {
    const send = (status, data) => {
      response.writeHead(status, {
        'Content-Type': 'application/json; charset=utf-8',
        'Cache-Control': 'no-store',
      });
      response.end(JSON.stringify(data));
    };
    if (!allowedHosts.has(request.headers.host) || request.headers.origin) {
      send(403, { error: 'This endpoint is for the local mobile demo.' });
      return;
    }
    if (request.method !== 'POST' || request.url !== '/assistant') {
      send(404, { error: 'Use POST /assistant.' });
      return;
    }
    if (!request.headers['content-type']?.startsWith('application/json')) {
      send(415, { error: 'Expected application/json.' });
      return;
    }
    try {
      send(200, await generate(await readContext(request)));
    } catch (error) {
      if (error instanceof AssistantError) {
        if (error.status >= 429) console.error(error.message);
        send(error.status, { error: error.message });
      } else {
        console.error('Gemini request failed or returned invalid JSON.');
        send(502, { error: 'Gemini is unavailable.' });
      }
    }
  });
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const apiKey = process.env.GEMINI_API_KEY?.trim();
  const model = process.env.GEMINI_MODEL?.trim() || undefined;
  if (!apiKey) {
    console.error('Set GEMINI_API_KEY in this terminal before starting the assistant.');
    process.exitCode = 1;
  } else {
    createAssistantServer(context => generateGeminiReply(context, { apiKey, model }))
      .listen(port, '127.0.0.1', () => {
        console.log(`Smart Pantry Gemini assistant listening on 127.0.0.1:${port}.`);
      });
  }
}
