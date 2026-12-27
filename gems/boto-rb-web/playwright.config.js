import { fileURLToPath } from "node:url";
import { defineConfig, devices } from "@playwright/test";

// The e2e run serves the fixture solution with the repository's bundle, so the gems are the ones in the checkout.
const repo = fileURLToPath(new URL("../..", import.meta.url));
const fixture = fileURLToPath(new URL("./test/e2e/fixture/", import.meta.url));
const PORT = 9292;
const baseURL = `http://127.0.0.1:${PORT}`;

export default defineConfig({
  testDir: "test/e2e",
  testMatch: "*.spec.js",
  // A committed test.only would silently skip the rest of the suite in CI.
  forbidOnly: !!process.env.CI,
  // One server and one in-memory store: the specs share it, so they run one after another.
  workers: 1,
  fullyParallel: false,
  outputDir: "test-results",
  use: { baseURL, headless: true, testIdAttribute: "data-test" },
  // The ui-select promises the same list in every browser; the other specs run in one.
  projects: [
    { name: "chromium", use: { ...devices["Desktop Chrome"] } },
    { name: "firefox", use: { ...devices["Desktop Firefox"] }, testMatch: "select.spec.js" },
    { name: "webkit", use: { ...devices["Desktop Safari"] }, testMatch: "select.spec.js" },
  ],
  webServer: {
    command: `bundle exec ruby -I${repo}gems/boto-rb-cli/lib ${repo}gems/boto-rb-cli/exe/boto run shop`,
    cwd: fixture,
    url: `${baseURL}/`,
    reuseExistingServer: false,
    timeout: 90000,
    env: {
      BUNDLE_GEMFILE: `${repo}Gemfile`,
      PORT: String(PORT),
      // The fixture's secret is fixed, so the sessions and the signed snapshots survive a restart of the run.
      BOTO_SECRET_KEY: "e2e-fixture-secret-key-0123456789abcdef",
      ALLOWED_HOSTS: `127.0.0.1:${PORT}`,
    },
  },
});
