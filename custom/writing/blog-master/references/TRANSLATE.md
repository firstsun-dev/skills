# Workflow: Translate to English (中翻英鏡像翻譯)

Use this guide when the user asks to **translate a Chinese blog article to English**, **convert a post to English**, or **create an English version** for the firstsun blog.

## Steps

1. Read the source Chinese article.
2. Determine the mirrored output path under `blog/en/`.
3. Translate body content and transform frontmatter fields.
4. Write the English file (creating parent directories if needed) and summarize the result.

---

## 1. Path Mirroring

Replace only the `blog/zh-tw/` prefix with `blog/en/` — keep all subdirectories and filenames identical:

```text
blog/zh-tw/tech/ai-agent-coding.md  →  blog/en/tech/ai-agent-coding.md
blog/zh-tw/apple/macos/xxxx.md      →  blog/en/apple/macos/xxxx.md
```

---

## 2. Frontmatter Transformation Rules

| Field | Rule |
| :--- | :--- |
| `title` | Translate fully, including the bracketed prefix (see map below) |
| `slug` | **Keep exactly as-is** — never change the slug |
| `draft` | Keep same value as source |
| `description` | Translate to English (if source is empty, write a clean English SEO description from the content) |
| `author` | Map `藥藥` → `Yaoyao`, `秀秀` → `Xiuxiu`; keep other values as-is |
| `pubDate` | Keep as-is |
| `heroImage` | Keep as-is |
| `hideHeroImage` | Keep as-is |
| `category` | Map to English equivalent (see map below) |
| `tags` | Translate each tag individually to natural English equivalents |

### Category Map

| Chinese | English |
| :--- | :--- |
| 技術原力 | Tech Force |
| 科技玩物 | Tech Gadgets |
| 生活拾光 | Lifestyle |
| 香氣實驗室 | Aroma Lab |
| 心靈補藥 | Soul Remedy |

### Title Prefix Map

| Chinese prefix | English prefix |
| :--- | :--- |
| `[開發手記]` | `[Dev Notes]` |
| `[數位選物]` | `[Digital Picks]` |
| `[生活圖鑑]` | `[Life Guide]` |
| `[香氛百科]` | `[Aroma Guide]` |
| `[修行成長]` | `[Growth Mindset]` |
| `[AI Agent]` | `[AI Agent]` |

For prefixes not listed above, translate naturally and keep the bracket format.

---

## 3. Body Translation Standards

- **Match tone**: Technical articles stay technical; personal essays stay personal; lifestyle pieces stay relaxed and conversational.
- **Preserve structure**: Keep all Markdown headings, code blocks, tables, blockquotes, lists, and emphasis intact without adding or removing structural elements.
- **Code blocks**: Translate Chinese inline comments; leave code itself unchanged.
- **Bilingual template headings**: For headings like `## 背景 (Context)`, keep the English portion if present, or translate naturally if not.

---

## 4. Completion Summary

After writing the English file, report:
- Output file path
- Brief summary of translated metadata (title, category, tag count)
- Whether the output directory had to be created
