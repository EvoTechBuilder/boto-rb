import { test } from "@playwright/test";

// Skipped: the tailwindcss-ruby gem is not in the repository bundle, so the fixture has no Tailwind build to check.
// Un-skip it when the gem is added to the bundle (the spike's check of the Hash in [class] and the scoped @apply).
test.skip("tailwind classes from the template and @apply in a scoped component css both apply", async () => {});
