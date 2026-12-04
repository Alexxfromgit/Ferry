<!-- SPDX-License-Identifier: GPL-3.0-only -->
<!-- Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md. -->
<script lang="ts">
  // A Material Symbols (Rounded) icon, decorative: the control around it carries the words.
  import { icons, type IconName } from "./icons.generated";

  let { name, size = 24 }: { name: IconName; size?: number } = $props();
</script>

<svg class="m3-icon" viewBox="0 -960 960 960" width={size} height={size} aria-hidden="true">
  <path d={icons[name]} />
</svg>
