# Critical friction

Companion repository of the article below: the `critical-friction` skill, a portable version for any large language model, and a browser demo that runs with your own API key.

Aldo Gangemi, Chiara Lucifora,
Critical friction: neurosymbolic support in the offloading-boosting competence tradeoff,
Cognitive Systems Research, Volume 99, 2026, 101511, ISSN 1389-0417, https://doi.org/10.1016/j.cogsys.2026.101511.
(https://www.sciencedirect.com/science/article/pii/S138904172600077X)
Abstract: Technological progress is eliminating effort from cognitive tasks, reducing cognitive friction—the resistance, effort, or difficulty encountered in performing tasks or making decisions using products, services, or systems. While eliminating friction improves efficiency and immediate performance, it also raises growing concern about loss of competence, a decrease in the satisfaction derived from addressing challenges, and an alienation from our evolutionary cognitive capacities. However, an emerging perspective suggests that we may be witnessing the emergence of new forms of competence through the adaptation and reallocation of cognitive resources. In this paper, we highlight the “good” and “bad” aspects of the use of AI systems, paying particular attention to the concepts of: Performance (immediate and easy results), Learning (acquisition and long-term maintenance), and Expertise (mastery and adaptability). We review the empirical evidence on cognitive offloading—spanning neuroscience, cognitive psychology, and human-computer interaction—and introduce the concept of critical friction as a design principle for AI systems. Based on Polanyi++, a neurosymbolic architecture founded on tacit knowledge extraction, ontology-driven context engineering, and heuristic-driven inference, we propose a layered architecture for critical friction in collaborative human/AI systems, illustrate it through a worked example, and outline a research agenda connecting cognitive science evidence with engineering design.
Keywords: Cognitive offloading; Cognitive friction; Neurosymbolic AI; Tacit knowledge

## What is here

| Path | What it is |
|---|---|
| `SKILL.md` | The current Claude skill (four layers, typed friction, in-session commands), aligned with the POLANYI++ skill family |
| `critical-friction_skill.md` | The version of the skill that accompanied the article, kept for reference |
| `portable/critical-friction-prompt.md` | A self-contained system prompt (about 7,950 characters, within the 8,000-character limit of custom GPT instructions) that runs the same protocol on any model |
| `demo/` | A browser chat that sends that prompt to Claude, GPT, Gemini, OpenRouter or any OpenAI-compatible endpoint, with the user's own key |
| `demo_transcript.md` | The annotated walkthrough of the Section 5.3 scenario |
| `formal/` | A Lean 4 specification of the controller (routing, user model, override rules) with proved invariants and a transcript checker; see `formal/README.md`. The heuristics stay informal and the prompt is not generated from the spec |

## Try the demo

Online: https://aldogangemi.github.io/criticalfriction/demo/ (served by GitHub Pages from this repository).

Offline: download the repository and open `demo/index.html` in a browser. No installation and no server are needed.

1. Open Settings, choose a provider and paste your API key: [Anthropic](https://console.anthropic.com/), [OpenAI](https://platform.openai.com/api-keys), [Google AI Studio](https://aistudio.google.com/apikey) or [OpenRouter](https://openrouter.ai/keys). A ChatGPT, Claude or Gemini subscription is not an API key; see the next section to use a subscription instead.
2. Keep the suggested model or press **list** to see the models your key can use.
3. Optionally fix the friction profile (for instance `creation/learning/high` for a thesis chapter); otherwise the model infers it.
4. Ask for help with a task you want to learn. Each friction prompt is tagged **pedagogical** (the work builds your capability), **inferential** (the work helps the model) or **mixed**. The side panel follows the user model (retrieval depth, calibration, overrides).
5. Use `/skip`, `/off`, `/on`, `/quiet`, `/why`, `/status` and `/profile …` at any time. Export the conversation as Markdown or JSON when you are done.

**Privacy.** The page has no server and no analytics. The key and the messages go only from the browser to the provider chosen, under that provider's terms; the key stays in the tab unless "Remember on this device" is ticked. Exports are saved locally. Do not paste personal or confidential data. Collecting transcripts for research requires informed consent and the approval of the institution's ethics and data-protection bodies.

**Institutional or local models.** Choose "OpenAI-compatible endpoint" and give the base URL of a server that implements the Chat Completions API and allows browser (CORS) requests, for instance LM Studio (`http://localhost:1234/v1`, with CORS enabled), Ollama (`http://localhost:11434/v1`, with `OLLAMA_ORIGINS` set) or a university gateway.

## Use it with a subscription instead of an API key

Copy `portable/critical-friction-prompt.md` (or use **Copy system prompt** in the demo) into:
- **ChatGPT**: Explore GPTs → Create → Configure → Instructions (the prompt fits the 8,000-character limit).
- **Gemini**: Gems → New Gem → Instructions.
- **Claude**: upload the skill as a custom skill in Claude's settings (a zip of a folder named `critical-friction` containing `SKILL.md`), or paste the portable prompt into a Project's instructions.
- **Microsoft Copilot** or other assistants that accept custom instructions: paste the prompt there; behaviour depends on how much of it the assistant honours.

## Status of the evidence

The skill and the demo show that the four-layer procedure is operationally specifiable and runs across models. They are not evidence that it improves learning. That question needs a controlled study (the article's research agenda names an EEG-based intervention study). A classroom pilot gives usage and acceptability data, and becomes an efficacy test only if designed as one.

## Maintenance

After editing `portable/critical-friction-prompt.md`, run `python3 scripts/build_demo_prompt.py` to regenerate `demo/prompt.js`, which embeds the prompt so that the page also works when opened from disk. Default model names in `demo/app.js` were checked in December 2026; providers retire models often, so the **list** button is the reliable source.
