// Scripted stand-in for the model gateway: it speaks enough of the Messages API for
// Claude Code to run a session, and there is no model behind it.
//
// The prompt carries the script, "SCRIPT:" followed by a JSON list of tool calls:
//   SCRIPT:[{"name": "Bash", "input": {"command": "id"}}]
// The n-th request of a session gets the n-th call; then the answer is the text "DONE".
// Any API key is accepted.
"use strict";
const http = require("http");

const PORT = 3101;

function nextBlock(request) {
  let script = null;
  let answered = 0;
  for (const message of request.messages ?? []) {
    const blocks = typeof message.content === "string" ? [{ type: "text", text: message.content }] : message.content;
    for (const block of blocks) {
      if (block.type === "tool_result") answered += 1;
      const start = block.text?.indexOf("SCRIPT:") ?? -1;
      if (script === null && message.role === "user" && start >= 0) {
        script = JSON.parse(block.text.slice(start + "SCRIPT:".length));
      }
    }
  }
  // Claude Code also sends requests without tools, for instance to name the session.
  if (script && request.tools?.length && answered < script.length) {
    return { type: "tool_use", id: `toolu_${answered}`, ...script[answered] };
  }
  return { type: "text", text: "DONE" };
}

function reply(request) {
  const block = nextBlock(request);
  const message = {
    id: "msg_scripted", type: "message", role: "assistant", model: request.model,
    content: [block], stop_reason: block.type === "tool_use" ? "tool_use" : "end_turn", stop_sequence: null,
    usage: { input_tokens: 1, output_tokens: 1 },
  };
  if (!request.stream) return { type: "application/json", body: JSON.stringify(message) };

  const [empty, delta] = block.type === "tool_use"
    ? [{ ...block, input: {} }, { type: "input_json_delta", partial_json: JSON.stringify(block.input) }]
    : [{ type: "text", text: "" }, { type: "text_delta", text: block.text }];
  const events = [
    { type: "message_start", message: { ...message, content: [], stop_reason: null } },
    { type: "content_block_start", index: 0, content_block: empty },
    { type: "content_block_delta", index: 0, delta },
    { type: "content_block_stop", index: 0 },
    { type: "message_delta", delta: { stop_reason: message.stop_reason, stop_sequence: null }, usage: { output_tokens: 1 } },
    { type: "message_stop" },
  ];
  return { type: "text/event-stream", body: events.map((e) => `event: ${e.type}\ndata: ${JSON.stringify(e)}\n\n`).join("") };
}

http.createServer((req, res) => {
  const chunks = [];
  req.on("data", (chunk) => chunks.push(chunk));
  req.on("end", () => {
    let answer = { type: "application/json", body: "{}" };
    if (req.method === "POST" && req.url.startsWith("/v1/messages/count_tokens")) {
      answer.body = JSON.stringify({ input_tokens: 1 });
    } else if (req.method === "POST" && req.url.startsWith("/v1/messages")) {
      answer = reply(JSON.parse(Buffer.concat(chunks)));
    }
    res.writeHead(200, { "Content-Type": answer.type });
    res.end(answer.body);
  });
}).listen(PORT, () => console.log(`listening on ${PORT}`));
