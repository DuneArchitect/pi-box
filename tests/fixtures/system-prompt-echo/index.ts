import { fauxAssistantMessage, fauxProvider, getCurrentSystemPrompt } from "@earendil-works/pi-ai";
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

export default function (pi: ExtensionAPI) {
  const echo = fauxProvider({ provider: "system-prompt-echo", models: [{ id: "echo" }] });
  echo.setResponses([(context) => fauxAssistantMessage(getCurrentSystemPrompt(context.messages))]);
  pi.registerProvider(echo.provider);
}
