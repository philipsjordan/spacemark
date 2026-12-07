---
title: Spacemark sample
tags: [quicklook, markdown]
status: draft
---

# Spacemark

Press **Space** on any `.md` file in Finder and read it as *rich text*, not raw markdown. Links like [swift-markdown](https://github.com/swiftlang/swift-markdown) stay ~~plain~~ blue.

## What it renders

- Headings, paragraphs and `inline code`
- **Bold**, *italic* and ~~strikethrough~~
- Nested lists
  - like this one
  - and this one
1. Ordered lists
2. With tidy markers

### Tasks

- [x] Write the renderer
- [ ] Ship a signed build

> A quote reads as a soft grey bar with muted text.

> [!NOTE]
> GitHub-style alerts get their own tint.

> [!WARNING]
> Remote images and scripts are blocked on purpose.

## Code

```swift
let html = Renderer.page(markdown: text, title: name)
return QLPreviewReply(dataOfContentType: .html, contentSize: size) { _ in Data(html.utf8) }
```

```
A block without a language
```

## Table

| Part | Choice | Licence |
| :--- | :----- | ------: |
| Parser | swift-markdown (cmark-gfm) | Apache 2.0 |
| Font | Geist + Geist Mono | OFL 1.1 |
| App | Spacemark | MIT |

---

Press <kbd>Space</kbd> again to close.
