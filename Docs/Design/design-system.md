# VEYRA Design System

## Direction

VEYRA should feel calm, precise and native. The reference qualities are strong hierarchy, compact professional layouts and purposeful motion, not visual imitation of another product. Avoid glowing AI motifs, excessive gradients and decorative glass effects.

## Foundation tokens

The code starts with a small token set:

- spacing: 4, 8, 12, 16, 24 and 32 points;
- corner radii: 10 and 16 points;
- accent: adaptable indigo, backed by an asset catalogue colour;
- surfaces: semantic iOS system backgrounds;
- symbols: SF Symbols.

Use semantic system colours so contrast adapts correctly. Do not hardcode pure black or white for primary surfaces.

## Typography

- Use Dynamic Type styles, not fixed text sizes, for product copy.
- Use `.title2` or `.headline` for section anchors, not oversized marketing headlines inside working screens.
- Use monospaced digits only for changing metrics such as token counts and durations.
- Keep line lengths readable and allow expansion at accessibility sizes.

## Interaction rules

- Minimum interactive target: 44 by 44 points.
- Use native `NavigationStack`, `TabView`, `List`, `Form`, sheets and confirmation dialogs.
- Destructive actions require the correct role and confirmation when data loss is material.
- A disabled control must explain how to enable it, or be omitted.
- Never present an unfinished control as functional.
- Keep the primary action singular on a screen where possible.

## Main navigation

The foundation uses five tabs:

1. Home for overview and quick entry.
2. Chat for conversation history and active conversations.
3. Projects for stable resource boundaries.
4. Activity for runs, approvals and failures.
5. Settings for providers, permissions, data and diagnostics.

If user testing shows five tabs are too dense on compact devices, Settings can move behind a profile/menu destination, but Activity should remain prominent while agents are running.

## Agent transparency

Show useful execution state, not private reasoning:

- current goal;
- concise current action;
- tool name and affected resource;
- progress where measurable;
- approval request with consequences;
- evidence returned by the tool;
- final result or explicit failure.

Do not show hidden chain-of-thought, simulated terminal text or success without verification.

## Motion

Use short system-standard transitions to establish continuity. Respect Reduce Motion. Avoid continuous ambient animation. Progress indicators appear only for real work and stop immediately on cancellation or failure.

## Accessibility checklist

- VoiceOver labels describe intent, not icon names.
- Status never depends on colour alone.
- Dynamic Type is tested through accessibility sizes.
- Contrast is tested in light/dark and increased-contrast settings.
- Error and approval messages receive appropriate focus.
- Terminal and code interfaces provide readable text alternatives.
- Reduce Motion and Differentiate Without Colour are honoured.
