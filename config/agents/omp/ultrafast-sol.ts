import type { ExtensionAPI } from "@oh-my-pi/pi-coding-agent";

export default function (pi: ExtensionAPI) {
  pi.registerShortcut("alt+u", {
    description: "Enable Ultrafast for GPT-6.2 Sol",
    async handler(ctx) {
      const model = ctx.models.current();
      if (model?.provider !== "openai-codex" || model.id !== "gpt-6.2-sol") return;

      await pi.setServiceTier("openai", "ultrafast");
      ctx.ui.notify("Ultrafast requested for Sol.", "info");
    },
  });
}
