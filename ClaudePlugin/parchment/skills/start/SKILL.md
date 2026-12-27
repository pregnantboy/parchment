---
name: start
description: Start a Parchment page for this feature, or join the one it already has
argument-hint: [feature name, or what to build]
disable-model-invocation: true
---

This conversation now has a Parchment page: one short Markdown file the user reads in the Parchment app instead of scrolling back through the chat. Its path and the rules for it are in the hook context that came with this command. If no path came with it, say "Parchment didn't start. Is python3 installed?" and stop.

1. Read the page.
2. If it is new, look at the code as far as you need to, then fill the page in from this conversation and the user's request: the title, why, the approach and the steps. Leave out any section you know nothing about. Don't invent a plan for something the user hasn't asked for.
3. If it already has content, carry on from it. Don't rewrite what is right.
4. If the page now holds a plan that nobody has approved, don't build it yet. Ask for the approval the way the rules say, and carry on from the answer.
5. Otherwise reply with one line, what is next, and go on with whatever the user asked for.
