# Workflow: Polish & Refine (中文潤稿與優化)

Use this guide when the user asks to **improve**, **polish**, **complete**, **review**, or **fix** a Chinese article for the firstsun blog.

**Core principle: suggest first, apply only after user confirmation.** The user reviews and approves changes before anything is written.

---

## Phase 1: Read and Orient

Before analyzing, understand the article's identity:
- **Tone**: Technical and precise? Casual and personal? Reflective? Enthusiastic reviewer? Match suggestions to this register.
- **Category**: Identify which firstsun category it belongs to (`技術原力`, `科技玩物`, `生活拾光`, `香氣實驗室`, `心靈補藥`).
- **Completeness**: Note obvious placeholder sections, empty frontmatter fields, or `TODO` markers.

---

## Phase 2: Language, Voice & GEO/EEAT Analysis

### Brand Voice & Tone
Our house style is **"knowledgeable friend sharing genuine experience"** — warm, approachable, and grounded. Keep personal anecdotes, genuine enthusiasm, and first-person voice; only flag passages that feel unnatural, choppy, repetitive, or performative:
- **Avoid jarring internet slang / memes**: e.g. `瑞凡`, phonetic loan words like `霸特`, baby-talk reduplications like `錢錢`, sarcastic parenthetical asides like `(廢話?)`, `(恭喜中獎?)`.
- **Avoid hype**: `剁手`, `超尊榮`, or stacked exclamation marks.

### EEAT & 2026 SEO (GEO) Checks
- **First-person & information gain**: Prefer concrete personal experience (e.g. 「根據我實測...」). Flag sections that read like generic AI summaries and suggest adding anecdotes or real measurements.
- **Machine-citable structure**: Check for a concise 3-bullet 「重點摘要」(TL;DR) where appropriate, and ensure the opening paragraph under key H2/H3 headings directly answers the heading's intent (40–60 words).

### Presentation Format
Show original and proposed revision side by side, grouping related fixes so prose stays true to the author's voice:

```markdown
## ✏️ 語言與流暢度建議

**[問題描述，例如：第三段語氣突然轉為生硬]**
- 原文：...
- 建議：...
```

---

## Phase 3: References & Links

Scan for places where the article:
- Makes a factual claim without a source
- Mentions a product, tool, or concept readers would want to look up
- Contains placeholders like `[參考連結]`, `TODO`, or empty `[]()`
- Pastes a raw URL without Markdown link text

Actions:
- **Missing references**: Search for authoritative sources (official docs, credible news, published research) and propose a Markdown link with a brief inline note. If no strong source exists, state so explicitly rather than linking something marginal.
- **Existing links**: Inspect the target page and suggest a 1–2 sentence summary so readers know what they are clicking into.

```markdown
## 🔗 參考資料建議

**[文章位置描述]**
- 建議加入：[連結標題](URL) — 簡短說明這個連結的內容
```

---

## Phase 4: SEO Frontmatter

Check frontmatter and propose updates for:
- **`description`**: 1–2 Chinese sentences (100–160 characters ideal) accurately summarizing the article with the main topic included naturally.
- **`tags`**: 4–8 tags mixing specific terms (tools, proper nouns) and broader discovery terms.
- **`title`**: Only suggest if missing, empty, or placeholder text — flag explicitly as needing confirmation. Never alter an already-written title unprompted.

```markdown
## 🔍 SEO 屬性建議

**description**（目前：「...」）
→ 建議：「...」

**tags**（目前：[...]）
→ 建議：["tag1", "tag2", ...]

**title**（⚠️ 需要您確認）
→ 建議：「...」
```

---

## Phase 5: Confirm and Apply

After presenting the relevant sections, ask:

> 以上建議，哪些部分要套用？可以說「全部套用」、「只套用語言修改」、「SEO 部分套用，參考連結先跳過」，或針對個別項目指定。

Once confirmed, apply **only** the approved edits to the original file path and briefly report what changed.

## Notes

- Skip irrelevant sections if the article only needs targeted fixes — never invent filler suggestions.
- If a section is clearly still in draft (e.g., ends mid-sentence or has `...`), flag it rather than auto-completing it.
- Preserve the file's original YAML frontmatter style (flow vs. block).
