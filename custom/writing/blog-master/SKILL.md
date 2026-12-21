---
name: blog-master
description: "Comprehensive blog workflow for the firstsun blog: (1) polish and complete Chinese articles (language flow, tone, missing references, SEO frontmatter, GEO/EEAT) with user confirmation before edits — use when asked to improve, polish, review, fix, or finish a post (e.g., \"幫我完善這篇文章\", \"檢查一下這篇\", \"幫我補充參考資料\", \"填一下 SEO\", \"文章有點不通順\", \"幫我把這篇收尾\"); or (2) translate finalized Chinese articles to English, transform frontmatter fields, and mirror to blog/en/."
origin: firstsun-dev/skills
---

# Blog Master (部落格大師)

Manages the full firstsun blog content lifecycle via two task-specific workflows. Load only the reference needed for the current request.

## Core Workflows

- **Polish & Refine (中文潤稿與優化)** — language flow, brand voice, references/links, SEO frontmatter, and GEO/EEAT checks (suggest first, apply only after user confirmation).
  - Read [references/POLISH.md](references/POLISH.md).
- **Translate to English (中翻英鏡像翻譯)** — translate body content, transform frontmatter (`title` prefix, `category`, `tags`, `author`), and save to the mirrored `blog/en/` path.
  - Read [references/TRANSLATE.md](references/TRANSLATE.md).

## Guiding Principles

- **Intent-based routing**: Select only the relevant reference based on the user's request.
- **Preservation**: Keep Markdown structure, code logic, and `slug` unchanged.
